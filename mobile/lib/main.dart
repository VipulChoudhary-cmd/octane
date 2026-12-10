import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/app.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
      child: const OctaneApp(),
    ),
  );
}
