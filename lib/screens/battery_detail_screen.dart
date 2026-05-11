import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/battery_telemetry.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/utils/battery_curve.dart';
import 'package:smart_pet_tag/widgets/battery_decay_chart.dart';

/// Cell-V decay → average current → projected battery life.
///
/// Read-only diagnostic screen. Reached by tapping the battery pill on
/// `PetDetailScreen`. The math lives in [BatteryTelemetry] — this screen
/// just queries the same `activity_data` rows the rest of the app uses,
/// runs them through the telemetry, and renders chart + headline numbers.
///
/// Headline percent follows the same fallback ladder as the pill on
/// `PetDetailScreen`: live BLE Battery Level read (cached within 10 min,
/// most recent value the tag has reported) first, then the latest stored
/// hour record's `batteryMv` mapped through the CR2477 curve. Chart and
/// diagnostics always use the stored hourly history regardless — the
/// chart can't include a sample whose mV we don't have on the wire.
class BatteryDetailScreen extends StatefulWidget {
  final Pet pet;
  final StorageService storageService;
  final BleService? bleService;

  const BatteryDetailScreen({
    required this.pet,
    required this.storageService,
    super.key,
    this.bleService,
  });

  @override
  State<BatteryDetailScreen> createState() => _BatteryDetailScreenState();
}

class _BatteryDetailScreenState extends State<BatteryDetailScreen> {
  bool _isLoading = true;
  BatteryTelemetry _telemetry = BatteryTelemetry.fromSamples(const []);
  int? _livePercent;
  int? _liveDerivedMv;

  @override
  void initState() {
    super.initState();
    _loadTelemetry();
  }

  Future<void> _loadTelemetry() async {
    setState(() => _isLoading = true);
    try {
      final petId = widget.pet.id;
      final live = widget.bleService?.latestBatteryPercent();
      final liveMv = BatteryCurve.millivoltsFromPercent(live);
      // Chart data is one point per **sync event**, from sync_history rows
      // that captured a battery snapshot at sync time. Hourly records carry
      // mV too, but at hour-close moments which aren't tied to a phone read
      // and pollute the decay-rate fit with stale-cell points.
      final rows = petId == null
          ? const <Map<String, dynamic>>[]
          : await widget.storageService.getSyncBatterySamples(petId);
      final samples = <BatterySample>[
        for (final r in rows)
          if (r['batteryMv'] != null)
            BatterySample(
              DateTime.parse((r['syncEnd'] ?? r['syncStart']) as String),
              (r['batteryMv'] as num).toInt(),
            ),
      ];
      if (!mounted) return;
      setState(() {
        _telemetry = BatteryTelemetry.fromSamples(samples);
        _livePercent = live;
        _liveDerivedMv = liveMv;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: Text(
          '${widget.pet.petName} • Battery',
          style: AppTextStyles.appBarTitle,
        ),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _loadTelemetry,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _loadTelemetry,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(UiConfig.paddingMedium),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _HeadlineCard(
                      telemetry: _telemetry,
                      livePercent: _livePercent,
                      liveDerivedMv: _liveDerivedMv,
                    ),
                    const SizedBox(height: UiConfig.paddingMedium),
                    const _SectionHeader(
                      icon: Icons.show_chart,
                      label: 'Cell voltage over time',
                    ),
                    const SizedBox(height: UiConfig.paddingSmall),
                    BatteryDecayChart(telemetry: _telemetry),
                    // Diagnostics + caveats are engineering surface, not pet-
                    // owner content. Gated on the same flag as the post-mortem
                    // log menu — enable via `scripts/run/run-app.sh dev`.
                    if (BuildConfig.isDeveloper) ...[
                      const SizedBox(height: UiConfig.paddingMedium),
                      _DiagnosticsCard(telemetry: _telemetry),
                      const SizedBox(height: UiConfig.paddingMedium),
                      const _CaveatsCard(),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

class _HeadlineCard extends StatelessWidget {
  final BatteryTelemetry telemetry;

  /// Live percent from the BLE Battery Level read, cached within ~10 min.
  /// When present, takes precedence over the latest-hour-record value.
  final int? livePercent;

  /// mV derived from [livePercent] via the inverse CR2477 curve. Lossy
  /// (~5–15 mV) but fresh. When non-null, the mV label in the headline
  /// shows this instead of the last hour record's stored mV.
  final int? liveDerivedMv;

  const _HeadlineCard({
    required this.telemetry,
    required this.livePercent,
    required this.liveDerivedMv,
  });

  @override
  Widget build(BuildContext context) {
    final pct =
        livePercent ?? BatteryCurve.percentFromMillivolts(telemetry.latestMv);
    final mv = liveDerivedMv ?? telemetry.latestMv;
    final hours = telemetry.projectedHoursRemaining;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(UiConfig.paddingMedium),
      decoration: AppDecorations.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_icon(pct), size: 28, color: _color(pct)),
              const SizedBox(width: UiConfig.paddingSmall),
              Text(
                pct == null ? '--%' : '$pct%',
                style: AppTextStyles.appBarTitle,
              ),
              const SizedBox(width: UiConfig.paddingSmall),
              if (mv != null)
                Text(
                  '($mv mV)',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: UiConfig.paddingSmall),
          Text(_projectionText(hours), style: AppTextStyles.bodyMedium),
        ],
      ),
    );
  }

  static IconData _icon(int? pct) {
    if (pct == null) return Icons.battery_unknown;
    if (pct > 80) return Icons.battery_full;
    if (pct > 50) return Icons.battery_5_bar;
    if (pct > 20) return Icons.battery_3_bar;
    return Icons.battery_alert;
  }

  static Color _color(int? pct) {
    if (pct == null) return AppColors.textMuted;
    if (pct <= 20) return AppColors.error;
    return AppColors.textPrimary;
  }

  static String _projectionText(double? hoursRemaining) {
    if (hoursRemaining == null) {
      return 'Not enough decay signal yet — sync at least two hours apart '
          'so the rate can be measured.';
    }
    if (hoursRemaining < 24) {
      return 'At current draw, ≈ ${hoursRemaining.toStringAsFixed(1)} h remaining.';
    }
    final days = hoursRemaining / 24.0;
    if (days < 14) {
      return 'At current draw, ≈ ${days.toStringAsFixed(1)} days remaining.';
    }
    if (days < 60) {
      return 'At current draw, ≈ ${days.round()} days remaining.';
    }
    return 'At current draw, ≈ ${(days / 30.0).toStringAsFixed(1)} months remaining.';
  }
}

class _DiagnosticsCard extends StatelessWidget {
  final BatteryTelemetry telemetry;
  const _DiagnosticsCard({required this.telemetry});

  @override
  Widget build(BuildContext context) {
    final samples = telemetry.samples;
    final firstTime = samples.isNotEmpty ? samples.first.time : null;
    final lastTime = samples.isNotEmpty ? samples.last.time : null;
    final windowHours = (firstTime != null && lastTime != null)
        ? lastTime.difference(firstTime).inMinutes / 60.0
        : null;

    final slope = telemetry.slopeMvPerHour;
    final currentMa = telemetry.averageCurrentMa;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(UiConfig.paddingMedium),
      decoration: AppDecorations.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeader(
            icon: Icons.science_outlined,
            label: 'Decay rate',
          ),
          const SizedBox(height: UiConfig.paddingSmall),
          _Row(
            label: 'Window',
            value: windowHours == null
                ? '—'
                : '${samples.length} samples • ${_formatHours(windowHours)}',
          ),
          _Row(
            label: 'Slope',
            value: slope == null
                ? '—'
                : '${slope.toStringAsFixed(1)} mV / hour',
          ),
          _Row(
            label: 'Average current',
            value: currentMa == null ? '—' : _formatCurrent(currentMa),
            valueColor: _currentColor(currentMa),
            valueSuffix: currentMa == null ? null : _budgetSuffix(currentMa),
          ),
          _Row(
            label: '3-month budget',
            value:
                '${(BatteryTelemetry.targetCurrentMa * 1000).toStringAsFixed(0)} µA',
          ),
        ],
      ),
    );
  }

  static String _formatCurrent(double ma) {
    if (ma < 1.0) return '${(ma * 1000).toStringAsFixed(0)} µA';
    return '${ma.toStringAsFixed(2)} mA';
  }

  static String _formatHours(double hours) {
    if (hours < 24) return '${hours.toStringAsFixed(1)} h';
    return '${(hours / 24).toStringAsFixed(1)} d';
  }

  static Color? _currentColor(double? ma) {
    if (ma == null) return null;
    if (ma <= BatteryTelemetry.targetCurrentMa * 1.5) return AppColors.success;
    if (ma <= BatteryTelemetry.targetCurrentMa * 5) return AppColors.primary;
    return AppColors.error;
  }

  static String? _budgetSuffix(double ma) {
    final ratio = ma / BatteryTelemetry.targetCurrentMa;
    if (ratio < 1.5) return 'on budget';
    return '${ratio.toStringAsFixed(0)}× over budget';
  }
}

class _CaveatsCard extends StatelessWidget {
  const _CaveatsCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(UiConfig.paddingMedium),
      decoration: AppDecorations.card,
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(icon: Icons.info_outline, label: 'How to read this'),
          SizedBox(height: UiConfig.paddingSmall),
          Text(
            '• Each point is one hour of cell voltage from the tag.\n'
            '• Average current = capacity consumed ÷ window length, '
            'using the CR2477 piecewise discharge curve.\n'
            '• Resolution is ±10 mV (the on-wire encoding). Sub-100 µA '
            'draws may round to zero over a short window — wait 6+ hours '
            'for healthy projections.\n'
            '• When the cell is recovering from a heavy pulse, voltage '
            'can rise. Those points are ignored for the slope.',
            style: AppTextStyles.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  const _SectionHeader({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColors.textSecondary),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTextStyles.bodyMedium.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final String? valueSuffix;
  final Color? valueColor;

  const _Row({
    required this.label,
    required this.value,
    this.valueSuffix,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: UiConfig.paddingMicro),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textMuted,
              ),
            ),
          ),
          Text(
            value,
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w600,
              color: valueColor ?? AppColors.textPrimary,
            ),
          ),
          if (valueSuffix != null) ...[
            const SizedBox(width: UiConfig.paddingXSmall),
            Text(
              '($valueSuffix)',
              style: AppTextStyles.bodySmall.copyWith(
                color: valueColor ?? AppColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
