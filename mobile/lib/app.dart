import 'package:octane/features/admin/operations.dart';
import 'package:octane/features/profile/profile_screen.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/discovery_tools.dart';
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
    ref.watch(adminProvider);
    // A cold offline start cannot resolve the signed-in role. Recheck it
    // after a real station response instead of persisting privileges.
    ref.listen(mapControllerProvider, (previous, next) {
      final data = next.asData?.value;
      if (data == null || data.nearby.cached || data.limited) return;
      final profile = ref.read(currentProfileProvider);
      if (profile.hasError && !profile.isLoading) {
        ref.invalidate(currentProfileProvider);
      }
      if (previous?.valueOrNull?.nearby.cached == true ||
          ref.read(discoveryCatalogProvider).hasError) {
        ref.invalidate(discoveryCatalogProvider);
      }
    });
    return MaterialApp.router(
      title: 'Octane',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ref.watch(appearanceProvider),
      themeAnimationDuration:
          MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
      routerConfig: ref.watch(appRouterProvider),
    );
  }
}
