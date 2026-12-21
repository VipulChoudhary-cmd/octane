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
  /// Foreground navigation only. No background service or notification is used.
  Stream<GpsReading> watchNavigation() async* {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Location services are disabled.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception('Precise location permission is required.');
    }
    await for (final position in Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 5,
        intervalDuration: const Duration(seconds: 2),
      ),
    )) {
      yield GpsReading(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyMeters: position.accuracy,
        timestamp: position.timestamp,
      );
    }
  }

  /// Request permission and fetch current high-accuracy device position.
  Future<GpsReading> getCurrentLocation({Duration? timeLimit}) =>
      _fix(LocationAccuracy.high, timeLimit);
  Future<GpsReading> browse() => _fix(LocationAccuracy.medium, null);
  Future<GpsReading> _fix(
    LocationAccuracy accuracy,
    Duration? timeLimit,
  ) async {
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
      desiredAccuracy: accuracy,
      timeLimit: timeLimit ?? const Duration(seconds: 20),
    );

    // A browsing fix must never stand in for a fresh contribution fix.
    if (accuracy == LocationAccuracy.high &&
        DateTime.now().difference(position.timestamp).abs() >
            const Duration(seconds: 20)) {
      throw Exception('A fresh location is required. Please retry.');
    }
    return GpsReading(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      altitude: position.altitude,
      timestamp: position.timestamp,
    );
  }
}
