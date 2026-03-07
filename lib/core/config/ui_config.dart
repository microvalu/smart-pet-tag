/// User interface layout and sizing constants.
abstract final class UiConfig {
  /// Standard horizontal/vertical padding.
  static const double paddingSmall = 8.0;
  static const double paddingMedium = 16.0;
  static const double paddingLarge = 24.0;
  static const double paddingXLarge = 32.0;

  /// Standard border radius values.
  static const double radiusSmall = 8.0;
  static const double radiusMedium = 12.0;
  static const double radiusLarge = 16.0;
  static const double radiusXLarge = 20.0;

  /// Icon sizes.
  static const double iconSmall = 16.0;
  static const double iconMedium = 20.0;
  static const double iconLarge = 24.0;
  static const double iconXLarge = 36.0;

  /// Pet photo sizes.
  static const double photoSmall = 80.0;
  static const double photoMedium = 100.0;
  static const double photoLarge = 120.0;

  /// Chart dimensions.
  static const double chartHeight = 180.0;
  static const double chartBarWidth = 8.0;

  /// Animation durations.
  static const Duration animationFast = Duration(milliseconds: 200);
  static const Duration animationNormal = Duration(milliseconds: 300);
  static const Duration animationSlow = Duration(milliseconds: 500);
}
