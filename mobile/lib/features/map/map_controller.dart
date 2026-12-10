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
final stationRepositoryProvider = Provider<StationRepository>(
  (ref) => StationRepository(ref.watch(apiClientProvider)),
);
final locationServiceProvider = Provider<LocationService>(
  (ref) => LocationService(),
);

class MapScreenData {
  const MapScreenData({required this.location, required this.nearby});

  final Position location;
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
    final previous = state.valueOrNull;
    final source =
        discovery ??
        previous?.nearby ??
        const NearbyStations(radiusMeters: 5000, stations: []);
    final location =
        previous?.location ??
        Position(
          longitude: fix?.longitude ?? station.longitude,
          latitude: fix?.latitude ?? station.latitude,
          timestamp: fix?.timestamp ?? DateTime.now(),
          accuracy: fix?.accuracyMeters ?? 0,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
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

  Future<void> load() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final reading = await _locationService.getCurrentLocation();
      final location = Position(
        longitude: reading.longitude,
        latitude: reading.latitude,
        timestamp: reading.timestamp,
        accuracy: reading.accuracyMeters,
        altitude: reading.altitude ?? 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );
      final nearby = await _stations.getNearby(
        latitude: reading.latitude,
        longitude: reading.longitude,
      );
      return MapScreenData(location: location, nearby: nearby);
    });
  }
}
