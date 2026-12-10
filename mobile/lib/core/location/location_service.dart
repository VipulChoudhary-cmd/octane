import 'package:geolocator/geolocator.dart';

/// GPS Location reading containing geodetic coordinates, accuracy, and timestamp.
class GpsReading {
  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final double? altitude;
  final DateTime timestamp;

  GpsReading({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    this.altitude,
    required this.timestamp,
  });
}

/// Service managing device location acquisition and permission checks.
class LocationService {
  /// Request permission and fetch current high-accuracy device position.
  Future<GpsReading> getCurrentLocation({Duration? timeLimit}) async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception("Location services are disabled on device.");
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception("Location permissions are denied.");
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception(
        "Location permissions are permanently denied, enable in settings.",
      );
    }

    Position position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
      timeLimit: timeLimit ?? const Duration(seconds: 20),
    );

    return GpsReading(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      altitude: position.altitude,
      timestamp: position.timestamp,
    );
  }
}
