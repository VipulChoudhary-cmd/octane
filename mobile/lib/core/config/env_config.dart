import 'dart:convert';

/// Mobile environment and runtime configuration.
class EnvConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseClientKey = String.fromEnvironment(
    'SUPABASE_CLIENT_KEY',
  );
  static bool get authConfigured =>
      supabaseUrl.startsWith('https://') &&
      isPublicSupabaseKey(supabaseClientKey);

  static const authCallbackUrl = 'io.octane.app://auth-callback/';

  static bool isPublicSupabaseKey(String key) {
    if (key.startsWith('sb_publishable_')) return true;
    // Legacy anon keys are JWTs. Refuse service-role/secret keys in the client.
    try {
      final parts = key.split('.');
      if (parts.length != 3) return false;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      return payload is Map && payload['role'] == 'anon';
    } catch (_) {
      return false;
    }
  }

  static bool releaseUrl(String value) {
    final u = Uri.tryParse(value);
    return u != null &&
        u.scheme == 'https' &&
        u.host.endsWith('.onrender.com') &&
        u.userInfo.isEmpty &&
        u.port == 443 &&
        !u.hasQuery &&
        !u.hasFragment &&
        u.path == '/api/v1';
  }

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000/api/v1', // Android emulator default
  );

  static const String mapStyleUrl = String.fromEnvironment(
    'MAP_STYLE_URL',
    defaultValue: 'https://tiles.openfreemap.org/styles/liberty',
  );

  // State overview used only for browsing; never stands in for a GPS fix.
  static const double initialLatitude = 19.05;
  static const double initialLongitude = 76.75;
  static const double coverageZoom = 6.5;
  static const double initialZoom = 14.0;

  // Geographic Thresholds (synced with backend defaults, in meters)
  static const double verifiedDistanceM = 50.0;
  static const double possibleDistanceM = 150.0;
  static const double duplicateWarningDistanceM = 50.0;
  static const double maxGpsAccuracyM = 35.0;
}
