import 'package:flutter/material.dart';
import 'package:octane/core/theme/app_theme.dart';
import 'package:octane/routing/app_router.dart';

/// Main application widget with GoRouter and theme configuration.
class OctaneApp extends StatelessWidget {
  const OctaneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Octane',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark, // Default to modern map-first dark theme
      routerConfig: appRouter,
    );
  }
}
