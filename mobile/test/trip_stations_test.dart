import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/navigation_controller.dart';
import 'package:octane/features/directions/trip_stations.dart';
import 'package:octane/features/stations/station.dart';
import 'navigation_test.dart'
    show navigationJson, TestLocation, TestRepository, TestVoice;

Map<String, dynamic> stop(
  String id,
  double fraction, {
  bool fuel = true,
  bool ev = false,
}) => {
  'id': id,
  'name': 'Station $id',
  'brand': 'Mapped operator',
  'address': 'Mapped address',
  'latitude': 19.0003,
  'longitude': 73.0004,
  'is_fuel': fuel,
  'is_ev': ev,
  'source': 'OSM',
  'route_fraction': fraction,
  'offset_m': 50,
};

Map<String, dynamic> tripJson({
  GpsReading? origin,
  List<Map<String, dynamic>>? stops,
}) {
  final rows =
      stops ??
      [
        stop('fuel', .1),
        stop('ev', .6, fuel: false, ev: true),
        stop('dual', .9, ev: true),
      ];
  return {
    ...navigationJson(origin: origin),
    'route_stations': {
      'available': true,
      'corridor_m': 1000,
      'items': rows,
      'total_count': rows.length,
      'truncated': false,
    },
  };
}

class FixedTripNavigation extends NavigationController {
  FixedTripNavigation(DrivingRoute route, {bool running = true})
    : super(
        route.stationId,
        TestRepository(),
        TestLocation(DateTime.now),
        TestVoice(),
      ) {
    state = NavigationState(
      route: route,
      phase: running ? NavigationPhase.navigating : NavigationPhase.idle,
    );
  }
  NavigationState get current => state;
  void advance(double fraction) =>
      state = state.copy(progressFraction: fraction);
  void replace(DrivingRoute route) =>
      state = NavigationState(route: route, phase: NavigationPhase.navigating);
}

void main() {
  test(
    'trip station data is classified and optional metadata cannot break routing',
    () {
      final route = DrivingRoute.fromJson(tripJson());
      expect(route.routeStations.available, isTrue);
      expect(route.routeStations.items.map((s) => s.kind), [
        'Fuel station',
        'EV charging',
        'Fuel + EV charging',
      ]);
      expect(route.routeStations.items.map((s) => s.markerColor), [
        '#E65100',
        '#7B1FA2',
        '#00796B',
      ]);
      for (final bad in [
        null,
        {'available': true, 'items': 'bad'},
        {
          ...tripJson()['route_stations'] as Map,
          'items': [stop('bad', double.nan)],
        },
        {
          ...tripJson()['route_stations'] as Map,
          'items': List.generate(2001, (i) => stop('point-$i', .5)),
        },
      ]) {
        final parsed = DrivingRoute.fromJson({
          ...tripJson(),
          'route_stations': bad,
        });
        expect(parsed.routeStations.available, isFalse);
        expect(parsed.points, isNotEmpty);
        expect(parsed.steps, isNotEmpty);
      }
    },
  );

  test(
    'withdrawn, duplicate and destination IDs are never listed as upcoming',
    () {
      final route = DrivingRoute.fromJson(
        tripJson(
          stops: [
            stop('same', .2),
            stop('same', .3),
            stop('station-a', .8),
            stop(excludedDirectoryStationIds.first, .5),
          ],
        ),
      );
      expect(route.routeStations.items.map((s) => s.id), ['same']);
    },
  );

  test(
    'upcoming stations follow progress, arrival and bounded map rendering',
    () {
      final route = DrivingRoute.fromJson(tripJson());
      final state = NavigationState(
        route: route,
        phase: NavigationPhase.navigating,
        progressFraction: .5,
      );
      expect(upcomingTripStations(route, state).map((s) => s.id), [
        'ev',
        'dual',
      ]);
      expect(
        tripStationDistance(route.routeStations.items[1], route, state),
        closeTo(32.1, .1),
      );
      expect(
        upcomingTripStations(route, state.copy(phase: NavigationPhase.arrived)),
        isEmpty,
      );
      expect(
        upcomingTripMapStations(route, state.copy(rerouting: true)),
        isEmpty,
      );
      final many = DrivingRoute.fromJson(
        tripJson(
          stops: List.generate(150, (i) => stop('stop-$i', (i + 1) / 151)),
        ),
      );
      final markers = upcomingTripMapStations(many, const NavigationState());
      expect(markers, hasLength(60));
      expect(markers.first.id, 'stop-0');
      expect(markers.last.id, 'stop-59');
      expect(
        upcomingTripStations(many, const NavigationState()),
        hasLength(150),
      );
    },
  );

  test(
    'GPS progress removes passed stations without requesting another route',
    () async {
      var now = DateTime(2026, 12, 22, 12);
      final location = TestLocation(() => now);
      final repository =
          TestRepository()
            ..pending = Future.value(DrivingRoute.fromJson(tripJson()));
      final controller = NavigationController(
        'station-a',
        repository,
        location,
        TestVoice(),
        now: () => now,
      );
      try {
        await controller.start();
        expect(
          upcomingTripStations(controller.state.route!, controller.state),
          hasLength(3),
        );
        now = now.add(const Duration(seconds: 4));
        location.stream.add(
          GpsReading(
            latitude: 19,
            longitude: 73.0006,
            accuracyMeters: 5,
            timestamp: now,
          ),
        );
        expect(controller.state.progressFraction, greaterThan(.1));
        expect(
          upcomingTripStations(
            controller.state.route!,
            controller.state,
          ).map((s) => s.id),
          ['ev', 'dual'],
        );
        expect(repository.calls, 1);
      } finally {
        controller.dispose();
        await location.stream.close();
      }
    },
  );

  test(
    'automatic rerouting replaces the station list with the new route points',
    () async {
      final start = DateTime(2026, 12, 22, 12);
      var now = start;
      final location = TestLocation(() => now);
      final repository =
          TestRepository()
            ..pending = Future.value(DrivingRoute.fromJson(tripJson()));
      final controller = NavigationController(
        'station-a',
        repository,
        location,
        TestVoice(),
        now: () => now,
      );
      try {
        await controller.start();
        final newOrigin = GpsReading(
          latitude: 19.0006,
          longitude: 73.0003,
          accuracyMeters: 5,
          timestamp: start.add(const Duration(seconds: 38)),
        );
        repository.pending = Future.value(
          DrivingRoute.fromJson(
            tripJson(
              origin: newOrigin,
              stops: [stop('new-route-ev', .5, fuel: false, ev: true)],
            ),
          ),
        );
        for (final second in [32, 35, 38]) {
          now = start.add(Duration(seconds: second));
          location.stream.add(
            GpsReading(
              latitude: newOrigin.latitude,
              longitude: newOrigin.longitude,
              accuracyMeters: 5,
              timestamp: now,
            ),
          );
        }
        await Future<void>.delayed(Duration.zero);
        expect(repository.calls, 2);
        expect(
          controller.state.route!.routeStations.items.single.id,
          'new-route-ev',
        );
        expect(controller.state.progressFraction, lessThan(.01));
      } finally {
        controller.dispose();
        await location.stream.close();
      }
    },
  );

  testWidgets(
    'navigation shows upcoming names and the full list filters fuel versus EV',
    (tester) async {
      final route = DrivingRoute.fromJson(tripJson());
      late FixedTripNavigation navigation;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            navigationProvider(
              'station-a',
            ).overrideWith((_) => navigation = FixedTripNavigation(route)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: TripStopsPanel(route: route)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Station fuel'), findsOneWidget);
      expect(find.text('Station ev'), findsOneWidget);
      await tester.tap(find.text('See upcoming stops (3)'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'EV charging'));
      await tester.pumpAndSettle();
      Finder inside(String name) => find.descendant(
        of: find.byType(TripStopsList),
        matching: find.text(name),
      );
      expect(inside('Station fuel'), findsNothing);
      expect(inside('Station ev'), findsOneWidget);
      expect(inside('Station dual'), findsOneWidget);
      navigation.advance(.7);
      await tester.pumpAndSettle();
      expect(inside('Station ev'), findsNothing);
      expect(inside('Station dual'), findsOneWidget);
      navigation.replace(
        DrivingRoute.fromJson(
          tripJson(stops: [stop('replacement', .5, fuel: false, ev: true)]),
        ),
      );
      await tester.pumpAndSettle();
      expect(inside('Station replacement'), findsOneWidget);
      expect(inside('Station dual'), findsNothing);
    },
  );

  testWidgets(
    'station details explicitly pause navigation and retain the original destination',
    (tester) async {
      final route = DrivingRoute.fromJson(tripJson());
      late FixedTripNavigation navigation;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder:
                (_, __) => Scaffold(
                  body: SingleChildScrollView(
                    child: TripStopsPanel(route: route),
                  ),
                ),
          ),
          GoRoute(
            path: '/stations/:id',
            builder:
                (_, s) => Scaffold(
                  body: Text('Details for ${s.pathParameters['id']}'),
                ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            navigationProvider(
              'station-a',
            ).overrideWith((_) => navigation = FixedTripNavigation(route)),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('See upcoming stops (3)'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TripStopsList),
          matching: find.text('Station fuel'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pause navigation & view station details'));
      await tester.pumpAndSettle();
      expect(find.text('Details for fuel'), findsOneWidget);
      expect(find.byType(TripStopsList), findsNothing);
      expect(navigation.current.phase, NavigationPhase.paused);
      expect(navigation.current.route!.stationId, 'station-a');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('trip stop labels remain usable at 320 dp with double text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final route = DrivingRoute.fromJson(tripJson());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          navigationProvider(
            'station-a',
          ).overrideWith((_) => FixedTripNavigation(route)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: TripStopsPanel(route: route)),
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('See upcoming stops (3)'));
    await tester.tap(find.text('See upcoming stops (3)'));
    await tester.pumpAndSettle();
    expect(find.byType(TripStopsList), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lookup failure is distinct from having no more mapped stops', (
    tester,
  ) async {
    final route = DrivingRoute.fromJson(navigationJson());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          navigationProvider(
            'station-a',
          ).overrideWith((_) => FixedTripNavigation(route)),
        ],
        child: MaterialApp(home: Scaffold(body: TripStopsPanel(route: route))),
      ),
    );
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    expect(find.textContaining('No more mapped'), findsNothing);
  });

  testWidgets(
    'an open station sheet never claims an old stop is ahead after a reroute',
    (tester) async {
      final route = DrivingRoute.fromJson(tripJson());
      late FixedTripNavigation navigation;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            navigationProvider(
              'station-a',
            ).overrideWith((_) => navigation = FixedTripNavigation(route)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: TripStopsPanel(route: route)),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Station fuel'));
      await tester.pumpAndSettle();
      navigation.replace(
        DrivingRoute.fromJson(tripJson(stops: [stop('different', .5)])),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('This station is not listed along your updated route.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
