// lib/main.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'features/drawing/presentation/drawing_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: BurushApp()));
}

/// Root application widget.
///
/// Sets up the Riverpod [ProviderScope] above the whole tree and configures
/// the [MaterialApp] with the app's light and dark [AppTheme]s, following the
/// system brightness. The single screen of the app is the [DrawingScreen].
class BurushApp extends StatelessWidget {
  const BurushApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      home: const DrawingScreen(),
    );
  }
}
