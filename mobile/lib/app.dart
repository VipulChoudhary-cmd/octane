import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';
import 'package:octane/core/theme/app_theme.dart';
import 'package:octane/routing/app_router.dart';

/// Main application widget with GoRouter and theme configuration.
class OctaneApp extends ConsumerWidget {
  const OctaneApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep the account-scoped retry provider active so logout clears it even
    // when no station details sheet is open.
    ref.watch(pendingEvidenceUploadProvider);
    return MaterialApp.router(
      title: 'Octane',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark, // Default to modern map-first dark theme
      routerConfig: ref.watch(appRouterProvider),
    );
  }
}
