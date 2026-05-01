import 'dart:async';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/services/auto_sync_service.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

/// A slide-down notification banner that shows auto-sync progress.
///
/// Place this at the top of your widget tree inside a [Stack] or as a
/// persistent overlay. It auto-hides when idle and auto-dismisses after
/// sync completes.
class AutoSyncBanner extends StatefulWidget {
  final AutoSyncService autoSyncService;

  const AutoSyncBanner({required this.autoSyncService, super.key});

  @override
  State<AutoSyncBanner> createState() => _AutoSyncBannerState();
}

class _AutoSyncBannerState extends State<AutoSyncBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slideController;
  late final Animation<Offset> _slideAnimation;
  StreamSubscription<AutoSyncEvent>? _sub;
  AutoSyncEvent _event = const AutoSyncEvent(status: AutoSyncStatus.idle);

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, -1), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _slideController,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          ),
        );

    _sub = widget.autoSyncService.events.listen(_onEvent);
  }

  void _onEvent(AutoSyncEvent event) {
    if (!mounted) return;
    setState(() => _event = event);

    if (event.status == AutoSyncStatus.idle || event.silent) {
      _slideController.reverse();
    } else {
      _slideController.forward();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _slideController,
      builder: (context, child) {
        if (_slideController.isDismissed) return const SizedBox.shrink();
        return SlideTransition(position: _slideAnimation, child: child);
      },
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: UiInsets.bannerOuter,
          child: Material(
            elevation: UiElevation.medium,
            borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
            color: _backgroundColor,
            child: Padding(
              padding: UiInsets.bannerInner,
              child: Row(
                children: [
                  _buildLeading(),
                  const SizedBox(width: UiConfig.paddingCompact),
                  Expanded(child: _buildText()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color get _backgroundColor {
    switch (_event.status) {
      case AutoSyncStatus.done:
        return AppColors.successLight;
      case AutoSyncStatus.failed:
        return AppColors.error.withValues(alpha: 0.1);
      default:
        return AppColors.primaryLight;
    }
  }

  Widget _buildLeading() {
    switch (_event.status) {
      case AutoSyncStatus.scanning:
      case AutoSyncStatus.connecting:
      case AutoSyncStatus.syncing:
        return const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.primaryDark,
          ),
        );
      case AutoSyncStatus.done:
        return const Icon(
          Icons.check_circle,
          color: AppColors.success,
          size: 22,
        );
      case AutoSyncStatus.failed:
        return const Icon(
          Icons.error_outline,
          color: AppColors.error,
          size: 22,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildText() {
    final name = _event.petName ?? 'tag';
    String title;
    String? subtitle;

    switch (_event.status) {
      case AutoSyncStatus.scanning:
        title = 'Looking for nearby tags...';
        subtitle = 'Keep the app open for auto-sync';
      case AutoSyncStatus.connecting:
        title = 'Connecting to $name\'s tag...';
        subtitle = 'Keep the app open';
      case AutoSyncStatus.syncing:
        title = 'Syncing data from $name...';
        subtitle = 'Keep the app open, this won\'t take long';
      case AutoSyncStatus.done:
        final n = _event.recordsSynced;
        if (n > 0) {
          title = 'Synced $n hour${n == 1 ? '' : 's'} from $name';
          subtitle = null;
        } else {
          title = 'No completed hours from $name yet';
          subtitle =
              'The tag only uploads finished hours — try again after your pet has worn it';
        }
      case AutoSyncStatus.failed:
        title = 'Sync failed for $name';
        subtitle = null;
      default:
        title = '';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}
