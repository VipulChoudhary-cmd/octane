import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/directions_screen.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/discovery_tools.dart';
import 'package:octane/features/stations/station.dart';
import 'helpers/auth_fakes.dart';

const station = FuelStation(
  id: 'station-a',
  name: 'Directions test station',
  brand: 'Test',
  latitude: 19.035,
  longitude: 73.029,
  distanceMeters: 0,
  verificationStatus: 'COMMUNITY_ADDED',
  fuels: [],
);

Map<String, dynamic> routeJson() => {
  'station_id': station.id,
  'distance_m': 2400,
  'duration_s': 360,
  'coordinates': [
    [73.001, 19.025],
    [73.01, 19.03],
    [73.029, 19.035],
  ],
  'origin': {'latitude': 19.025, 'longitude': 73.001},
  'destination': {'latitude': station.latitude, 'longitude': station.longitude},
};

GpsReading fix({DateTime? time, double accuracy = 5}) => GpsReading(
  latitude: 19.025,
  longitude: 73.001,
  accuracyMeters: accuracy,
  timestamp: time ?? DateTime.now(),
);

class _Location extends LocationService {
  Object? error;
  Future<GpsReading>? pending;
  GpsReading? reading;
  int calls = 0;
  @override
  Future<GpsReading> getCurrentLocation({Duration? timeLimit}) async {
    calls++;
    if (error != null) throw error!;
    return pending ?? reading ?? fix();
  }
}

class _Repository extends DirectionsRepository {
  _Repository() : super(ApiClient());
  Object? error;
  Future<DrivingRoute>? pending;
  int calls = 0;
  CancelToken? token;
  @override
  Future<DrivingRoute> fetch(
    String id,
    GpsReading gps,
    CancelToken cancel,
  ) async {
    calls++;
    token = cancel;
    if (error != null) throw error!;
    return pending ?? DrivingRoute.fromJson(routeJson());
  }
}

Future<void> mount(
  WidgetTester tester,
  Widget child,
  _Repository repo,
  _Location location,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        directionsRepositoryProvider.overrideWithValue(repo),
        locationServiceProvider.overrideWithValue(location),
        authControllerProvider.overrideWith((ref) => FakeAuthController()),
        directionsMapBuilderProvider.overrideWithValue(
          (route) =>
              const ColoredBox(key: Key('route-map'), color: Colors.blue),
        ),
      ],
      child: MaterialApp(home: child),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test(
    'route parsing preserves GeoJSON longitude/latitude order and formats estimates',
    () {
      final route = DrivingRoute.fromJson(routeJson());
      expect(route.points.first.latitude, 19.025);
      expect(route.points.first.longitude, 73.001);
      expect(routeDistance(2400), '2.4 km');
      expect(routeDistance(900), '900 m');
      expect(routeDuration(360), '6 min');
      expect(routeDuration(30), 'Under 1 min');
      expect(routeDuration(3661), '1 h 2 min');
      expect(
        () => DrivingRoute.fromJson({...routeJson(), 'coordinates': []}),
        throwsFormatException,
      );
      expect(
        () => DrivingRoute.fromJson({...routeJson(), 'distance_m': -1}),
        throwsFormatException,
      );
      expect(
        () => DrivingRoute.fromJson({
          ...routeJson(),
          'coordinates': [
            [200, 10],
            [73, 19],
          ],
        }),
        throwsFormatException,
      );
    },
  );

  test('origin is sent only in a POST body with no automatic retry', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid/api/v1/'));
    final calls = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          calls.add(request);
          handler.resolve(
            Response(
              requestOptions: request,
              data: routeJson(),
              statusCode: 200,
            ),
          );
        },
      ),
    );
    final repo = DirectionsRepository(ApiClient(customDio: dio));
    await repo.fetch(station.id, fix(), CancelToken());
    expect(calls.single.method, 'POST');
    expect(calls.single.uri.path, '/api/v1/stations/station-a/directions');
    expect(calls.single.queryParameters, isEmpty);
    expect(calls.single.data, {'latitude': 19.025, 'longitude': 73.001});
    expect(calls.single.headers.containsKey('Authorization'), isFalse);
  });

  test(
    'permission failures and stale locations never request a route',
    () async {
      for (final location in [
        _Location()..error = Exception('denied'),
        _Location()
          ..reading = fix(
            time: DateTime.now().subtract(const Duration(minutes: 2)),
          ),
        _Location()..reading = fix(accuracy: 5000),
      ]) {
        final repo = _Repository();
        final controller = DirectionsController(station.id, repo, location);
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.locationError, isTrue);
        expect(controller.state.route, isNull);
        expect(repo.calls, 0);
        controller.dispose();
      }
    },
  );

  test(
    'duplicate loads coalesce and disposing during GPS acquisition discards the result',
    () async {
      final pending = Completer<GpsReading>();
      final location = _Location()..pending = pending.future;
      final repo = _Repository();
      final controller = DirectionsController(station.id, repo, location);
      await controller.refresh();
      expect(location.calls, 1);
      controller.dispose();
      pending.complete(fix());
      await Future<void>.delayed(Duration.zero);
      expect(repo.calls, 0);
    },
  );

  test(
    'previous route survives a failed refresh and provider backoff is respected',
    () async {
      final repo = _Repository();
      final controller = DirectionsController(station.id, repo, _Location());
      await Future<void>.delayed(Duration.zero);
      final previous = controller.state.route;
      expect(previous, isNotNull);
      repo.error = DioException(
        requestOptions: RequestOptions(),
        response: Response(
          requestOptions: RequestOptions(),
          statusCode: 503,
          headers: Headers.fromMap({
            'retry-after': ['60'],
          }),
          data: {'detail': 'Routing busy'},
        ),
      );
      await controller.refresh();
      expect(controller.state.route, same(previous));
      expect(controller.state.waiting, isTrue);
      await controller.refresh();
      expect(repo.calls, 2);
      controller.dispose();
    },
  );

  test('disposing cancels the HTTP request and ignores a late route', () async {
    final pending = Completer<DrivingRoute>();
    final repo = _Repository()..pending = pending.future;
    final controller = DirectionsController(station.id, repo, _Location());
    await Future<void>.delayed(Duration.zero);
    controller.dispose();
    expect(repo.token!.isCancelled, isTrue);
    pending.complete(DrivingRoute.fromJson(routeJson()));
    await Future<void>.delayed(Duration.zero);
  });

  testWidgets(
    'Get directions opens an internal screen with map, road distance and time',
    (tester) async {
      final repo = _Repository();
      await mount(
        tester,
        const Scaffold(body: StationActions(station)),
        repo,
        _Location(),
      );
      await tester.tap(find.text('Get directions'));
      await tester.pumpAndSettle();
      expect(find.byType(DirectionsScreen), findsOneWidget);
      expect(find.byKey(const Key('route-map')), findsOneWidget);
      expect(find.text('2.4 km'), findsOneWidget);
      expect(find.text('6 min'), findsOneWidget);
      expect(find.textContaining('without live traffic'), findsOneWidget);
      expect(repo.calls, 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Get directions'), findsOneWidget);
    },
  );

  testWidgets('location error explains permission access and retry recovers', (
    tester,
  ) async {
    final location = _Location()..error = Exception('denied');
    final repo = _Repository();
    await mount(
      tester,
      const DirectionsScreen(station: station),
      repo,
      location,
    );
    expect(find.text('Location permissions'), findsOneWidget);
    expect(repo.calls, 0);
    location.error = null;
    await tester.tap(find.text('Retry directions'));
    await tester.pumpAndSettle();
    expect(find.text('Road distance'), findsOneWidget);
    expect(repo.calls, 1);
  });

  testWidgets(
    'route summary scrolls at 320 px with double text size without refetching',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repository();
      await mount(
        tester,
        const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: DirectionsScreen(station: station),
        ),
        repo,
        _Location(),
      );
      await tester.scrollUntilVisible(find.text('Estimated time'), 200);
      expect(find.text('6 min'), findsOneWidget);
      expect(repo.calls, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
