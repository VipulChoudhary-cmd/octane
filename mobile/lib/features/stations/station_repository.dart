import 'dart:convert';
import 'dart:async';
import 'package:drift/drift.dart' show Variable;
import 'package:geolocator/geolocator.dart';
import 'package:octane/core/storage/pending_photo_store.dart';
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
  StationRepository(this._client, [this._db]);
  final PhotoQueueDatabase? _db;
  Future<void> _save(List rows, int stamp) async {
    final db = _db;
    if (db == null) return;
    try {
      await db.transaction(() async {
        for (final row in rows) {
          final json = row as Map<String, dynamic>;
          if (excludedDirectoryStationIds.contains(json['id'])) continue;
          // The client distance can reveal the search origin and changes on every read.
          final payload = jsonEncode({...json}..remove('distance_m'));
          if (payload.length > 65536) continue;
          await db.customStatement(
            'INSERT INTO public_cache VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET synced=excluded.synced,payload=excluded.payload WHERE excluded.synced>=public_cache.synced',
            [json['id'], stamp, payload],
          );
        }
        await db.customStatement(
          'DELETE FROM public_cache WHERE id IN (SELECT id FROM public_cache WHERE id != ? ORDER BY synced DESC LIMIT -1 OFFSET 500)',
          ['catalog'],
        );
      });
    } catch (_) {
      /* Cache failures must never mask a successful read. */
    }
  }

  Future<List<Map<String, dynamic>>> _read([String? id]) async {
    final result = <Map<String, dynamic>>[];
    try {
      final rows =
          await _db
              ?.customSelect(
                'SELECT * FROM public_cache WHERE id ${id == null ? '!= ?' : '= ?'} ORDER BY synced DESC',
                variables: [Variable.withString(id ?? 'catalog')],
              )
              .get();
      for (final row in rows ?? []) {
        try {
          final json = jsonDecode(row.data['payload']) as Map<String, dynamic>;
          if (excludedDirectoryStationIds.contains(json['id'])) continue;
          json['_cached'] = row.data['synced'];
          if (id != 'catalog') FuelStation.fromJson(json);
          result.add(json);
        } catch (_) {
          continue;
        }
      }
    } catch (_) {
      return [];
    }
    return result;
  }

  final ApiClient _client;

  Future<void> forgetStation(String id) async {
    try {
      await _db?.customStatement('DELETE FROM public_cache WHERE id=?', [id]);
    } catch (_) {
      // A cache failure does not roll back a confirmed server change.
    }
  }

  Future<StationDetailsData> getDetails(String id) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    try {
      final response = await _client.get<Map<String, dynamic>>('/stations/$id');
      final result = StationDetailsData.fromJson(response.data!);
      await _save([response.data!], stamp);
      return result;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await forgetStation(id);
      }
      if (!ApiClient.temporary(e)) rethrow;
      final row = (await _read(id)).firstOrNull;
      if (row == null) rethrow;
      return StationDetailsData.fromJson({
        'report_count': 0,
        'evidence_count': 0,
        ...row,
      });
    }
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
    try {
      final response = await _client.get<Map<String, dynamic>>(
        ApiEndpoints.fuelTypes,
      );
      final catalog = FuelCatalog.fromJson(response.data!);
      await _save([
        {...response.data!, 'id': 'catalog'},
      ], DateTime.now().millisecondsSinceEpoch);
      return catalog;
    } on DioException catch (e) {
      if (!ApiClient.temporary(e)) rethrow;
      final row = (await _read('catalog')).firstOrNull;
      if (row == null) rethrow;
      return FuelCatalog.fromJson(row);
    }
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

  Future<NearbyStations> viewport(
    double lat,
    double lng,
    double radius,
    CancelToken token,
  ) async {
    return _near(lat, lng, DiscoveryFilters(radiusMeters: radius), token);
  }

  Future<NearbyStations> mapViewport({
    required double south,
    required double west,
    required double north,
    required double east,
    required double zoom,
    required CancelToken token,
    List<String> fuelIds = const [],
    bool hideUnavailable = false,
    bool evOnly = false,
  }) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final response = await _client.readPublic<Map<String, dynamic>>(
      '/stations/map',
      cancelToken: token,
      queryParameters: {
        'south': south,
        'west': west,
        'north': north,
        'east': east,
        'zoom': zoom,
        if (fuelIds.isNotEmpty) 'fuel_type_ids': fuelIds,
        'hide_unavailable': hideUnavailable,
        'ev_only': evOnly,
      },
      options: Options(listFormat: ListFormat.multi),
    );
    final result = NearbyStations.fromJson({
      ...response.data!,
      '_ev_only': evOnly,
    });
    // Show a successful response immediately; disk cache work is independent.
    if (!token.isCancelled)
      unawaited(
        _save([
          for (final row in response.data!['stations'])
            {
              ...row as Map<String, dynamic>,
              'freshness_policy': response.data!['freshness_policy'],
            },
        ], stamp),
      );
    return result;
  }

  Future<NearbyStations> getNearby({
    required double latitude,
    required double longitude,
    double radiusMeters = 5000,
  }) => _near(
    latitude,
    longitude,
    DiscoveryFilters(radiusMeters: radiusMeters),
    null,
  );
  Future<NearbyStations> discover({
    required double latitude,
    required double longitude,
    required DiscoveryFilters filters,
  }) => _near(latitude, longitude, filters, null);

  Future<NearbyStations> _near(
    double lat,
    double lng,
    DiscoveryFilters filters,
    CancelToken? token,
  ) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    try {
      final response = await _client.readPublic<Map<String, dynamic>>(
        ApiEndpoints.nearbyStations,
        cancelToken: token,
        queryParameters: {
          'latitude': lat,
          'longitude': lng,
          ...filters.toQuery(),
          if (token != null) 'limit': 200,
        },
        options: Options(listFormat: ListFormat.multi),
      );
      final result = NearbyStations.fromJson({
        ...response.data!,
        '_ev_only': filters.evOnly,
      });
      if (token?.isCancelled != true) {
        await _save([
          for (final row in response.data!['stations'])
            {
              ...row as Map<String, dynamic>,
              'freshness_policy': response.data!['freshness_policy'],
            },
        ], stamp);
      }
      return result;
    } on DioException catch (e) {
      if (!ApiClient.temporary(e)) rethrow;
      final matches = <FuelStation>[];
      for (final row in await _read()) {
        final s = FuelStation.fromJson(row);
        final d = Geolocator.distanceBetween(lat, lng, s.latitude, s.longitude);
        if (d > filters.radiusMeters) continue;
        if (![s.name, s.brand, s.address, s.locality]
            .join(' ')
            .toLowerCase()
            .contains(filters.query.trim().toLowerCase())) {
          continue;
        }
        if (filters.evOnly && !s.isEv) continue;
        if (filters.verification != 'ALL' &&
            s.verified != (filters.verification == 'VERIFIED')) {
          continue;
        }
        if ((filters.fuelIds.isNotEmpty || filters.availability != null) &&
            !s.fuels.any(
              (f) =>
                  (filters.fuelIds.isEmpty || filters.fuelIds.contains(f.id)) &&
                  (filters.availability == null ||
                      (filters.availability == 'UNKNOWN' &&
                          f.availability == FuelAvailability.unknown) ||
                      (filters.availability == 'STALE' &&
                          f.freshness == 'STALE') ||
                      (f.freshness == 'FRESH' &&
                          filters.availability ==
                              f.availability.name.toUpperCase())),
            )) {
          continue;
        }
        matches.add(FuelStation.fromJson({...row, 'distance_m': d}));
      }
      return NearbyStations(
        radiusMeters: filters.radiusMeters,
        stations: matches,
        cached: true,
        evOnly: filters.evOnly,
      );
    }
  }

  Future<List<dynamic>> confirmations(String station, String user) async =>
      (await _client.get<List<dynamic>>(
        '/reports/confirmations/$station',
        userId: user,
      )).data!;
  Future<Map<String, dynamic>> visit(
    String operation,
    String user,
    Map<String, dynamic> payload,
    String key,
  ) async {
    Future<Map<String, dynamic>> send() async =>
        (await _client.post<Map<String, dynamic>>(
          '/reports/$operation',
          userId: user,
          data: payload,
          options: Options(headers: {'Idempotency-Key': key}),
        )).data!;
    try {
      return await send();
    } on DioException catch (error) {
      // Only retry the keyed, JSON-only confirmation after a lost response.
      if (operation != 'confirmations' ||
          error.type != DioExceptionType.receiveTimeout) {
        rethrow;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      return send();
    }
  }

  Future<Map<String, dynamic>> adminUpdate(
    String user,
    Map<String, dynamic> payload,
    String key,
  ) async =>
      (await _client.post<Map<String, dynamic>>(
        '/admin/availability',
        userId: user,
        data: payload,
        options: Options(headers: {'Idempotency-Key': key}),
      )).data!;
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
