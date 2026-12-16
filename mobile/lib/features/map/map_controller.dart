import 'package:octane/core/config/env_config.dart';
import 'package:octane/core/storage/pending_photo_store.dart';
import 'package:octane/features/stations/photo_queue_controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_repository.dart';

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(auth: ref.watch(authControllerProvider.notifier)),
);
final stationRepositoryProvider = Provider<StationRepository>((ref) {
  final store = ref.watch(pendingPhotoStoreProvider);
  return StationRepository(
    ref.watch(apiClientProvider),
    store is DriftPendingPhotoStore ? store.db : null,
  );
});
final locationServiceProvider = Provider<LocationService>(
  (ref) => LocationService(),
);

/// A camera center has no authority as a GPS reading.
class MapAnchor {
  const MapAnchor(this.latitude, this.longitude, [this.fix]);
  final double latitude, longitude;
  final GpsReading? fix;
  double get accuracy => fix?.accuracyMeters ?? 0;
}

class MapScreenData {
  const MapScreenData({
    required this.location,
    required this.nearby,
    this.limited = false,
  });
  final bool limited;

  final MapAnchor location;
  final NearbyStations nearby;
}

final mapControllerProvider =
    StateNotifierProvider<MapController, AsyncValue<MapScreenData>>((ref) {
      return MapController(
        ref.watch(locationServiceProvider),
        ref.watch(stationRepositoryProvider),
      );
    });

class MapController extends StateNotifier<AsyncValue<MapScreenData>> {
  MapController(this._locationService, this._stations)
    : super(const AsyncLoading());

  final LocationService _locationService;
  final StationRepository _stations;

  void adoptSelection(
    FuelStation station,
    GpsReading? fix, {
    NearbyStations? discovery,
  }) {
    _generation++;
    _area = null;
    _token?.cancel();
    final previous = state.valueOrNull;
    final source =
        (station.cachedAt != null
            ? const NearbyStations(
              radiusMeters: 5000,
              stations: [],
              cached: true,
            )
            : discovery) ??
        previous?.nearby ??
        const NearbyStations(radiusMeters: 5000, stations: []);
    final location =
        previous?.location ??
        MapAnchor(
          fix?.latitude ?? station.latitude,
          fix?.longitude ?? station.longitude,
          fix,
        );
    state = AsyncData(
      MapScreenData(
        location: location,
        nearby: source.withStations([
          ...source.stations.where((s) => s.id != station.id),
          station,
        ]),
      ),
    );
  }

  CancelToken? _token;
  int _generation = 0;
  ({double lat, double lng, double radius})? _area;
  Future<void> refreshArea() async {
    final data = state.valueOrNull;
    if (data == null) return;
    final area = _area;
    _area = null;
    await viewport(
      area?.lat ?? data.location.latitude,
      area?.lng ?? data.location.longitude,
      (area?.radius ?? data.nearby.radiusMeters) / 1.25,
    );
  }

  void cancelMovement() {
    if (_token == null || _token!.isCancelled) return;
    _generation++;
    _token?.cancel();
    _token = null;
    _area = null;
  }

  Future<void> viewport(double lat, double lng, double extent) async {
    final current = state.valueOrNull;
    if (current == null) return;
    // Keep nearby stations in reach even at street zoom. A truncated
    // response can still drill down to a smaller area to reveal more pins.
    final floor =
        current.nearby.hasMore ? 500.0 : current.nearby.defaultRadiusMeters;
    final radius =
        (extent * 1.25).clamp(floor, current.nearby.maxRadiusMeters).toDouble();
    final previous = _area;
    if (previous != null &&
        (!current.nearby.hasMore || previous.radius <= radius) &&
        Geolocator.distanceBetween(lat, lng, previous.lat, previous.lng) +
                extent.clamp(0, radius) <=
            previous.radius) {
      return;
    }
    _area = (lat: lat, lng: lng, radius: radius);
    final generation = ++_generation;
    _token?.cancel();
    final token = _token = CancelToken();
    try {
      final result = await _stations.viewport(lat, lng, radius, token);
      if (mounted && generation == _generation) {
        _token = null;
        state = AsyncData(
          MapScreenData(
            location: current.location,
            nearby: result.withStations([
              for (final station in result.stations)
                station.copyWith(
                  hasDistance: current.location.fix != null,
                  distanceMeters: Geolocator.distanceBetween(
                    current.location.latitude,
                    current.location.longitude,
                    station.latitude,
                    station.longitude,
                  ),
                ),
            ]),
            limited: extent > radius,
          ),
        );
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        _area = null;
        state = AsyncData(
          MapScreenData(
            location: current.location,
            nearby: current.nearby,
            limited: true,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _token?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    _token?.cancel();
    _token = null;
    _area = null;
    final generation = ++_generation;
    state = const AsyncLoading();
    final result = await AsyncValue.guard(() async {
      GpsReading? reading;
      try {
        reading = await _locationService.browse().timeout(
          const Duration(seconds: 8),
        );
      } on Exception {
        // Browse the supported area even if location access is unavailable.
      }
      final location = MapAnchor(
        reading?.latitude ?? EnvConfig.initialLatitude,
        reading?.longitude ?? EnvConfig.initialLongitude,
        reading,
      );
      final nearby = await _stations.getNearby(
        latitude: location.latitude,
        longitude: location.longitude,
      );
      return MapScreenData(
        location: location,
        nearby:
            reading == null
                ? nearby.withStations([
                  for (final station in nearby.stations)
                    station.copyWith(hasDistance: false),
                ])
                : nearby,
      );
    });
    if (mounted && generation == _generation) {
      final data = result.valueOrNull;
      if (data != null && !data.nearby.hasMore && !data.nearby.cached) {
        _area = (
          lat: data.location.latitude,
          lng: data.location.longitude,
          radius: data.nearby.radiusMeters,
        );
      }
      state = result;
    }
  }
}
