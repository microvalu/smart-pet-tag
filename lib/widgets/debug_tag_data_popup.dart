import 'dart:async';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/tag_daily_log.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/widgets/tag_daily_activity_chart.dart';

/// Debug popup that shows raw and parsed data from the tag (tag → app).
/// Supports ROM tags: 55-byte daily log with "Read from tag" and parsed hour view.
class DebugTagDataPopup extends StatefulWidget {
  final BleService bleService;

  const DebugTagDataPopup({required this.bleService, super.key});

  /// Shows the debug popup as a modal.
  static Future<void> show(BuildContext context, BleService bleService) {
    return showDialog<void>(
      context: context,
      builder: (context) => DebugTagDataPopup(bleService: bleService),
    );
  }

  @override
  State<DebugTagDataPopup> createState() => _DebugTagDataPopupState();
}

class _DebugTagDataPopupState extends State<DebugTagDataPopup> {
  final List<Map<String, dynamic>> _entries = [];
  StreamSubscription<Map<String, dynamic>>? _subscription;
  bool _isReading = false;
  String? _readError;

  @override
  void initState() {
    super.initState();
    _entries.addAll(widget.bleService.lastTagDataDebugEntries);
    _subscription = widget.bleService.tagDataDebugStream.listen((entry) {
      if (mounted) {
        setState(() => _entries.add(entry));
      }
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _clear() {
    widget.bleService.clearTagDataDebug();
    setState(() {
      _entries.clear();
      _readError = null;
    });
  }

  Future<void> _readFromTag() async {
    if (!widget.bleService.isConnected ||
        !widget.bleService.hasRomDailyCharacteristic) {
      return;
    }
    setState(() {
      _isReading = true;
      _readError = null;
    });
    try {
      // ROM tags send data via notifications only; one-shot read() returns
      // cached value (often the end marker). Trigger sync so tag pushes real data.
      final triggered = await widget.bleService.triggerRomDataRequest();
      if (mounted) {
        setState(() => _isReading = false);
        if (!triggered) {
          _readError = 'Could not send sync request';
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isReading = false;
          _readError = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canReadFromTag =
        widget.bleService.isConnected &&
        widget.bleService.hasRomDailyCharacteristic;

    return Dialog(
      backgroundColor: AppColors.backgroundColor,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.bug_report,
                    color: AppColors.primaryColor,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Tag → App data',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (canReadFromTag)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: TextButton.icon(
                        onPressed: _isReading ? null : _readFromTag,
                        icon: _isReading
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download, size: 18),
                        label: Text(_isReading ? 'Reading…' : 'Read from tag'),
                      ),
                    ),
                  TextButton(
                    onPressed: _entries.isEmpty ? null : _clear,
                    child: const Text('Clear'),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
            if (_readError != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  _readError!,
                  style: const TextStyle(
                    color: AppColors.errorColor,
                    fontSize: 12,
                  ),
                ),
              ),
            const Divider(height: 1),
            Flexible(
              child: _entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              canReadFromTag
                                  ? 'Tap "Read from tag" or start a sync to see HourRecord payloads.'
                                  : 'No data yet. Connect to a tag and use "Read from tag" or start a sync.',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 14,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: _entries.length,
                      itemBuilder: (context, index) {
                        final e = _entries[index];
                        final type = e['type'] as String?;
                        if (type == 'daily_log') {
                          final log = e['dailyLog'] as TagDailyLog?;
                          if (log == null) return const SizedBox.shrink();
                          return _DailyLogCard(
                            log: log,
                            time: e['time'] as String? ?? '',
                            raw: e['raw'] as String? ?? '',
                          );
                        }
                        if (type == 'hour_record') {
                          return _HourRecordCard(
                            time: e['time'] as String? ?? '',
                            raw: e['raw'] as String? ?? '',
                            parsed: e['parsed'] as String?,
                            isEndMarker: e['isEndMarker'] as bool? ?? false,
                          );
                        }
                        final time = e['time'] as String? ?? '';
                        final raw = e['raw'] as String? ?? '';
                        final timeShort = time.length > 19
                            ? time.substring(11, 19)
                            : time;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceColor,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.divider,
                                width: 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  timeShort,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SelectableText(
                                  raw,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyLogCard extends StatelessWidget {
  const _DailyLogCard({
    required this.log,
    required this.time,
    required this.raw,
  });

  final TagDailyLog log;
  final String time;
  final String raw;

  @override
  Widget build(BuildContext context) {
    final timeShort = time.length > 19 ? time.substring(11, 19) : time;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.divider, width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  timeShort,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${log.dateString} ${log.timeString}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Decompressed activity graph (Sleep / Walk / Run per hour)
            const Text(
              'Activity (Sleep · Walk · Run %)',
              style: TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _LegendDot(AppColors.restColor, 'Sleep'),
                const SizedBox(width: 12),
                _LegendDot(AppColors.potteringColor, 'Walk'),
                const SizedBox(width: 12),
                _LegendDot(AppColors.playColor, 'Run'),
              ],
            ),
            const SizedBox(height: 6),
            TagDailyActivityChart(log: log, height: 160),
            const SizedBox(height: 8),
            const Text(
              'Hours (sleep% · walk% · turns)',
              style: TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 2,
              children: List.generate(24, (i) {
                final slot = log.hours[i];
                return Tooltip(
                  message:
                      'Hr $i: Sleep ${slot.sleepPercent}% Walk ${slot.walkPercent} Run ${slot.runPercent}% Turns ${slot.turns}',
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.backgroundColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${i.toString().padLeft(2)}:${slot.sleepPercent.toString().padLeft(2)}/${slot.walkPercent.toString().padLeft(2)}/${slot.runPercent.toString().padLeft(2)}/${slot.turns}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontFamily: 'monospace',
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 6),
            SelectableText(
              raw,
              style: const TextStyle(
                fontSize: 10,
                fontFamily: 'monospace',
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HourRecordCard extends StatelessWidget {
  const _HourRecordCard({
    required this.time,
    required this.raw,
    required this.parsed,
    required this.isEndMarker,
  });

  final String time;
  final String raw;
  final String? parsed;
  final bool isEndMarker;

  @override
  Widget build(BuildContext context) {
    final timeShort = time.length > 19 ? time.substring(11, 19) : time;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isEndMarker ? AppColors.textMuted : AppColors.primaryColor,
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  timeShort,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isEndMarker
                        ? AppColors.textMuted
                        : AppColors.primaryColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    isEndMarker ? 'END' : 'HourRecord',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            if (parsed != null && !isEndMarker) ...[
              const SizedBox(height: 6),
              Text(
                parsed!,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
            const SizedBox(height: 4),
            SelectableText(
              raw,
              style: const TextStyle(
                fontSize: 10,
                fontFamily: 'monospace',
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot(this.color, this.label);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.divider),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}
