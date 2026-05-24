import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_env.dart';
import 'package:smart_pet_tag/config/ui_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

/// Small pill widget that surfaces `AppEnv.current` in the UI.
///
/// Renders nothing when env is `prod` — production builds stay clean.
/// Renders a colored "DEV" pill for non-prod so an engineer can tell at
/// a glance which install they're looking at when both are on the same
/// phone (different applicationIds).
///
/// Drop into AppBar actions, screen headers, or anywhere a one-glance
/// env indicator helps.
class AppEnvChip extends StatelessWidget {
  const AppEnvChip({super.key});

  @override
  Widget build(BuildContext context) {
    final label = AppEnv.current.chipLabel;
    if (label == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.error,
          borderRadius: BorderRadius.circular(UiConfig.radiusPill),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: AppFontSizes.caption,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
  }
}
