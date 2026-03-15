import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';

/// Color palette for the pet tracker application.
///
/// Uses a warm cream and orange color scheme designed to create
/// a friendly, pet-loving aesthetic.
abstract final class AppColors {
  // Background colors
  static const Color background = Color(0xFFFAF7F2);
  static const Color card = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFF5F0E8);

  // Primary accent colors
  static const Color primary = Color(0xFFF59E0B);
  static const Color primaryLight = Color(0xFFFEF3C7);
  static const Color primaryDark = Color(0xFFD97706);

  // Text colors
  static const Color textPrimary = Color(0xFF1F1F1F);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color textMuted = Color(0xFF9CA3AF);

  // Status colors
  static const Color success = Color(0xFF10B981);
  static const Color successLight = Color(0xFFD1FAE5);
  static const Color warning = Color(0xFFF59E0B);
  static const Color warningLight = Color(0xFFFEF3C7);
  static const Color error = Color(0xFFEF4444);

  // Component colors
  static const Color ring = Color(0xFF6366F1);
  static const Color divider = Color(0xFFE5E7EB);

  // Activity category colors (3-category model: Sleep, Active, Steps)
  static const Color activityRest = Color(0xFF6366F1);
  static const Color activityPottering = Color(0xFF10B981);
  static const Color activityPlay = Color(0xFFF59E0B);

  /// Active = walk + run (replaces Pottering in data foundation UI).
  static const Color activityActive = Color(0xFFF59E0B);

  // Chart colors
  static const Color chartLine = Color(0xFF6366F1);
  static const Color chartFill = Color(0x336366F1);

  // Legacy aliases for backward compatibility
  static const Color backgroundColor = background;
  static const Color cardColor = card;
  static const Color surfaceColor = surface;
  static const Color primaryColor = primary;
  static const Color successColor = success;
  static const Color warningColor = warning;
  static const Color errorColor = error;
  static const Color ringColor = ring;
  static const Color restColor = activityRest;
  static const Color potteringColor = activityPottering;
  static const Color playColor = activityPlay;
  static const Color activeColor = activityActive;
}

/// Typography styles for consistent text rendering.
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
}

/// Reusable box decorations for cards and containers.
abstract final class AppDecorations {
  static BoxDecoration get card => BoxDecoration(
    color: AppColors.card,
    borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withOpacity(0.04),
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
}

/// Application theme configuration.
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

  // Legacy alias
  static ThemeData get lightTheme => light;
}
