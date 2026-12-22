import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/directions/trip_station.dart';

class DrivingRoute {
  DrivingRoute.fromJson(Map<String, dynamic> json)
    : stationId = json['station_id'] as String,
      routeStations = RouteStationSnapshot.parse(
        json['route_stations'],
        json['station_id'] as String,
      ),
      distanceMeters = _number(json['distance_m'], 3000000),
      durationSeconds = _number(json['duration_s'], 172800),
      points = _geometry(json['coordinates']),
      origin = _point(json['origin']),
      destination = _point(json['destination']) {
    final raw = json['steps'];
    if (raw == null) {
      steps = const [];
      return;
    }
    if (raw is! List || raw.length > 2000) {
      throw const FormatException('Invalid steps');
    }
    steps = List.unmodifiable(
      raw.map((dynamic item) => NavigationStep.fromJson(item, points.length)),
    );
    if (steps.isNotEmpty &&
        (steps.length < 2 ||
            steps.first.type != 'depart' ||
            steps.last.type != 'arrive' ||
            steps.first.pointIndex != 0 ||
            steps.last.pointIndex != points.length - 1)) {
      throw const FormatException('Incomplete navigation steps');
    }
    for (var i = 1; i < steps.length; i++) {
      if (steps[i].pointIndex < steps[i - 1].pointIndex) {
        throw const FormatException('Unordered navigation steps');
      }
    }
  }
  final String stationId;
  final RouteStationSnapshot routeStations;
  final double distanceMeters, durationSeconds;
  final List<LatLng> points;
  final LatLng origin, destination;
  late final List<NavigationStep> steps;

  static double _number(Object? value, double maximum) {
    if (value is! num || !value.isFinite || value < 0 || value > maximum) {
      throw const FormatException('Invalid route measurement');
    }
    return value.toDouble();
  }

  static LatLng _point(dynamic json) {
    if (json is! Map || json['latitude'] is! num || json['longitude'] is! num) {
      throw const FormatException('Invalid route point');
    }
    final lat = (json['latitude'] as num).toDouble();
    final lon = (json['longitude'] as num).toDouble();
    if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
      throw const FormatException('Invalid route point');
    }
    return LatLng(lat, lon);
  }

  static List<LatLng> _geometry(dynamic value) {
    if (value is! List || value.length < 2 || value.length > 20000) {
      throw const FormatException('Invalid route geometry');
    }
    return List.unmodifiable(
      value.map((dynamic pair) {
        if (pair is! List || pair.length != 2) {
          throw const FormatException('Invalid route point');
        }
        return _point({'latitude': pair[1], 'longitude': pair[0]});
      }),
    );
  }
}

class NavigationStep {
  NavigationStep.fromJson(dynamic json, int pointCount) {
    if (json is! Map ||
        json['instruction'] is! String ||
        (json['instruction'] as String).isEmpty ||
        (json['instruction'] as String).length > 320 ||
        json['maneuver_type'] is! String ||
        json['modifier'] is! String ||
        json['point_index'] is! int ||
        json['point_index'] < 0 ||
        json['point_index'] >= pointCount) {
      throw const FormatException('Invalid navigation step');
    }
    instruction = json['instruction'] as String;
    type = json['maneuver_type'] as String;
    modifier = json['modifier'] as String;
    pointIndex = json['point_index'] as int;
    distanceMeters = DrivingRoute._number(json['distance_m'], 3000000);
    durationSeconds = DrivingRoute._number(json['duration_s'], 172800);
  }
  late final String instruction, type, modifier;
  late final int pointIndex;
  late final double distanceMeters, durationSeconds;
}

String routeDistance(double meters) =>
    meters < 1000
        ? '${meters.round()} m'
        : '${(meters / 1000).toStringAsFixed(1)} km';
String routeDuration(double seconds) {
  if (seconds < 60) return 'Under 1 min';
  final minutes = (seconds / 60).ceil();
  if (minutes < 60) return '$minutes min';
  final rest = minutes % 60;
  return '${minutes ~/ 60} h${rest == 0 ? '' : ' $rest min'}';
}

class DirectionsRepository {
  DirectionsRepository(this.client);
  final ApiClient client;
  final Map<String, LatLng> _tripTargets = {};
  void registerTrip(String id, LatLng destination) =>
      _tripTargets[id] = destination;
  void unregisterTrip(String id) => _tripTargets.remove(id);
  Future<DrivingRoute> fetch(
    String stationId,
    GpsReading gps,
    CancelToken cancel,
  ) async {
    final target = _tripTargets[stationId];
    final origin = {'latitude': gps.latitude, 'longitude': gps.longitude};
    final response = await client.dio.post<Map<String, dynamic>>(
      target == null
          ? 'stations/${Uri.encodeComponent(stationId)}/directions'
          : 'directions/trip',
      data:
          target == null
              ? origin
              : {
                'trip_id': stationId,
                'origin': origin,
                'destination': {
                  'latitude': target.latitude,
                  'longitude': target.longitude,
                },
              },
      cancelToken: cancel,
      options: Options(headers: {'Cache-Control': 'no-store'}),
    );
    final route = DrivingRoute.fromJson(response.data!);
    if (route.stationId != stationId) {
      throw const FormatException('Wrong route destination');
    }
    return route;
  }
}

final directionsRepositoryProvider = Provider<DirectionsRepository>(
  (ref) => DirectionsRepository(ref.watch(apiClientProvider)),
);

class DirectionsState {
  const DirectionsState({
    this.route,
    this.busy = false,
    this.findingLocation = false,
    this.error,
    this.locationError = false,
    this.waiting = false,
  });
  final DrivingRoute? route;
  final bool busy, findingLocation, locationError, waiting;
  final String? error;
}

final directionsProvider = StateNotifierProvider.autoDispose
    .family<DirectionsController, DirectionsState, String>(
      (ref, stationId) => DirectionsController(
        stationId,
        ref.watch(directionsRepositoryProvider),
        ref.watch(locationServiceProvider),
      ),
    );

class DirectionsController extends StateNotifier<DirectionsState> {
  DirectionsController(this.stationId, this.repository, this.location)
    : super(const DirectionsState()) {
    unawaited(refresh());
  }
  final String stationId;
  final DirectionsRepository repository;
  final LocationService location;
  bool _disposed = false;
  CancelToken? _cancel;
  Timer? _wait;

  Future<void> refresh() async {
    if (_disposed || state.busy || state.waiting) return;
    final previous = state.route;
    final cancel = CancelToken();
    _cancel = cancel;
    state = DirectionsState(route: previous, busy: true, findingLocation: true);
    GpsReading gps;
    try {
      gps = await location.getCurrentLocation(
        timeLimit: const Duration(seconds: 20),
      );
      if (!gps.latitude.isFinite ||
          !gps.longitude.isFinite ||
          gps.latitude.abs() > 90 ||
          gps.longitude.abs() > 180 ||
          !gps.accuracyMeters.isFinite ||
          gps.accuracyMeters <= 0 ||
          gps.accuracyMeters > 1000 ||
          DateTime.now().difference(gps.timestamp).abs() >
              const Duration(seconds: 30)) {
        throw const FormatException('Fresh, precise location required');
      }
    } catch (_) {
      if (!_disposed) {
        state = DirectionsState(
          route: previous,
          locationError: true,
          error:
              'Turn on location services and allow precise location access, then retry.',
        );
      }
      return;
    }
    if (_disposed) return;
    state = DirectionsState(route: previous, busy: true);
    try {
      final route = await repository.fetch(stationId, gps, cancel);
      if (!_disposed) state = DirectionsState(route: route);
    } catch (error) {
      if (_disposed || cancel.isCancelled) return;
      String message =
          'Directions could not be loaded. Check your connection and retry.';
      int wait = 0;
      bool removed = false;
      if (error is DioException) {
        final data = error.response?.data;
        if (data is Map &&
            data['detail'] is String &&
            (data['detail'] as String).length <= 240) {
          message = data['detail'] as String;
        }
        removed = error.response?.statusCode == 404;
        if (error.response?.statusCode == 429 ||
            error.response?.statusCode == 503) {
          wait =
              int.tryParse(
                error.response?.headers.value('retry-after') ?? '',
              ) ??
              0;
          wait = wait.clamp(0, 86400).toInt();
        }
      }
      state = DirectionsState(
        route: removed ? null : previous,
        error: message,
        waiting: wait > 0,
      );
      if (wait > 0) {
        _wait = Timer(Duration(seconds: wait), () {
          if (!_disposed) {
            state = DirectionsState(route: state.route, error: state.error);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel?.cancel();
    _wait?.cancel();
    super.dispose();
  }
}
