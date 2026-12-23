import 'package:octane/features/stations/discovery_tools.dart';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/discovery_filters.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_contribution.dart';
import 'package:octane/features/stations/station_repository.dart';

final discoveryCatalogProvider = FutureProvider<FuelCatalog>(
  (ref) => ref.watch(stationRepositoryProvider).getFuelCatalog(),
);

// Event counter avoids creating a discovery controller for contribution-only use.
final discoveryRevisionProvider = StateProvider<int>((ref) => 0);
final selectedMapStationProvider = StateProvider<FuelStation?>((ref) => null);

final nearbyControllerProvider =
    StateNotifierProvider<NearbyController, NearbyState>((ref) {
      final controller = NearbyController(
        ref.watch(locationServiceProvider),
        ref.watch(stationRepositoryProvider),
        initialFuels: ref.watch(initialFuelsProvider),
        initialPolicy: ref.read(discoveryCatalogProvider.future),
      );
      ref.listen(discoveryRevisionProvider, (_, __) {
        if (controller.hasOrigin) controller.refreshAfterContribution();
      });
      ref.listen(discoveryCatalogProvider, (_, next) {
        final catalog = next.valueOrNull;
        if (catalog != null) controller.applyRadiusPolicy(catalog);
      });
      void adopt(MapScreenData? map) {
        final fix = map?.location.fix;
        if (fix != null && fix.accuracyMeters > 0) controller.location = fix;
      }

      adopt(ref.read(mapControllerProvider).valueOrNull);
      ref.listen(mapControllerProvider, (_, next) {
        if (controller.location == null) adopt(next.valueOrNull);
      });
      return controller;
    });

class NearbyState {
  const NearbyState({
    this.filters = const DiscoveryFilters(),
    this.result,
    this.loading = false,
    this.error,
    this.hasLocation = false,
    this.placeLabel,
  });
  final DiscoveryFilters filters;
  final NearbyStations? result;
  final bool loading, hasLocation;
  final String? placeLabel;
  final Object? error;
}

class NearbyController extends StateNotifier<NearbyState> {
  NearbyController(
    this._location,
    this._repository, {
    List<String> initialFuels = const [],
    Future<FuelCatalog>? initialPolicy,
  }) : _initialPolicy = initialPolicy?.then<FuelCatalog?>(
         (value) => value,
         onError: (Object _, StackTrace __) => null,
       ),
       super(NearbyState(filters: DiscoveryFilters(fuelIds: initialFuels)));
  final LocationService _location;
  final StationRepository _repository;
  final Future<FuelCatalog?>? _initialPolicy;
  bool _policyApplied = false;
  double? _defaultRadiusMeters;
  GpsReading? location;
  MapAnchor? _place;
  String? _placeName;
  bool get hasOrigin => _place != null || location != null;

  Future<void> searchAround(double latitude, double longitude, String name) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < 15.6 ||
        latitude > 22.1 ||
        longitude < 72.6 ||
        longitude > 80.95) {
      throw ArgumentError('Choose a place in Maharashtra coverage');
    }
    _debounce?.cancel();
    _debounce = null;
    _place = MapAnchor(latitude, longitude);
    _placeName = name;
    state = NearbyState(
      filters: DiscoveryFilters(radiusMeters: _defaultRadiusMeters ?? 5000),
      hasLocation: true,
      placeLabel: name,
    );
    return _load();
  }

  Timer? _debounce;
  int _generation = 0;
  Future<void>? _inFlight;

  void setQuery(String query) {
    _debounce?.cancel();
    _generation++;
    state = NearbyState(
      filters: state.filters.copyWith(query: query),
      result: state.result,
      loading: true,
      hasLocation: _place != null || location != null,
      placeLabel: _placeName,
    );
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _debounce = null;
      _load();
    });
  }

  Future<void> setFilters(DiscoveryFilters filters) {
    _debounce?.cancel();
    _debounce = null;
    state = NearbyState(
      filters: filters,
      result: state.result,
      hasLocation: _place != null || location != null,
      placeLabel: _placeName,
    );
    return _load();
  }

  Future<void> clear() => setFilters(
    DiscoveryFilters(
      radiusMeters:
          _defaultRadiusMeters ?? state.result?.defaultRadiusMeters ?? 5000,
    ),
  );

  void applyRadiusPolicy(FuelCatalog catalog) {
    _defaultRadiusMeters = catalog.defaultRadiusMeters;
    final radius = state.filters.radiusMeters;
    if (radius > catalog.maxRadiusMeters ||
        (state.result == null &&
            radius == 5000 &&
            radius != catalog.defaultRadiusMeters)) {
      setFilters(
        state.filters.copyWith(radiusMeters: catalog.defaultRadiusMeters),
      );
    }
  }

  Future<void> refresh({bool recenter = false}) {
    if (_inFlight != null) return _inFlight!;
    _debounce?.cancel();
    _debounce = null;
    return _load(recenter: recenter);
  }

  Future<void> refreshAfterContribution() async {
    while (_inFlight != null) {
      await _inFlight;
      if (!mounted) return;
    }
    if (mounted) await refresh();
  }

  Future<void> _load({bool recenter = false}) {
    final generation = ++_generation;
    final filters = state.filters;
    state = NearbyState(
      filters: filters,
      result: state.result,
      loading: true,
      hasLocation: _place != null || location != null,
      placeLabel: _placeName,
    );
    final task = _fetch(generation, filters, recenter);
    _inFlight = task;
    task.whenComplete(() {
      if (identical(_inFlight, task)) _inFlight = null;
    });
    return task;
  }

  Future<void> _fetch(
    int generation,
    DiscoveryFilters filters,
    bool recenter,
  ) async {
    try {
      if (!_policyApplied && _initialPolicy != null) {
        final catalog = await _initialPolicy;
        if (!mounted || generation != _generation) return;
        _policyApplied = true;
        _defaultRadiusMeters = catalog?.defaultRadiusMeters;
        if (catalog != null && filters.radiusMeters == 5000) {
          filters = filters.copyWith(radiusMeters: catalog.defaultRadiusMeters);
        }
      }
      // Search/filter/refresh reuse the browsing fix. Only explicit recenter asks GPS again.
      MapAnchor anchor;
      if (!recenter && _place != null) {
        anchor = _place!;
      } else {
        final fix =
            !recenter && location != null
                ? location!
                : await _location.getCurrentLocation();
        anchor = MapAnchor(fix.latitude, fix.longitude, fix);
        if (!mounted || generation != _generation) return;
        location = fix;
        if (recenter) {
          _place = null;
          _placeName = null;
        }
      }
      if (!mounted || generation != _generation) return;
      state = NearbyState(
        filters: filters,
        result: state.result,
        loading: true,
        hasLocation: true,
        placeLabel: _placeName,
      );
      final result = await _repository.discover(
        latitude: anchor.latitude,
        longitude: anchor.longitude,
        filters: filters,
      );
      if (!mounted || generation != _generation) return;
      state = NearbyState(
        filters: filters,
        result: result,
        hasLocation: true,
        placeLabel: _placeName,
      );
    } catch (error) {
      if (!mounted || generation != _generation) return;
      state = NearbyState(
        filters: filters,
        result: state.result,
        error: error,
        hasLocation: _place != null || location != null,
        placeLabel: _placeName,
      );
    }
  }

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    super.dispose();
  }
}

String discoveryError(Object error) {
  final message = error.toString();
  if (message.contains('permanently denied')) {
    return 'Location access is permanently denied. Enable it in app settings, then retry location.';
  }
  if (message.contains('permissions are denied')) {
    return 'Location permission was denied. Retry location when you are ready.';
  }
  if (message.contains('disabled on device')) {
    return 'Location services are disabled. Turn on device location, then retry location.';
  }
  if (error is TimeoutException || message.contains('Timeout')) {
    return 'GPS timed out. Move to an open area and retry location.';
  }
  if (error is DioException) {
    if (error.response?.statusCode == 422) {
      return 'The search settings are no longer supported. Clear filters and retry.';
    }
    if ((error.response?.statusCode ?? 0) >= 500) {
      return 'The station service is unavailable. Please retry.';
    }
    if (error.response != null) {
      return 'The station request failed. Please retry.';
    }
    return 'Could not connect. Check your network and that the local backend is running, then retry.';
  }
  return 'Could not load nearby stations. Check your connection and retry.';
}
