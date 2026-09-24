import 'package:octane/core/network/api_client.dart';
import 'package:octane/core/network/api_endpoints.dart';
import 'package:octane/features/stations/station.dart';

class StationRepository {
  StationRepository(this._client);

  final ApiClient _client;

  Future<NearbyStations> getNearby({
    required double latitude,
    required double longitude,
    double radiusMeters = 5000,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      ApiEndpoints.nearbyStations,
      queryParameters: {
        'latitude': latitude,
        'longitude': longitude,
        'radius_m': radiusMeters,
      },
    );
    return NearbyStations.fromJson(response.data!);
  }

  Future<Map<String, dynamic>> submitAvailability({
    required String stationId,
    required String fuelTypeId,
    required String availabilityStatus,
    required double latitude,
    required double longitude,
    required double gpsAccuracyMeters,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.submitAvailability,
      data: {
        'station_id': stationId,
        'fuel_type_id': fuelTypeId,
        'availability_status': availabilityStatus,
        'latitude': latitude,
        'longitude': longitude,
        'gps_accuracy_meters': gpsAccuracyMeters,
      },
    );
    return response.data!;
  }
}
