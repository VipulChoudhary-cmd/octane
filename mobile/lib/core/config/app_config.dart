import 'package:octane/core/config/env_config.dart';

/// Application metadata and runtime settings.
class AppConfig {
  static const String appName = "Octane";
  static const String appVersion = "0.1.0";
  
  final String apiBaseUrl;
  final String mapStyleUrl;
  final double defaultLatitude;
  final double defaultLongitude;

  const AppConfig({
    this.apiBaseUrl = EnvConfig.apiBaseUrl,
    this.mapStyleUrl = EnvConfig.mapStyleUrl,
    this.defaultLatitude = EnvConfig.initialLatitude,
    this.defaultLongitude = EnvConfig.initialLongitude,
  });
}
