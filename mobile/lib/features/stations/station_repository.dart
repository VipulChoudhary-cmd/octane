import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/core/network/api_endpoints.dart';
import 'package:octane/features/stations/report_image.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_contribution.dart';
import 'package:octane/features/stations/discovery_filters.dart';
import 'package:octane/features/stations/history.dart';

class StationRepository {
  StationRepository(this._client);

  final ApiClient _client;

  Future<StationDetailsData> getDetails(String id) async {
    final response = await _client.get<Map<String, dynamic>>(
      '${ApiEndpoints.stations}/$id',
    );
    return StationDetailsData.fromJson(response.data!);
  }

  Future<HistoryPage> getHistory(
    String path, {
    String? userId,
    String? fuelId,
    int limit = 20,
    int offset = 0,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      path,
      userId: userId,
      queryParameters: {
        'limit': limit,
        'offset': offset,
        if (fuelId != null) 'fuel_type_id': fuelId,
      },
    );
    return HistoryPage.fromJson(response.data!);
  }

  Future<FuelCatalog> getFuelCatalog() async {
    final response = await _client.get<Map<String, dynamic>>(
      ApiEndpoints.fuelTypes,
    );
    return FuelCatalog.fromJson(response.data!);
  }

  Future<List<DuplicateCandidate>> checkDuplicates({
    required double latitude,
    required double longitude,
    required String name,
    required String brand,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      ApiEndpoints.checkDuplicate,
      queryParameters: {
        'latitude': latitude,
        'longitude': longitude,
        'name': name,
        'brand': brand,
      },
    );
    return (response.data!['candidates'] as List)
        .map((c) => DuplicateCandidate.fromJson(c as Map<String, dynamic>))
        .toList();
  }

  Future<FuelStation> createStation({
    required String userId,
    required StationContribution contribution,
    String? idempotencyKey,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.stations,
      userId: userId,
      data: contribution.toJson(),
      options: Options(
        headers: {
          if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
        },
      ),
    );
    return FuelStation.fromJson(response.data!);
  }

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

  Future<NearbyStations> discover({
    required double latitude,
    required double longitude,
    required DiscoveryFilters filters,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      ApiEndpoints.nearbyStations,
      queryParameters: {
        'latitude': latitude,
        'longitude': longitude,
        ...filters.toQuery(),
      },
      options: Options(listFormat: ListFormat.multi),
    );
    return NearbyStations.fromJson(response.data!);
  }

  Future<Map<String, dynamic>> submitAvailability({
    required String userId,
    required String stationId,
    required String fuelTypeId,
    required String availabilityStatus,
    required double latitude,
    required double longitude,
    required double gpsAccuracyMeters,
    String? idempotencyKey,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.submitAvailability,
      userId: userId,
      options: Options(
        headers: {
          if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
        },
      ),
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

  Future<ImageUploadReceipt> uploadEvidence({
    required String userId,
    required String reportId,
    required XFile image,
  }) async {
    final form = FormData.fromMap({
      'image_file': await MultipartFile.fromFile(
        image.path,
        filename: image.name,
      ),
    });
    final response = await _client.post<Map<String, dynamic>>(
      ApiEndpoints.reportImages(reportId),
      userId: userId,
      data: form,
      options: Options(contentType: Headers.multipartFormDataContentType),
    );
    return ImageUploadReceipt.fromJson(response.data!);
  }

  Future<List<StationImageEvidence>> getStationEvidence(
    String stationId,
  ) async {
    final response = await _client.get<List<dynamic>>(
      ApiEndpoints.stationImages(stationId),
    );
    return (response.data ?? const <dynamic>[])
        .map(
          (image) =>
              StationImageEvidence.fromJson(image as Map<String, dynamic>),
        )
        .toList(growable: false);
  }
}
