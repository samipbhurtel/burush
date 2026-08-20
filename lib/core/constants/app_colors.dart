// lib/core/constants/app_colors.dart
import 'dart:ui';

/// The app's curated ink palette.
///
/// Every color is deliberately muted — desaturated, low-contrast tones that
/// read as premium stationery rather than a toy paint box. The palette is
/// intentionally small (8 colors) so the toolbar stays calm and the artist
/// never faces choice paralysis. White is included for drawing highlights on
/// darker surfaces.
abstract final class AppColors {
  /// Brand primary teal — active tool/toggle states, selection highlights.
  static const Color brandPrimary = Color(0xFF1C687C);

  /// Neutral dark gray for idle toolbar icons.
  static const Color iconGray = Color(0xFF5B5F66);

  /// Floating glass surface — near-opaque white (92%).
  static const Color glassWhite = Color(0xEBFFFFFF);

  /// Soft ink for shadows cast by floating surfaces.
  static const Color shadowInk = Color(0x1A000000);

  /// Soft black — the default ink.
  static const Color black = Color(0xFF262626);

  /// Warm paper white — for highlights on dark canvases.
  static const Color white = Color(0xFFF7F5F0);

  /// Muted dusty blue.
  static const Color softBlue = Color(0xFF6E93B0);

  /// Muted sage green.
  static const Color softGreen = Color(0xFF7FA583);

  /// Muted clay red.
  static const Color softRed = Color(0xFFB06E6E);

  /// Muted sand yellow.
  static const Color softYellow = Color(0xFFD3B26A);

  /// Muted lavender purple.
  static const Color softPurple = Color(0xFF9685B0);

  /// Muted terracotta orange.
  static const Color softOrange = Color(0xFFC98D64);

  /// The full palette in display order (used by the toolbar color picker).
  static const List<Color> palette = [
    black,
    white,
    softBlue,
    softGreen,
    softRed,
    softYellow,
    softPurple,
    softOrange,
  ];
}
