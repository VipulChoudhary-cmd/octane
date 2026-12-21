import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/map/map_controller.dart';

class DrivingRoute {
  DrivingRoute.fromJson(Map<String, dynamic> json)
    : stationId = json['station_id'] as String,
      distanceMeters = _number(json['distance_m'], 3000000),
      durationSeconds = _number(json['duration_s'], 172800),
      points = _geometry(json['coordinates']),
      origin = _point(json['origin']),
      destination = _point(json['destination']);
  final String stationId;
  final double distanceMeters, durationSeconds;
  final List<LatLng> points;
  final LatLng origin, destination;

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
  Future<DrivingRoute> fetch(
    String stationId,
    GpsReading gps,
    CancelToken cancel,
  ) async {
    final response = await client.dio.post<Map<String, dynamic>>(
      'stations/${Uri.encodeComponent(stationId)}/directions',
      data: {'latitude': gps.latitude, 'longitude': gps.longitude},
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
