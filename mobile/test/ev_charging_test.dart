import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/directions_screen.dart';
import 'package:octane/features/directions/navigation_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/map/station_marker.dart';
import 'package:octane/features/stations/discovery_filters.dart';
import 'package:octane/features/stations/discovery_tools.dart';
import 'package:octane/features/stations/ev_charging.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_repository.dart';
import 'helpers/auth_fakes.dart';
import 'navigation_test.dart' show TestRepository, TestLocation, TestVoice;

Map<String, dynamic> chargerJson({bool connectors = true}) => {
  'id': 'station-a',
  'name': 'Mapped EV test',
  'brand': 'Test EV',
  'latitude': 19.001,
  'longitude': 73.002,
  'verification_status': 'COMMUNITY_ADDED',
  'is_verified': false,
  'source': 'OSM',
  'is_ev': true,
  'fuel_types': [],
  'charging': {
    'connectors':
        connectors
            ? [
              {
                'code': 'type2_combo',
                'label': 'CCS2',
                'count': 2,
                'output_kw': 60,
              },
            ]
            : [],
    'opening_hours': '24/7',
    'access': 'customers',
    'fee': 'yes',
    'source': 'OpenStreetMap',
  },
};

class FilterRepository extends StationRepository {
  FilterRepository() : super(ApiClient());
  DiscoveryFilters? last;
  @override
  Future<NearbyStations> discover({
    required double latitude,
    required double longitude,
    required DiscoveryFilters filters,
  }) async {
    last = filters;
    return NearbyStations(
      radiusMeters: 5000,
      stations: [if (filters.evOnly) FuelStation.fromJson(chargerJson())],
    );
  }
}

void main() {
  test(
    'withdrawn directory rows stay hidden from old cached discovery snapshots',
    () {
      final json = chargerJson();
      json['id'] = excludedDirectoryStationIds.first;
      final old = FuelStation.fromJson(json);
      final current = FuelStation.fromJson(chargerJson());
      final result = visibleStations(
        NearbyStations(
          radiusMeters: 5000,
          stations: [old, current],
          cached: true,
        ),
        [],
        false,
        Order.nearest,
      );
      expect(result.map((s) => s.id), ['station-a']);
    },
  );
  testWidgets(
    'directory ratings, dated prices and source licences remain visible',
    (tester) async {
      final json = chargerJson();
      json['source'] = 'EV_INDIA';
      (json['charging'] as Map).addAll(<String, Object>{
        'pricing': '₹18/kWh',
        'snapshot_date': '2026-12-01',
        'source_updated_at': '2026-11-15T10:00:00Z',
        'listed_by': ['Example network'],
        'source': 'EV Charge India',
        'attributions': [
          {
            'attribution': 'EV Charge India — Reclaim Chennai',
            'license': 'ODbL 1.0',
            'source_url':
                'https://github.com/reclaimchennai/india-ev-charging-dataset',
            'license_url': 'https://opendatacommons.org/licenses/odbl/1-0/',
          },
        ],
      });
      final station = FuelStation.fromJson(json);
      expect(station.sourceLabel, 'EV Charge India');
      expect(station.copyWith().charging!.snapshotDate, '2026-12-01');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EvChargingDetails(station: station),
            ),
          ),
        ),
      );
      expect(find.text('Listed price (snapshot): ₹18/kWh'), findsOneWidget);
      expect(find.text('Directory snapshot: 2026-12-01'), findsOneWidget);
      await tester.ensureVisible(find.text('Sources & data licences'));
      await tester.tap(find.text('Sources & data licences'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ODbL 1.0'), findsOneWidget);
    },
  );
  test(
    'generic EV survives parsing/copy/cache data without any known fuel or connector',
    () {
      final station = FuelStation.fromJson(chargerJson(connectors: false));
      expect(station.isEv, isTrue);
      expect(station.fuels, isEmpty);
      expect(station.charging!.connectors, isEmpty);
      expect(station.copyWith(distanceMeters: 200).isEv, isTrue);
      expect(StationMarker.keyFor(station), contains('ev-'));
      expect(const DiscoveryFilters(evOnly: true).restricted, isTrue);
      expect(const DiscoveryFilters(evOnly: true).toQuery()['ev_only'], isTrue);
    },
  );

  testWidgets(
    'EV chip clears incompatible fuel selections and works without catalog',
    (tester) async {
      final repo = FilterRepository();
      final controller = NearbyController(
          LocationService(),
          repo,
          initialFuels: ['petrol'],
        )
        ..location = GpsReading(
          latitude: 19,
          longitude: 73,
          accuracyMeters: 5,
          timestamp: DateTime.now(),
        );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nearbyControllerProvider.overrideWith((ref) => controller),
          ],
          child: const MaterialApp(home: Scaffold(body: StationTypeFilter())),
        ),
      );
      await tester.tap(find.text('EV charging'));
      await tester.pumpAndSettle();
      expect(repo.last!.evOnly, isTrue);
      expect(repo.last!.fuelIds, isEmpty);
      expect(controller.state.result!.stations.single.isEv, isTrue);
      await tester.tap(find.text('All stations'));
      await tester.pumpAndSettle();
      expect(repo.last!.evOnly, isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'mapped connector counts, power and restrictions display without booking claims',
    (tester) async {
      final panel = EvChargingDetails(
        station: FuelStation.fromJson(chargerJson()),
      );
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: SingleChildScrollView(child: panel))),
      );
      expect(find.text('CCS2 · 2 mapped connectors · 60 kW'), findsOneWidget);
      expect(find.text('Access: Customers only'), findsOneWidget);
      expect(find.text('Charging fee: Applies'), findsOneWidget);
      expect(find.textContaining('not live availability'), findsOneWidget);
      expect(find.textContaining('Book'), findsNothing);
    },
  );

  testWidgets(
    'unknown connector panel remains useful at 320 px and double text size',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final panel = EvChargingDetails(
        station: FuelStation.fromJson(chargerJson(connectors: false)),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(body: SingleChildScrollView(child: panel)),
          ),
        ),
      );
      expect(
        find.textContaining('Connector details are not mapped'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'EV station directions opens internal navigation and starts guidance',
    (tester) async {
      final gps = TestLocation(DateTime.now);
      final actions = StationActions(FuelStation.fromJson(chargerJson()));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((ref) => FakeAuthController()),
            directionsRepositoryProvider.overrideWithValue(TestRepository()),
            locationServiceProvider.overrideWithValue(gps),
            navigationVoiceProvider.overrideWithValue(TestVoice()),
            directionsMapBuilderProvider.overrideWithValue(
              (_) => const SizedBox(height: 220),
            ),
          ],
          child: MaterialApp(home: Scaffold(body: actions)),
        ),
      );
      await tester.tap(find.text('Get directions'));
      await tester.pumpAndSettle();
      expect(find.byType(DirectionsScreen), findsOneWidget);
      await tester.ensureVisible(find.text('Start navigation'));
      await tester.tap(find.text('Start navigation'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Turn left onto Test Road'), findsOneWidget);
      expect(gps.stream.hasListener, isTrue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(gps.stream.hasListener, isFalse);
      await tester.pumpWidget(const SizedBox());
      await gps.stream.close();
    },
  );

  test('map request includes EV flag and retains charging fields', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid/api/v1/'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          expect(request.queryParameters['ev_only'], isTrue);
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: {
                'radius_m': 0,
                'stations': [chargerJson()],
                'coverage_total': 1490,
                'area_count': 1,
                'ev_coverage_total': 66,
                'clusters': [],
              },
            ),
          );
        },
      ),
    );
    final result = await StationRepository(
      ApiClient(customDio: dio),
    ).mapViewport(
      south: 18,
      west: 72,
      north: 20,
      east: 74,
      zoom: 15,
      token: CancelToken(),
      evOnly: true,
    );
    expect(result.evOnly, isTrue);
    expect(result.evCoverageTotal, 66);
    expect(result.stations.single.charging!.connectors.single.outputKw, 60);
  });
}
