// lib/core/theme/app_theme.dart
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/material.dart';

import '../constants/app_constants.dart';

/// Central theme configuration for the app.
///
/// Both themes are built on [FlexScheme.greyLaw], a restrained, neutral grey
/// scheme that reads like premium stationery. Material 3 is enabled and all
/// surfaces share a single rounded radius for a calm, minimal aesthetic.
abstract final class AppTheme {
  /// Light theme — bright paper, soft grey surfaces.
  static ThemeData get light => FlexThemeData.light(
    scheme: FlexScheme.greyLaw,
    surfaceMode: FlexSurfaceMode.highScaffoldLowSurface,
    blendLevel: 12,
    appBarStyle: FlexAppBarStyle.background,
    appBarElevation: 0,
    subThemesData: const FlexSubThemesData(
      defaultRadius: AppConstants.cornerRadius,
    ),
    useMaterial3: true,
  );

  /// Dark theme — deep ink, with true-black surfaces on OLED displays.
  static ThemeData get dark => FlexThemeData.dark(
    scheme: FlexScheme.greyLaw,
    surfaceMode: FlexSurfaceMode.highScaffoldLowSurface,
    blendLevel: 12,
    appBarStyle: FlexAppBarStyle.background,
    appBarElevation: 0,
    subThemesData: const FlexSubThemesData(
      defaultRadius: AppConstants.cornerRadius,
    ),
    darkIsTrueBlack: true,
    useMaterial3: true,
  );
}
