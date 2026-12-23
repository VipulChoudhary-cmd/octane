import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/places/place.dart';
import 'package:octane/features/places/place_search_controller.dart';
import 'package:octane/features/places/place_search_screen.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/station_repository.dart';
import 'package:octane/features/stations/discovery_filters.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/directions_screen.dart';
import 'package:octane/features/vehicles/vehicle.dart';
import 'package:octane/features/vehicles/garage_controller.dart';
import 'directions_test.dart' show station, fix;

const place = PlaceSuggestion(
  id: 'gn:1',
  name: 'Kharghar',
  address: 'Raigad, Maharashtra, India',
  latitude: 19.0525,
  longitude: 73.0735,
  kind: 'Locality',
  source: 'GeoNames',
);
OfflinePlaceIndex sampleIndex() => OfflinePlaceIndex([
  [
    '1',
    'Kharghar',
    ['खारघर'],
    'Raigad',
    19.0525,
    73.0735,
    'Locality',
    100000,
  ],
  [
    '2',
    'Pune',
    ['Poona'],
    'Pune',
    18.5204,
    73.8567,
    'Place',
    3000000,
  ],
]);

class Online extends PlaceSearchRepository {
  Online() : super(ApiClient());
  final queries = <String>[], tokens = <CancelToken>[];
  final pending = <Completer<OnlinePlaces>>[];
  @override
  Future<OnlinePlaces> search(String query, CancelToken token) {
    queries.add(query);
    tokens.add(token);
    final c = Completer<OnlinePlaces>();
    pending.add(c);
    return c.future;
  }
}

class Gps extends LocationService {
  int calls = 0;
  @override
  Future<GpsReading> getCurrentLocation({Duration? timeLimit}) async {
    calls++;
    return fix();
  }
}

class Stations extends StationRepository {
  Stations() : super(ApiClient());
  final points = <LatLng>[], filtersSeen = <DiscoveryFilters>[];
  @override
  Future<NearbyStations> discover({
    required double latitude,
    required double longitude,
    required DiscoveryFilters filters,
  }) async {
    points.add(LatLng(latitude, longitude));
    filtersSeen.add(filters);
    return const NearbyStations(radiusMeters: 5000, stations: []);
  }
}

class Routes extends DirectionsRepository {
  Routes() : super(ApiClient());
  final targets = <String, LatLng>{};
  GpsReading? start;
  @override
  void registerTrip(String id, LatLng destination) {
    targets[id] = destination;
    super.registerTrip(id, destination);
  }

  @override
  void unregisterTrip(String id) {
    targets.remove(id);
    super.unregisterTrip(id);
  }

  @override
  Future<DrivingRoute> fetch(
    String id,
    GpsReading gps,
    CancelToken cancel,
  ) async {
    start = gps;
    final p = targets[id]!;
    return DrivingRoute.fromJson({
      'station_id': id,
      'distance_m': 2400,
      'duration_s': 360,
      'origin': {'latitude': gps.latitude, 'longitude': gps.longitude},
      'destination': {'latitude': p.latitude, 'longitude': p.longitude},
      'coordinates': [
        [gps.longitude, gps.latitude],
        [p.longitude, p.latitude],
      ],
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'typing unmatched landmarks and addresses never calls a public geocoder',
    () async {
      final repo = Online();
      final c = PlaceSearchController(
        repo,
        Future.value(sampleIndex()),
        delay: const Duration(milliseconds: 5),
      );
      c.setQuery('Pune railway station');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      c.setQuery('Sector 20 Kharghar');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.queries, isEmpty);
      c.dispose();
    },
  );
  test('offline gazetteer is licensed, bounded and supports aliases', () async {
    final data =
        jsonDecode(
              await rootBundle.loadString('assets/places/maharashtra.json'),
            )
            as Map;
    expect(data['license'], 'CC BY 4.0');
    expect((data['items'] as List).length, 23239);
    final index = OfflinePlaceIndex(data['items'] as List);
    for (final q in ['Kharghar', 'Mumbai', 'Pune', 'Nagpur']) {
      expect(index.search(q).first.name.toLowerCase(), q.toLowerCase());
    }
    expect(sampleIndex().search('Poona').single.name, 'Pune');
    expect(sampleIndex().search('खारघर').single.name, 'Kharghar');
    expect(index.search('pu').length, lessThanOrEqualTo(8));
    for (final raw in data['items'] as List) {
      final r = raw as List;
      expect(r[4], inInclusiveRange(15.6, 22.1));
      expect(r[5], inInclusiveRange(72.6, 80.95));
    }
  });
  test(
    'OSM streets and landmarks are independently licensed and work offline',
    () async {
      final data =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/places/maharashtra_osm.json',
                ),
              )
              as Map;
      expect(data['license'], 'ODbL 1.0');
      expect((data['items'] as List).length, 199895);
      final index = OfflinePlaceIndex(data['items'] as List);
      final station = index.search('Pune railway station').first;
      expect(station.kind, 'Railway station');
      expect(station.source, 'OpenStreetMap');
      expect(station.id, startsWith('osm:'));
      expect(index.search('MG Road').first.kind, 'Street');
      for (final raw in data['items'] as List) {
        final r = raw as List;
        expect(r[4], inInclusiveRange(15.6, 22.1));
        expect(r[5], inInclusiveRange(72.6, 80.95));
      }
    },
  );
  test('invalid and non-finite online positions are rejected', () {
    final j = {
      'id': 'x',
      'name': 'x',
      'address': 'x',
      'kind': 'Place',
      'source': 'Photon',
      'latitude': 19,
      'longitude': 73,
    };
    for (final p in [
      {'latitude': double.nan},
      {'longitude': 0},
      {'latitude': true},
      {'name': ''},
    ]) {
      expect(
        () => PlaceSuggestion.fromJson({...j, ...p}),
        throwsFormatException,
      );
    }
  });
  test('local matches do not call the online service', () async {
    final repo = Online();
    final c = PlaceSearchController(
      repo,
      Future.value(sampleIndex()),
      delay: const Duration(milliseconds: 5),
    );
    c.setQuery('Kharghar');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(c.state.items.single.name, 'Kharghar');
    expect(repo.queries, isEmpty);
    c.dispose();
  });
  test(
    'late explicit backend responses cannot replace a newer query',
    () async {
      final repo = Online();
      final c = PlaceSearchController(
        repo,
        Future.value(sampleIndex()),
        delay: const Duration(milliseconds: 5),
      );
      c.setQuery('zzz');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      unawaited(c.searchOnline());
      c.setQuery('abcd');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      unawaited(c.searchOnline());
      expect(repo.tokens.first.isCancelled, isTrue);
      expect(repo.queries, ['zzz', 'abcd']);
      repo.pending.last.complete(const OnlinePlaces([place], 'ok'));
      await Future<void>.delayed(Duration.zero);
      repo.pending.first.complete(const OnlinePlaces([], 'ok'));
      await Future<void>.delayed(Duration.zero);
      expect(c.state.query, 'abcd');
      expect(c.state.items.single.name, 'Kharghar');
      c.dispose();
    },
  );
  test(
    'clearing search cancels timers and removes prior suggestions',
    () async {
      final repo = Online();
      final c = PlaceSearchController(
        repo,
        Future.value(sampleIndex()),
        delay: const Duration(milliseconds: 10),
      );
      c.setQuery('unknown');
      await Future<void>.delayed(Duration.zero);
      c.setQuery('');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(c.state.items, isEmpty);
      expect(repo.queries, isEmpty);
      c.dispose();
    },
  );
  test('online failure preserves offline suggestions', () async {
    final repo = Online();
    final c = PlaceSearchController(repo, Future.value(sampleIndex()));
    c.setQuery('Pune');
    await Future<void>.delayed(Duration.zero);
    final online = c.searchOnline();
    repo.pending.single.completeError(StateError('offline'));
    await online;
    expect(c.state.items.single.name, 'Pune');
    expect(c.state.message, contains('could not connect'));
    c.dispose();
  });
  test(
    'online repository sends only query text and reuses successful memory cache',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'));
      var calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            calls++;
            expect(o.path, 'places/search');
            expect(o.data, {'query': 'Pune'});
            h.resolve(
              Response(
                requestOptions: o,
                data: {'items': [], 'status': 'ok', 'retry_after_seconds': 0},
              ),
            );
          },
        ),
      );
      final repo = PlaceSearchRepository(ApiClient(customDio: dio));
      await repo.search('Pune', CancelToken());
      await repo.search('Pune', CancelToken());
      expect(calls, 1);
      dio.close();
    },
  );
  test(
    'nearby search uses selected-place coordinates without requesting or overwriting GPS',
    () async {
      final gps = Gps(), repo = Stations();
      final c = NearbyController(gps, repo);
      final real = fix();
      c.location = real;
      await c.searchAround(18.5204, 73.8567, 'Pune');
      expect(gps.calls, 0);
      expect(identical(c.location, real), isTrue);
      expect(repo.points.single, const LatLng(18.5204, 73.8567));
      expect(c.state.placeLabel, 'Pune');
      expect(c.state.filters.evOnly, isFalse);
      await c.setFilters(c.state.filters.copyWith(evOnly: true));
      expect(c.state.placeLabel, 'Pune');
      expect(repo.points.last, const LatLng(18.5204, 73.8567));
      await c.refresh(recenter: true);
      expect(gps.calls, 1);
      expect(c.state.placeLabel, isNull);
      expect(repo.points.last, LatLng(real.latitude, real.longitude));
      c.dispose();
    },
  );
  test('searched places can browse without a GPS fix and never become one', () {
    final c = MapController(Gps(), Stations());
    c.browsePlace(18.52, 73.85);
    expect(c.state.requireValue.location.fix, isNull);
    c.dispose();
  });
  test(
    'map browsing preserves actual GPS independently of searched-place camera target',
    () {
      final gps = fix();
      final c = MapController(Gps(), Stations())..adoptSelection(station, gps);
      c.browsePlace(18.52, 73.85);
      expect(identical(c.state.requireValue.location.fix, gps), isTrue);
      expect(c.state.requireValue.location.latitude, gps.latitude);
      c.dispose();
    },
  );
  for (final action in PlaceAction.values) {
    testWidgets('suggestions return the selected ${action.name} action', (
      tester,
    ) async {
      final choices = <PlaceChoice>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlinePlaceIndexProvider.overrideWith(
              (ref) async => sampleIndex(),
            ),
            locationActionHandlerProvider.overrideWithValue((
              context,
              ref,
              choice,
            ) async {
              choices.add(choice);
            }),
          ],
          child: const MaterialApp(home: Scaffold(body: LocationSearchBar())),
        ),
      );
      await tester.tap(find.text('Search city, locality, address or landmark'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('location-query')),
        'Kharghar',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Kharghar'));
      await tester.pumpAndSettle();
      for (final label in [
        'View on map',
        'Find nearby stations',
        'Plan a trip here',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(
        find.text(switch (action) {
          PlaceAction.map => 'View on map',
          PlaceAction.nearby => 'Find nearby stations',
          PlaceAction.trip => 'Plan a trip here',
        }),
      );
      await tester.pumpAndSettle();
      expect(choices.single.action, action);
      expect(choices.single.place.point, place.point);
    });
  }
  testWidgets(
    'plan-a-trip action registers the selected destination and starts from real GPS',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gps = Gps(), routes = Routes();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlinePlaceIndexProvider.overrideWith(
              (ref) async => sampleIndex(),
            ),
            locationServiceProvider.overrideWithValue(gps),
            directionsRepositoryProvider.overrideWithValue(routes),
            directionsMapBuilderProvider.overrideWithValue(
              (route) => const SizedBox(),
            ),
            vehicleCatalogueProvider.overrideWith((ref) async => []),
            garagePreferencesProvider.overrideWith((ref) async => prefs),
          ],
          child: const MaterialApp(home: Scaffold(body: LocationSearchBar())),
        ),
      );
      await tester.tap(find.text('Search city, locality, address or landmark'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('location-query')),
        'Kharghar',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Kharghar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan a trip here'));
      await tester.pumpAndSettle();
      expect(find.text('Trip directions'), findsOneWidget);
      expect(routes.targets.values.single, place.point);
      expect(gps.calls, 1);
      expect(routes.start!.latitude, fix().latitude);
      expect(routes.start!.longitude, fix().longitude);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(routes.targets, isEmpty);
    },
  );
}
