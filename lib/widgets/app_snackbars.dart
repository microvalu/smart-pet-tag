import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

// -----------------------------------------------------------------------------
// Layout contract (single UX “slot” for transient messages)
// -----------------------------------------------------------------------------

/// Fixed placement for **all** brief in-app messages: a **floating SnackBar**
/// at the **bottom center**, inset from the sides and lifted above the system
/// home / gesture bar.
///
/// Do not construct [SnackBar] elsewhere — route everything through
/// [AppSnackBars] so users always see feedback in the same place.
abstract final class AppSnackBarLayout {
  static const double horizontalInset = UiConfig.paddingMedium;
  static const double bottomGapAboveSystem = UiConfig.paddingMedium;
  static const Duration displayDuration = Duration(milliseconds: 1800);

  static EdgeInsets margin(MediaQueryData mq) => EdgeInsets.fromLTRB(
        horizontalInset,
        0,
        horizontalInset,
        mq.viewPadding.bottom + bottomGapAboveSystem,
      );
}

/// Kind of transient message (drives colour and text contrast).
enum AppSnackBarKind { success, error, warning, info }

// -----------------------------------------------------------------------------
// API
// -----------------------------------------------------------------------------

/// Central entry point for SnackBars — one anchor, one shape, one duration.
abstract final class AppSnackBars {
  static Color _background(AppSnackBarKind kind) {
    return switch (kind) {
      AppSnackBarKind.success => AppColors.success,
      AppSnackBarKind.error => AppColors.error,
      AppSnackBarKind.warning => AppColors.warning,
      AppSnackBarKind.info => AppColors.card,
    };
  }

  static TextStyle _contentStyle(AppSnackBarKind kind) {
    if (kind == AppSnackBarKind.warning) {
      return AppTextStyles.snackBar.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      );
    }
    if (kind == AppSnackBarKind.info) {
      return AppTextStyles.snackBar.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w500,
      );
    }
    return AppTextStyles.snackBar.copyWith(color: Colors.white);
  }

  static SnackBar _build(
    String message,
    AppSnackBarKind kind,
    EdgeInsets margin,
  ) {
    return SnackBar(
      content: Text(
        message,
        textAlign: TextAlign.center,
        style: _contentStyle(kind),
      ),
      backgroundColor: _background(kind),
      behavior: SnackBarBehavior.floating,
      elevation: kind == AppSnackBarKind.info
          ? UiElevation.high
          : UiElevation.medium,
      duration: AppSnackBarLayout.displayDuration,
      margin: margin,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusSmall),
        side: kind == AppSnackBarKind.info
            ? const BorderSide(color: AppColors.divider)
            : BorderSide.none,
      ),
    );
  }

  static void _enqueue(
    ScaffoldMessengerState messenger,
    MediaQueryData mediaQuery,
    String message,
    AppSnackBarKind kind,
  ) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        _build(message, kind, AppSnackBarLayout.margin(mediaQuery)),
      );
  }

  /// Canonical API — use when [BuildContext] is still mounted on the route
  /// that owns the [ScaffoldMessenger].
  static void show(
    BuildContext context,
    String message,
    AppSnackBarKind kind,
  ) {
    if (!context.mounted) return;
    _enqueue(
      ScaffoldMessenger.of(context),
      MediaQuery.of(context),
      message,
      kind,
    );
  }

  /// Use when the route [BuildContext] is invalid **after** [Navigator.pop]
  /// (e.g. modal sheet). Pass values captured **before** the pop.
  static void showFromMessenger(
    ScaffoldMessengerState messenger,
    MediaQueryData mediaQuery,
    String message,
    AppSnackBarKind kind,
  ) {
    _enqueue(messenger, mediaQuery, message, kind);
  }

  // --- Convenience wrappers (same placement, callers stay readable) ---

  static void showSuccess(BuildContext context, String message) {
    show(context, message, AppSnackBarKind.success);
  }

  static void showError(BuildContext context, String message) {
    show(context, message, AppSnackBarKind.error);
  }

  static void showWarning(BuildContext context, String message) {
    show(context, message, AppSnackBarKind.warning);
  }

  static void showInfo(BuildContext context, String message) {
    show(context, message, AppSnackBarKind.info);
  }

  static void showSuccessWithMessenger(
    ScaffoldMessengerState messenger,
    MediaQueryData mediaQuery,
    String message,
  ) {
    showFromMessenger(messenger, mediaQuery, message, AppSnackBarKind.success);
  }

  static void showErrorWithMessenger(
    ScaffoldMessengerState messenger,
    MediaQueryData mediaQuery,
    String message,
  ) {
    showFromMessenger(messenger, mediaQuery, message, AppSnackBarKind.error);
  }

  static void showWarningWithMessenger(
    ScaffoldMessengerState messenger,
    MediaQueryData mediaQuery,
    String message,
  ) {
    showFromMessenger(messenger, mediaQuery, message, AppSnackBarKind.warning);
  }

  static void showInfoWithMessenger(
    ScaffoldMessengerState messenger,
    MediaQueryData mediaQuery,
    String message,
  ) {
    showFromMessenger(messenger, mediaQuery, message, AppSnackBarKind.info);
  }
}
