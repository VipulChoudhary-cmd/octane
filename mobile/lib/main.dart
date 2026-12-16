import 'package:octane/features/stations/discovery_tools.dart';
import 'package:octane/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:octane/startup.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/app.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (kReleaseMode &&
      (!EnvConfig.releaseUrl(EnvConfig.apiBaseUrl) ||
          !EnvConfig.authConfigured)) {
    runApp(
      MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        debugShowCheckedModeBanner: false,
        home: const Scaffold(
          body: Center(
            child: Text(
              'Invalid release configuration. Contact the app administrator.',
            ),
          ),
        ),
      ),
    );
    return;
  }
  await loadPreferences();
  SupabaseClient? client;
  String? setupError;
  if (EnvConfig.authConfigured) {
    try {
      await Supabase.initialize(
        url: EnvConfig.supabaseUrl,
        publishableKey: EnvConfig.supabaseClientKey,
        debug: false,
      );
      client = Supabase.instance.client;
    } catch (_) {
      setupError =
          'Authentication could not start. Check the Supabase configuration.';
    }
  } else {
    setupError =
        'Login is unavailable until Supabase is configured. You can browse as a guest.';
  }
  runApp(
    ProviderScope(
      overrides: [
        supabaseClientProvider.overrideWithValue(client),
        authSetupErrorProvider.overrideWithValue(setupError),
      ],
      child:
          kReleaseMode ? const Startup(child: OctaneApp()) : const OctaneApp(),
    ),
  );
}
