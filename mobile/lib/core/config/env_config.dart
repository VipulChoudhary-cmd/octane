/// Mobile environment and runtime configuration.
class EnvConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000/api/v1', // Android emulator default
  );

  static const String mapStyleUrl = String.fromEnvironment(
    'MAP_STYLE_URL',
    defaultValue: 'https://tiles.openfreemap.org/styles/liberty',
  );

  // Focus Coordinates: Nerul, Navi Mumbai, India
  static const double initialLatitude = 19.0330;
  static const double initialLongitude = 73.0160;
  static const double initialZoom = 14.0;

  // Geographic Thresholds (synced with backend defaults, in meters)
  static const double verifiedDistanceM = 50.0;
  static const double possibleDistanceM = 150.0;
  static const double duplicateWarningDistanceM = 50.0;
  static const double maxGpsAccuracyM = 35.0;
}
