import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

/// Persistent bottom CTA that adapts to how recently the tag was last synced.
///
/// - **Fresh** (sync within [staleAfter]): slim, low-emphasis pill. Stays
///   tappable but doesn't compete for attention.
/// - **Stale** (sync older than [staleAfter] or never synced): filled
///   primary bar with a pulsing dot and an explicit "Sync now" call to
///   action so the user is gently nudged back to the source of truth.
class PersistentSyncBar extends StatelessWidget {
  final DateTime? lastSyncTime;
  final VoidCallback onSyncTap;

  /// How long after the last sync the bar flips to the urgent style.
  final Duration staleAfter;

  const PersistentSyncBar({
    required this.onSyncTap,
    super.key,
    this.lastSyncTime,
    this.staleAfter = const Duration(hours: 3),
  });

  bool get _isStale {
    if (lastSyncTime == null) return true;
    return DateTime.now().difference(lastSyncTime!) >= staleAfter;
  }

  String _freshLabel() {
    if (lastSyncTime == null) return 'Tap to sync';
    final diff = DateTime.now().difference(lastSyncTime!);
    if (diff.inMinutes < 1) return 'Synced just now';
    if (diff.inMinutes < 60) return 'Synced ${diff.inMinutes}m ago';
    return 'Synced ${diff.inHours}h ago';
  }

  String _staleSubtitle() {
    if (lastSyncTime == null) return "You haven't synced this tag yet";
    final diff = DateTime.now().difference(lastSyncTime!);
    if (diff.inHours < 24) return 'Last sync ${diff.inHours}h ago';
    return 'Last sync ${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.background,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            UiConfig.paddingLarge,
            UiConfig.paddingSmall,
            UiConfig.paddingLarge,
            UiConfig.paddingCompact,
          ),
          child: _isStale ? _buildStale() : _buildFresh(),
        ),
      ),
    );
  }

  Widget _buildFresh() {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onSyncTap,
        icon: const Icon(Icons.sync_rounded, size: UiConfig.iconMedium),
        label: Text(_freshLabel()),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textSecondary,
          side: const BorderSide(color: AppColors.divider, width: 1.2),
          backgroundColor: AppColors.card,
          padding: const EdgeInsets.symmetric(
            vertical: UiConfig.paddingCompact,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
          ),
          textStyle: AppTextStyles.bodyMedium.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildStale() {
    return Material(
      color: AppColors.primary,
      borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
      elevation: UiElevation.none,
      child: InkWell(
        onTap: onSyncTap,
        borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: UiConfig.paddingMedium,
            vertical: UiConfig.paddingCompact,
          ),
          child: Row(
            children: [
              const _PulsingDot(color: Colors.white),
              const SizedBox(width: UiConfig.paddingCompact),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Sync now',
                      style: AppTextStyles.snackBar.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _staleSubtitle(),
                      style: AppTextStyles.bodySmall.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.sync_rounded,
                color: Colors.white,
                size: UiConfig.iconMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Soft pulsing dot — used as the urgency cue on the stale sync bar.
class _PulsingDot extends StatefulWidget {
  final Color color;
  const _PulsingDot({required this.color});

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        final t = _ctrl.value;
        return SizedBox(
          width: 14,
          height: 14,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 14 * (0.6 + 0.4 * t),
                height: 14 * (0.6 + 0.4 * t),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.25 * (1 - t)),
                ),
              ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
