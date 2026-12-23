import 'dart:math' as math;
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
    this.updating = false,
    this.updateFailed = false,
    this.totalMapped,
  });
  final bool limited;
  final bool updating, updateFailed;
  final int? totalMapped;

  final MapAnchor location;
  final NearbyStations nearby;
}

class _MapWindow {
  const _MapWindow(
    this.south,
    this.west,
    this.north,
    this.east,
    this.zoom,
    this.fuels,
    this.hide,
    this.evOnly,
  );
  final double south, west, north, east, zoom;
  final List<String> fuels;
  final bool hide;
  final bool evOnly;
  bool contains(_MapWindow other) =>
      zoom.floor() == other.zoom.floor() &&
      hide == other.hide &&
      evOnly == other.evOnly &&
      fuels.join(',') == other.fuels.join(',') &&
      south <= other.south &&
      west <= other.west &&
      north >= other.north &&
      east >= other.east;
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

  void browsePlace(double latitude, double longitude) {
    _generation++;
    _token?.cancel();
    _token = null;
    _loadedWindow = null;
    _requestedWindow = null;
    _locating = false;
    final previous = state.valueOrNull;
    state = AsyncData(
      MapScreenData(
        // Preserve an actual GPS fix for station distances. A searched point is
        // only a camera target; it never becomes evidence of physical presence.
        location: previous?.location ?? MapAnchor(latitude, longitude),
        nearby:
            previous?.nearby ??
            const NearbyStations(radiusMeters: 5000, stations: []),
        totalMapped: _totalMapped,
      ),
    );
  }

  void adoptSelection(
    FuelStation station,
    GpsReading? fix, {
    NearbyStations? discovery,
  }) {
    _generation++;
    _loadedWindow = null;
    _requestedWindow = null;
    _locating = false;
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
        totalMapped: _totalMapped,
      ),
    );
  }

  CancelToken? _token;
  int _generation = 0;
  int? _totalMapped;
  bool _locating = false;
  _MapWindow? _loadedWindow, _requestedWindow;
  Future<void> refreshArea() async {
    final data = state.valueOrNull;
    if (data == null) return;
    final area = _requestedWindow ?? _loadedWindow;
    _loadedWindow = null;
    if (area == null) {
      await load();
      return;
    }
    await _fetch(area);
  }

  void cancelMovement() {
    if (_token == null || _token!.isCancelled) return;
    _generation++;
    _token?.cancel();
    _token = null;
    _requestedWindow = null;
    final current = state.valueOrNull;
    if (current != null)
      state = AsyncData(
        MapScreenData(
          location: current.location,
          nearby: current.nearby,
          totalMapped: _totalMapped,
          limited: current.limited,
        ),
      );
  }

  Future<void> viewport(
    double lat,
    double lng,
    double extent, {
    double? south,
    double? west,
    double? north,
    double? east,
    double zoom = 14,
    List<String> fuelIds = const [],
    bool hideUnavailable = false,
    bool evOnly = false,
  }) async {
    final current = state.valueOrNull;
    if (current == null || _locating) return;
    final latSpan = math.max(extent, 100) / 110000;
    final lonSpan = latSpan / math.max(.01, math.cos(lat * math.pi / 180));
    final sorted = [...fuelIds]..sort();
    final view = _MapWindow(
      south ?? lat - latSpan,
      west ?? lng - lonSpan,
      north ?? lat + latSpan,
      east ?? lng + lonSpan,
      zoom,
      sorted,
      hideUnavailable,
      evOnly,
    );
    if (!current.nearby.cached && (_loadedWindow?.contains(view) ?? false))
      return;
    if (_token != null && (_requestedWindow?.contains(view) ?? false)) return;
    final dy = (view.north - view.south) * .15,
        dx = (view.east - view.west) * .15;
    await _fetch(
      _MapWindow(
        (view.south - dy).clamp(-85, 85).toDouble(),
        (view.west - dx).clamp(-180, 180).toDouble(),
        (view.north + dy).clamp(-85, 85).toDouble(),
        (view.east + dx).clamp(-180, 180).toDouble(),
        zoom,
        sorted,
        hideUnavailable,
        evOnly,
      ),
    );
  }

  Future<void> _fetch(_MapWindow area) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final generation = ++_generation;
    _token?.cancel();
    final token = _token = CancelToken();
    _requestedWindow = area;
    state = AsyncData(
      MapScreenData(
        location: current.location,
        nearby: current.nearby,
        totalMapped: _totalMapped,
        updating: true,
        limited: current.limited,
      ),
    );
    try {
      final result = await _stations.mapViewport(
        south: area.south,
        west: area.west,
        north: area.north,
        east: area.east,
        zoom: area.zoom,
        fuelIds: area.fuels,
        hideUnavailable: area.hide,
        evOnly: area.evOnly,
        token: token,
      );
      if (mounted && generation == _generation) {
        _token = null;
        _loadedWindow = area;
        _totalMapped = result.coverageTotal ?? _totalMapped;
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
            totalMapped: _totalMapped,
          ),
        );
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        _token = null;
        // A failed request never replaces good pins with a smaller disk-cache
        // subset, and the failed window is never marked as successfully loaded.
        state = AsyncData(
          MapScreenData(
            location: current.location,
            nearby: current.nearby,
            totalMapped: _totalMapped,
            updateFailed: true,
            limited: current.limited,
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
    _loadedWindow = null;
    _requestedWindow = null;
    _locating = true;
    final generation = ++_generation;
    final previous = state.valueOrNull;
    state =
        previous == null
            ? const AsyncLoading()
            : AsyncData(
              MapScreenData(
                location: previous.location,
                nearby: previous.nearby,
                totalMapped: _totalMapped,
                updating: true,
              ),
            );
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
        totalMapped: _totalMapped,
      );
    });
    if (mounted && generation == _generation) {
      _locating = false;
      state =
          result.hasError && previous != null
              ? AsyncData(
                MapScreenData(
                  location: previous.location,
                  nearby: previous.nearby,
                  totalMapped: _totalMapped,
                  updateFailed: true,
                ),
              )
              : result;
    }
  }
}
