// lib/core/constants/app_constants.dart

/// Global UI constants shared across the app.
abstract final class AppConstants {
  /// Brand identity.
  static const String appName = 'Burush';
  static const String tagline = 'A clean canvas for pure creativity.';

  /// Corner radii used across all surfaces.
  static const double cornerRadiusSmall = 8.0;
  static const double cornerRadius = 16.0;
  static const double cornerRadiusLarge = 28.0;
  static const double cornerRadiusPanel = 22.0;

  /// Base spacing scale (4dp grid).
  static const double spacingXs = 4.0;
  static const double spacingSm = 8.0;
  static const double spacingMd = 16.0;
  static const double spacingLg = 24.0;
  static const double spacingXl = 32.0;

  /// Animation durations.
  static const Duration durationInstant = Duration(milliseconds: 80);
  static const Duration durationFast = Duration(milliseconds: 150);
  static const Duration durationMedium = Duration(milliseconds: 250);
  static const Duration durationSlow = Duration(milliseconds: 400);

  /// Press-down feedback for toolbar controls (scale 1.0 → 0.9, easeOut).
  static const Duration durationPress = Duration(milliseconds: 100);

  /// Toolbar repositioning / expansion feel (220 ms, easeOutCubic).
  static const Duration durationToolbar = Duration(milliseconds: 220);

  /// Minimum touch target size (Material guidance).
  static const double minTouchTarget = 48.0;

  // --- Drawing & Canvas Defaults ---
  /// Default stroke width. Deliberately equal to [strokeWidthMedium] so the
  /// medium width dot is highlighted in the toolbar on startup.
  static const double defaultStrokeWidth = strokeWidthMedium;
  static const double minStrokePointDistance = 2.0;
  static const double minStrokePointDistanceSquared = 4.0;

  // --- Toolbar & Glassmorphism ---
  static const double glassBlurSigma = 12.0;
  static const double glassSurfaceOpacity = 0.7;

  // --- Stroke Width Presets ---
  static const double strokeWidthThin = 2.0;
  static const double strokeWidthMedium = 6.0;
  static const double strokeWidthThick = 12.0;
}
