import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/directions_screen.dart';
import 'package:octane/features/directions/navigation_controller.dart';
import 'package:octane/features/directions/navigation_progress.dart';
import 'package:octane/features/directions/navigation_voice.dart';
import 'package:octane/features/map/map_controller.dart';
import 'directions_test.dart' show station;

Map<String, dynamic> navigationJson({GpsReading? origin}) => {
  'station_id': station.id,
  'distance_m': 321,
  'duration_s': 40,
  'origin': {
    'latitude': origin?.latitude ?? 19.0,
    'longitude': origin?.longitude ?? 73.0,
  },
  'destination': {'latitude': 19.001, 'longitude': 73.002},
  'coordinates': [
    [origin?.longitude ?? 73.0, origin?.latitude ?? 19.0],
    [73.001, 19.0],
    [73.001, 19.001],
    [73.002, 19.001],
  ],
  'steps': [
    {
      'instruction': 'Follow the highlighted route',
      'maneuver_type': 'depart',
      'modifier': '',
      'point_index': 0,
      'distance_m': 105,
      'duration_s': 10,
    },
    {
      'instruction': 'Turn left onto Test Road',
      'maneuver_type': 'turn',
      'modifier': 'left',
      'point_index': 1,
      'distance_m': 111,
      'duration_s': 20,
    },
    {
      'instruction': 'Turn right onto Station Road',
      'maneuver_type': 'turn',
      'modifier': 'right',
      'point_index': 2,
      'distance_m': 105,
      'duration_s': 10,
    },
    {
      'instruction': 'Route complete. Check the station entrance',
      'maneuver_type': 'arrive',
      'modifier': '',
      'point_index': 3,
      'distance_m': 0,
      'duration_s': 0,
    },
  ],
};

class TestVoice extends NavigationVoice {
  final spoken = <String>[];
  final awake = <bool>[];
  int stops = 0, shutdowns = 0;
  bool available = true;
  @override
  Future<bool> initialize() async => available;
  @override
  Future<bool> speak(String text) async {
    spoken.add(text);
    return available;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> shutdown() async {
    shutdowns++;
  }

  @override
  Future<void> keepAwake(bool enabled) async {
    awake.add(enabled);
  }
}

class TestLocation extends LocationService {
  TestLocation(this.clock);
  final DateTime Function() clock;
  final stream = StreamController<GpsReading>.broadcast(sync: true);
  int requests = 0;
  double accuracy = 5;
  @override
  Future<GpsReading> getCurrentLocation({Duration? timeLimit}) async {
    requests++;
    return GpsReading(
      latitude: 19,
      longitude: 73,
      accuracyMeters: accuracy,
      timestamp: clock(),
    );
  }

  @override
  Stream<GpsReading> watchNavigation() => stream.stream;
}

class TestRepository extends DirectionsRepository {
  TestRepository() : super(ApiClient());
  int calls = 0;
  Object? error;
  Future<DrivingRoute>? pending;
  CancelToken? cancel;
  @override
  Future<DrivingRoute> fetch(
    String id,
    GpsReading gps,
    CancelToken token,
  ) async {
    calls++;
    cancel = token;
    if (error != null) throw error!;
    return pending ?? DrivingRoute.fromJson(navigationJson(origin: gps));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime clock;
  late TestVoice voice;
  late TestLocation location;
  late TestRepository repository;
  late NavigationController navigation;
  void sample(int second, double lat, double lon, {double accuracy = 5}) {
    clock = DateTime(2026, 12, 21, 15).add(Duration(seconds: second));
    location.stream.add(
      GpsReading(
        latitude: lat,
        longitude: lon,
        accuracyMeters: accuracy,
        timestamp: clock,
      ),
    );
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() {
    clock = DateTime(2026, 12, 21, 15);
    voice = TestVoice();
    location = TestLocation(() => clock);
    repository = TestRepository();
    navigation = NavigationController(
      station.id,
      repository,
      location,
      voice,
      now: () => clock,
    );
  });
  tearDown(() async {
    navigation.dispose();
    await location.stream.close();
  });

  test(
    'step validation rejects missing arrival, invalid indices and ordering',
    () {
      for (final invalid in ['arrival', 'index', 'order']) {
        final json = navigationJson();
        final steps = json['steps'] as List;
        if (invalid == 'arrival') steps.removeLast();
        if (invalid == 'index') steps[1]['point_index'] = 40000;
        if (invalid == 'order') steps[1]['point_index'] = 3;
        expect(() => DrivingRoute.fromJson(json), throwsFormatException);
      }
    },
  );

  test(
    'projection and remaining estimates follow the road, with bounded forward jumps',
    () {
      final progress = NavigationProgress(
        DrivingRoute.fromJson(navigationJson()),
      );
      final projection = progress.project(const LatLng(19, 73.0005), 0, 120);
      expect(projection.distance, lessThan(1));
      expect(projection.along, closeTo(52.5, 2));
      expect(progress.remainingMeters(projection.along), closeTo(268, 3));
      expect(progress.remainingSeconds(projection.along), closeTo(35, 1));
      expect(progress.nextStep(projection.along), 1);
      final far = progress.project(const LatLng(19.001, 73.002), 0, 60);
      expect(far.along, lessThanOrEqualTo(60));
      expect(far.distance, greaterThan(100));
    },
  );

  test(
    'precise GPS, voice deduplication, mute, repeat and remaining progress',
    () async {
      await navigation.start();
      expect(navigation.state.running, isTrue);
      expect(location.stream.hasListener, isTrue);
      expect(voice.spoken.single, contains('Turn left'));
      sample(2, 19, 73.00005);
      await settle();
      expect(voice.spoken.length, 1);
      sample(4, 19, 73.0008);
      await settle();
      expect(navigation.state.remainingMeters, lessThan(250));
      expect(navigation.state.turnMeters, lessThan(35));
      expect(voice.spoken.last, 'Turn left onto Test Road');
      final count = voice.spoken.length;
      navigation.toggleMute();
      sample(6, 19.0002, 73.001);
      await settle();
      expect(voice.spoken.length, count);
      navigation.toggleMute();
      navigation.repeatInstruction();
      await settle();
      expect(voice.spoken.length, count + 2);
      expect(repository.calls, 1); // Progress causes no server requests.
    },
  );

  test(
    'bad accuracy, stale fixes and GPS jumps suppress guidance and rerouting',
    () async {
      await navigation.start();
      sample(5, 19.002, 73, accuracy: 500);
      await settle();
      expect(navigation.state.guidanceHeld, isTrue);
      sample(6, 20, 74);
      await settle();
      expect(navigation.state.message, contains('jumped'));
      clock = clock.add(const Duration(minutes: 1));
      location.stream.add(
        GpsReading(
          latitude: 19,
          longitude: 73,
          accuracyMeters: 5,
          timestamp: clock.subtract(const Duration(minutes: 2)),
        ),
      );
      await settle();
      expect(repository.calls, 1);
      expect(voice.stops, greaterThan(0));
    },
  );

  test('isolated off-route fix recovers without any reroute request', () async {
    await navigation.start();
    sample(35, 19, 72.999);
    await settle();
    expect(navigation.state.guidanceHeld, isTrue);
    sample(40, 19, 73.0001);
    await settle();
    expect(navigation.state.guidanceHeld, isFalse);
    expect(repository.calls, 1);
  });

  test(
    'sustained accurate departure triggers exactly one automatic reroute',
    () async {
      await navigation.start();
      sample(35, 19, 72.999);
      sample(39, 19, 72.999);
      sample(43, 19, 72.999);
      await settle();
      expect(repository.calls, 2);
      expect(navigation.state.running, isTrue);
      expect(navigation.state.guidanceHeld, isFalse);
      sample(45, 19, 72.999);
      await settle();
      expect(repository.calls, 2);
    },
  );

  test(
    'failed reroute preserves old route and respects provider backoff',
    () async {
      await navigation.start();
      final old = navigation.state.route;
      repository.error = DioException(
        requestOptions: RequestOptions(),
        response: Response(
          requestOptions: RequestOptions(),
          statusCode: 503,
          headers: Headers.fromMap({
            'retry-after': ['120'],
          }),
          data: {'detail': 'Routing busy'},
        ),
      );
      sample(35, 19, 72.999);
      sample(39, 19, 72.999);
      sample(43, 19, 72.999);
      await settle();
      expect(repository.calls, 2);
      expect(navigation.state.route, same(old));
      expect(navigation.state.guidanceHeld, isTrue);
      sample(80, 19, 72.999);
      sample(100, 19, 72.999);
      await settle();
      expect(repository.calls, 2);
      repository.error = null;
      sample(164, 19, 72.999);
      await settle();
      expect(repository.calls, 3);
      expect(navigation.state.guidanceHeld, isFalse);
    },
  );

  test(
    'pause cancels a reroute, ignores late response and requires explicit fresh resume',
    () async {
      await navigation.start();
      final old = navigation.state.route;
      final pending = Completer<DrivingRoute>();
      repository.pending = pending.future;
      sample(35, 19, 72.999);
      sample(39, 19, 72.999);
      sample(43, 19, 72.999);
      navigation.pause();
      expect(repository.cancel!.isCancelled, isTrue);
      expect(location.stream.hasListener, isFalse);
      pending.complete(DrivingRoute.fromJson(navigationJson()));
      await settle();
      expect(navigation.state.phase, NavigationPhase.paused);
      expect(navigation.state.route, same(old));
      repository.pending = null;
      await navigation.start();
      expect(navigation.state.running, isTrue);
      expect(location.requests, 2);
    },
  );

  test(
    'arrival requires two fixes and stops GPS and screen wake lock',
    () async {
      await navigation.start();
      sample(10, 19.001, 73.002);
      await settle();
      expect(navigation.state.running, isTrue);
      sample(12, 19.001, 73.002);
      await settle();
      expect(navigation.state.phase, NavigationPhase.arrived);
      expect(navigation.state.remainingMeters, 0);
      expect(location.stream.hasListener, isFalse);
      expect(voice.awake.last, isFalse);
      expect(voice.spoken.last, contains('Route complete'));
    },
  );

  testWidgets(
    'loss of fresh GPS suspends voice without making a route request',
    (tester) async {
      await navigation.start();
      clock = clock.add(const Duration(seconds: 20));
      await tester.pump(const Duration(seconds: 20));
      expect(navigation.state.guidanceHeld, isTrue);
      expect(navigation.state.message, contains('GPS signal'));
      expect(repository.calls, 1);
      navigation.stop();
    },
  );

  test(
    'no offline voice retains visual navigation; poor initial GPS makes no call',
    () async {
      location.accuracy = 500;
      await navigation.start();
      expect(navigation.state.phase, NavigationPhase.paused);
      expect(repository.calls, 0);
      clock = clock.add(const Duration(seconds: 35));
      location.accuracy = 5;
      voice.available = false;
      await navigation.start();
      expect(navigation.state.running, isTrue);
      expect(navigation.state.voiceAvailable, isFalse);
      expect(voice.spoken, isEmpty);
    },
  );

  test(
    'Android speech bridge initializes, speaks, stops and reports missing engine',
    () async {
      const channel = MethodChannel('octane/navigation');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'initialize' || call.method == 'speak'
            ? true
            : null;
      });
      final service = NavigationVoice();
      expect(await service.initialize(), isTrue);
      expect(await service.speak('Turn left'), isTrue);
      await service.keepAwake(true);
      await service.stop();
      await service.shutdown();
      expect(calls.map((c) => c.method), [
        'initialize',
        'speak',
        'keepAwake',
        'stop',
        'shutdown',
      ]);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await service.initialize(), isFalse);
    },
  );

  testWidgets(
    'start, foreground pause, explicit resume and stop are accessible in app',
    (tester) async {
      final repo = TestRepository();
      final gps = TestLocation(DateTime.now);
      final tts = TestVoice();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            directionsRepositoryProvider.overrideWithValue(repo),
            locationServiceProvider.overrideWithValue(gps),
            navigationVoiceProvider.overrideWithValue(tts),
            directionsMapBuilderProvider.overrideWithValue(
              (_) => const SizedBox(height: 200),
            ),
          ],
          child: const MaterialApp(home: DirectionsScreen(station: station)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Start navigation'));
      await tester.tap(find.text('Start navigation'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Turn left onto Test Road'), findsOneWidget);
      expect(find.byTooltip('Mute guidance'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Resume navigation'), findsOneWidget);
      expect(gps.stream.hasListener, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.ensureVisible(find.text('Resume navigation'));
      await tester.tap(find.text('Resume navigation'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Stop navigation'));
      await tester.tap(find.text('Stop navigation'));
      await tester.pumpAndSettle();
      expect(gps.stream.hasListener, isFalse);
      expect(find.text('Start navigation'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await gps.stream.close();
    },
  );
}
