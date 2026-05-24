import 'package:flutter/material.dart';

/// User interface layout and sizing constants.
///
/// Use [UiInsets] for common [EdgeInsets] recipes. Prefer these values over
/// numeric literals so cards, sheets, chips, and text blocks stay aligned.
abstract final class UiConfig {
  // --- Padding scale (4-based) ---------------------------------------------
  static const double paddingMicro = 2.0;
  static const double paddingXSmall = 4.0;
  static const double paddingSlim = 6.0;
  static const double paddingSmall = 8.0;
  static const double paddingCompact = 12.0;
  static const double paddingMedium = 16.0;
  static const double paddingLarge = 24.0;
  static const double paddingXLarge = 32.0;

  /// Vertical inset for primary/outlined buttons and dense text fields.
  static const double paddingButtonVertical = 14.0;

  /// Pill badges (status, rhythm filters) — matches original compact pills.
  static const double paddingBadgeH = 10.0;
  static const double paddingBadgeV = 5.0;

  // --- Corner radius scale -------------------------------------------------
  static const double radiusHandle = 2.0;
  static const double radiusXS = 4.0;
  static const double radiusSmall = 8.0;
  static const double radiusMedium = 12.0;
  static const double radiusLarge = 16.0;
  static const double radiusXLarge = 20.0;
  static const double radiusXXLarge = 24.0;
  static const double radiusHero = 28.0;

  /// Pill / capsule corner (status chips, env badge).
  static const double radiusPill = 999.0;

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

/// Elevation scale (Material layers) — use instead of ad-hoc literals.
abstract final class UiElevation {
  static const double none = 0;
  static const double low = 2;
  static const double medium = 4;
  static const double high = 8;
}

/// Card / floating surface shadow — one recipe site-wide.
abstract final class UiShadow {
  static const double cardBlurRadius = 8;
  static const Offset cardOffset = Offset(0, 2);
  static const double cardAlpha = 0.04;

  static const double overlayBlurRadius = 12;
  static const Offset overlayOffset = Offset(0, 4);
  static const double overlayAlpha = 0.12;
}

/// Standard [EdgeInsets] — use for cards, sheets, banners, and list bodies.
abstract final class UiInsets {
  static const EdgeInsets zero = EdgeInsets.zero;

  /// Full-bleed card / section interior (24).
  static const EdgeInsets card = EdgeInsets.all(UiConfig.paddingLarge);

  /// Compact card or list tile block (12).
  static const EdgeInsets cardCompact = EdgeInsets.all(UiConfig.paddingCompact);

  /// Modal sheet body (e.g. add pet, calibration).
  static const EdgeInsets sheetBody = EdgeInsets.symmetric(
    horizontal: UiConfig.paddingLarge,
    vertical: UiConfig.paddingLarge,
  );

  /// Screen horizontal gutters only.
  static const EdgeInsets screenHorizontal = EdgeInsets.symmetric(
    horizontal: UiConfig.paddingMedium,
  );

  /// List row with comfortable vertical rhythm.
  static const EdgeInsets listRow = EdgeInsets.symmetric(
    horizontal: UiConfig.paddingMedium,
    vertical: UiConfig.paddingSmall,
  );

  /// Pill / badge interior (status chips, small filters).
  static const EdgeInsets badge = EdgeInsets.symmetric(
    horizontal: UiConfig.paddingBadgeH,
    vertical: UiConfig.paddingBadgeV,
  );

  /// Dialog outer insets (horizontal / vertical).
  static const EdgeInsets dialogOuter = EdgeInsets.symmetric(
    horizontal: UiConfig.paddingMedium,
    vertical: UiConfig.paddingLarge,
  );

  /// Dialog title row (bottom gap to content).
  static const EdgeInsets dialogHeader = EdgeInsets.fromLTRB(
    UiConfig.paddingMedium,
    UiConfig.paddingMedium,
    UiConfig.paddingMedium,
    UiConfig.paddingSmall,
  );

  /// Auto-sync style top banner: sides + top, flush bottom.
  static const EdgeInsets bannerOuter = EdgeInsets.fromLTRB(
    UiConfig.paddingMedium,
    UiConfig.paddingSmall,
    UiConfig.paddingMedium,
    0,
  );

  /// Auto-sync inner card.
  static const EdgeInsets bannerInner = EdgeInsets.symmetric(
    horizontal: UiConfig.paddingMedium,
    vertical: UiConfig.paddingCompact,
  );

  /// Pet detail: hero block under photo (horizontal large, tight top, large bottom).
  static const EdgeInsets petDetailHero = EdgeInsets.fromLTRB(
    UiConfig.paddingLarge,
    UiConfig.paddingSmall,
    UiConfig.paddingLarge,
    UiConfig.paddingLarge,
  );

  /// Rhythm chart header strip.
  static const EdgeInsets rhythmHeader = EdgeInsets.fromLTRB(
    UiConfig.paddingCompact,
    UiConfig.paddingButtonVertical,
    UiConfig.paddingCompact,
    UiConfig.paddingSlim,
  );
}
