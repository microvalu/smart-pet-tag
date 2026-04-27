import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:smart_pet_tag/config/app_config.dart';

// =============================================================================
// COLORS
// =============================================================================

abstract final class AppColors {
  // --- Backgrounds ---
  static const Color background = Color(0xFFFAF7F2);
  static const Color card = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFF5F0E8);

  // --- Overlays (tooltips, popups, modals) ---
  static const Color overlay = Color(0xFF1F1F1F);
  static const Color overlayLight = Color(0xFFFFFBF5);
  static const Color onOverlay = Color(0xFFFFFFFF);
  static const Color onOverlaySecondary = Color(0xFFD1D5DB);

  // --- Primary accent ---
  static const Color primary = Color(0xFFF59E0B);
  static const Color primaryLight = Color(0xFFFEF3C7);
  static const Color primaryDark = Color(0xFFD97706);

  // --- Text ---
  static const Color textPrimary = Color(0xFF1F1F1F);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color textMuted = Color(0xFF9CA3AF);

  // --- Status ---
  static const Color success = Color(0xFF10B981);
  static const Color successLight = Color(0xFFD1FAE5);
  static const Color warning = Color(0xFFF59E0B);
  static const Color warningLight = Color(0xFFFEF3C7);
  static const Color error = Color(0xFFEF4444);
  static const Color errorLight = Color(0xFFFEE2E2);

  // --- Components ---
  static const Color ring = Color(0xFF6366F1);
  static const Color divider = Color(0xFFE5E7EB);

  // --- Activity categories (MLP) ---
  /// REST: low-motion wall time (binary classifier output).
  static const Color activityRest = Color(0xFF6366F1);

  /// ACTIVE: above-threshold motion wall time.
  static const Color activityActive = Color(0xFFF59E0B);

  /// Motion Index hero color (matches `ring`).
  static const Color activityIndex = Color(0xFF10B981);

  // --- Charts ---
  static const Color chartLine = Color(0xFF6366F1);
  static const Color chartFill = Color(0x336366F1);
  static const Color chartGrid = divider;
}

// =============================================================================
// TYPOGRAPHY — single numeric scale (use [AppFontSizes] or [AppTextStyles])
// =============================================================================

/// Allowed font sizes for the whole app. Do not use raw literals elsewhere.
abstract final class AppFontSizes {
  static const double micro = 10;
  static const double caption = 12;
  static const double body = 14;
  static const double title = 16;
  static const double headline = 18;
  static const double subtitle = 20;
  static const double h2 = 24;
  static const double h1 = 28;
  static const double metric = 32;
  static const double metricHero = 48;
}

abstract final class AppTextStyles {
  static const TextStyle heading1 = TextStyle(
    fontSize: AppFontSizes.h1,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
    fontStyle: FontStyle.italic,
  );
  static const TextStyle heading2 = TextStyle(
    fontSize: AppFontSizes.h2,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );
  static const TextStyle heading3 = TextStyle(
    fontSize: AppFontSizes.subtitle,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  /// App bar / screen section titles.
  static const TextStyle appBarTitle = TextStyle(
    fontSize: AppFontSizes.headline,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  /// Primary body (dense screens, list secondary lines).
  static const TextStyle bodyLarge = TextStyle(
    fontSize: AppFontSizes.title,
    color: AppColors.textPrimary,
  );
  static const TextStyle bodyMedium = TextStyle(
    fontSize: AppFontSizes.body,
    color: AppColors.textSecondary,
  );
  static const TextStyle bodySmall = TextStyle(
    fontSize: AppFontSizes.caption,
    color: AppColors.textMuted,
  );

  static const TextStyle percentageLarge = TextStyle(
    fontSize: AppFontSizes.metricHero,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );
  static const TextStyle activityValue = TextStyle(
    fontSize: AppFontSizes.headline,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );
  static const TextStyle activityLabel = TextStyle(
    fontSize: AppFontSizes.caption,
    color: AppColors.textSecondary,
  );

  /// Inline chips, rhythm filters, badges.
  static const TextStyle chipLabel = TextStyle(
    fontSize: AppFontSizes.caption,
    fontWeight: FontWeight.w600,
  );

  /// Tooltip / overlay hint (light on dark).
  static const TextStyle tooltip = TextStyle(
    fontSize: AppFontSizes.caption,
    fontWeight: FontWeight.w500,
    color: AppColors.onOverlay,
  );

  /// Chart axis / tiny labels.
  static const TextStyle axisLabel = TextStyle(
    fontSize: AppFontSizes.micro,
    color: AppColors.textMuted,
  );

  /// Day hero number (e.g. Motion Index).
  static const TextStyle metric = TextStyle(
    fontSize: AppFontSizes.metric,
    fontWeight: FontWeight.w800,
    color: AppColors.textPrimary,
    height: 1,
  );

  /// Supporting line under a metric (e.g. “/ 100”).
  static const TextStyle metricCaption = TextStyle(
    fontSize: AppFontSizes.body,
    fontWeight: FontWeight.w500,
    color: AppColors.textMuted,
  );

  /// Card / sheet primary label row.
  static const TextStyle label = TextStyle(
    fontSize: AppFontSizes.caption,
    letterSpacing: 0.4,
    fontWeight: FontWeight.w500,
    color: AppColors.textSecondary,
  );

  /// Form field captions (Name, Breed, …) in sheets and screens.
  static const TextStyle fieldLabel = TextStyle(
    fontSize: AppFontSizes.body,
    fontWeight: FontWeight.w500,
    color: AppColors.textSecondary,
  );

  /// SnackBar line (colour set per snack type in [AppSnackBars]).
  static const TextStyle snackBar = TextStyle(
    fontSize: AppFontSizes.body,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );
}

// =============================================================================
// DECORATIONS
// =============================================================================

abstract final class AppDecorations {
  static BoxDecoration get card => BoxDecoration(
    color: AppColors.card,
    borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: UiShadow.cardAlpha),
        blurRadius: UiShadow.cardBlurRadius,
        offset: UiShadow.cardOffset,
      ),
    ],
  );

  static BoxDecoration get cardSubtle => BoxDecoration(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
  );

  static BoxDecoration dashedBorder({Color? color}) => BoxDecoration(
    borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
    border: Border.all(color: color ?? AppColors.textMuted, width: 1.5),
  );

  /// Standard overlay decoration (tooltips, popups).
  static BoxDecoration get overlay => BoxDecoration(
    color: AppColors.overlay,
    borderRadius: BorderRadius.circular(UiConfig.radiusSmall),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: UiShadow.overlayAlpha),
        blurRadius: UiShadow.overlayBlurRadius,
        offset: UiShadow.overlayOffset,
      ),
    ],
  );

  /// Chip decoration builder.
  static BoxDecoration chip({required Color color, required bool active}) =>
      BoxDecoration(
        color: active ? color.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(UiConfig.radiusXLarge),
        border: Border.all(
          color: active ? color : AppColors.divider,
          width: 1.5,
        ),
      );

  /// Status badge decoration builder.
  static BoxDecoration badge({required Color color}) => BoxDecoration(
    color: color.withValues(alpha: 0.08),
    borderRadius: BorderRadius.circular(UiConfig.radiusXLarge),
  );

  /// Circular icon container.
  static BoxDecoration iconCircle({
    required Color color,
    double opacity = 0.1,
  }) => BoxDecoration(
    color: color.withValues(alpha: opacity),
    shape: BoxShape.circle,
  );
}

// =============================================================================
// CHART HELPERS
// =============================================================================

abstract final class AppChart {
  /// Standard tooltip configuration for fl_chart bar charts.
  static BarTouchTooltipData tooltip({
    required BarTooltipItem? Function(
      BarChartGroupData,
      int,
      BarChartRodData,
      int,
    )
    getItem,
  }) {
    return BarTouchTooltipData(
      tooltipRoundedRadius: UiConfig.radiusSmall,
      tooltipPadding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingSmall + UiConfig.paddingMicro,
        vertical: UiConfig.paddingSlim,
      ),
      getTooltipItem: getItem,
    );
  }

  /// Standard grid line.
  static FlLine get gridLine =>
      const FlLine(color: AppColors.chartGrid, strokeWidth: 0.5);

  /// Standard grid data (horizontal only).
  static FlGridData horizontalGrid({double interval = 25}) => FlGridData(
    show: true,
    drawVerticalLine: false,
    horizontalInterval: interval,
    getDrawingHorizontalLine: (_) => gridLine,
  );
}

// =============================================================================
// THEME
// =============================================================================

abstract final class AppTheme {
  static ThemeData get light => ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: AppColors.background,
    colorScheme: const ColorScheme.light(
      primary: AppColors.primary,
      secondary: AppColors.ring,
      surface: AppColors.card,
      error: AppColors.error,
      onPrimary: Colors.white,
      onSecondary: Colors.white,
      onSurface: AppColors.textPrimary,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      foregroundColor: AppColors.textPrimary,
      elevation: UiElevation.none,
      centerTitle: true,
      titleTextStyle: AppTextStyles.appBarTitle,
      iconTheme: IconThemeData(color: AppColors.textSecondary),
    ),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: UiElevation.none,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: UiElevation.none,
        padding: const EdgeInsets.symmetric(
          horizontal: UiConfig.paddingLarge,
          vertical: UiConfig.paddingButtonVertical,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        ),
        textStyle: AppTextStyles.bodyLarge.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        side: const BorderSide(color: AppColors.primary, width: 1.5),
        padding: const EdgeInsets.symmetric(
          horizontal: UiConfig.paddingLarge,
          vertical: UiConfig.paddingButtonVertical,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        ),
        textStyle: AppTextStyles.bodyLarge.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: AppColors.primary),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        borderSide: const BorderSide(color: AppColors.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        borderSide: const BorderSide(color: AppColors.error),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingMedium,
        vertical: UiConfig.paddingButtonVertical,
      ),
      labelStyle: const TextStyle(color: AppColors.textSecondary),
      hintStyle: const TextStyle(color: AppColors.textMuted),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.divider,
      thickness: 1,
    ),
    // Fallback only — real snackbars use [AppSnackBars] / [AppSnackBarLayout]
    // so every message shares the same bottom-center slot and margins.
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.textPrimary,
      contentTextStyle: AppTextStyles.snackBar.copyWith(color: Colors.white),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusSmall),
      ),
      behavior: SnackBarBehavior.floating,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: AppDecorations.overlay,
      textStyle: AppTextStyles.tooltip,
      padding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingCompact,
        vertical: UiConfig.paddingSmall,
      ),
      waitDuration: const Duration(milliseconds: 400),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
      ),
      titleTextStyle: AppTextStyles.heading3,
      contentTextStyle: AppTextStyles.bodyMedium,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(UiConfig.radiusXLarge),
        ),
      ),
    ),
    iconTheme: const IconThemeData(color: AppColors.textSecondary),
  );
}
