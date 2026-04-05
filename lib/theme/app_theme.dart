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

  // --- Activity categories ---
  static const Color activitySleep = Color(0xFF6366F1);
  static const Color activityWalk = Color(0xFF10B981);
  static const Color activityRun = Color(0xFFF59E0B);
  static const Color activitySteps = Color(0xFFEC4899);

  // Legacy aliases
  static const Color activityRest = activitySleep;
  static const Color activityPottering = activityWalk;
  static const Color activityPlay = activityRun;
  static const Color activityActive = activityRun;

  // --- Charts ---
  static const Color chartLine = Color(0xFF6366F1);
  static const Color chartFill = Color(0x336366F1);
  static const Color chartGrid = divider;
}

// =============================================================================
// TYPOGRAPHY
// =============================================================================

abstract final class AppTextStyles {
  static const TextStyle heading1 = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
    fontStyle: FontStyle.italic,
  );
  static const TextStyle heading2 = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );
  static const TextStyle heading3 = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static const TextStyle bodyLarge = TextStyle(
    fontSize: 16,
    color: AppColors.textPrimary,
  );
  static const TextStyle bodyMedium = TextStyle(
    fontSize: 14,
    color: AppColors.textSecondary,
  );
  static const TextStyle bodySmall = TextStyle(
    fontSize: 12,
    color: AppColors.textMuted,
  );

  static const TextStyle percentageLarge = TextStyle(
    fontSize: 48,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );
  static const TextStyle activityValue = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.bold,
    color: AppColors.textPrimary,
  );
  static const TextStyle activityLabel = TextStyle(
    fontSize: 12,
    color: AppColors.textSecondary,
  );

  // Chip / badge / tag text
  static const TextStyle chipLabel = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
  );

  // Tooltip text (light-on-dark)
  static const TextStyle tooltip = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w500,
    color: AppColors.onOverlay,
  );

  // Axis label
  static const TextStyle axisLabel = TextStyle(
    fontSize: 9,
    color: AppColors.textMuted,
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
        color: Colors.black.withValues(alpha: 0.04),
        blurRadius: 8,
        offset: const Offset(0, 2),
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
        color: Colors.black.withValues(alpha: 0.12),
        blurRadius: 12,
        offset: const Offset(0, 4),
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
      tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
      elevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
      iconTheme: IconThemeData(color: AppColors.textSecondary),
    ),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(
          horizontal: UiConfig.paddingLarge,
          vertical: 14,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        ),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        side: const BorderSide(color: AppColors.primary, width: 1.5),
        padding: const EdgeInsets.symmetric(
          horizontal: UiConfig.paddingLarge,
          vertical: 14,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        ),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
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
        vertical: 14,
      ),
      labelStyle: const TextStyle(color: AppColors.textSecondary),
      hintStyle: const TextStyle(color: AppColors.textMuted),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.divider,
      thickness: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.textPrimary,
      contentTextStyle: const TextStyle(color: Colors.white),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiConfig.radiusSmall),
      ),
      behavior: SnackBarBehavior.floating,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: AppDecorations.overlay,
      textStyle: AppTextStyles.tooltip,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
