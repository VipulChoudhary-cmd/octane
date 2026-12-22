import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:octane/features/vehicles/vehicle.dart';
import 'package:octane/features/vehicles/garage_controller.dart';
import 'package:octane/features/vehicles/garage_screen.dart';
import 'package:octane/features/vehicles/trip_energy.dart';
import 'package:octane/features/vehicles/trip_energy_controller.dart';
import 'package:octane/features/directions/trip_station.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/navigation_controller.dart';
import 'navigation_test.dart' show navigationJson;
import 'helpers/auth_fakes.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:dio/dio.dart';
import 'directions_test.dart' show fix;

const petrol = VehicleSpec(
  id: 'p',
  make: 'Test',
  model: 'Car',
  variant: 'Petrol',
  category: 'Car / SUV',
  energy: 'PETROL',
  supportedFuels: ['PETROL'],
  connectors: [],
  rangeKm: 400,
  efficiency: 15,
  source: 'https://example.test',
  edition: 'Test',
);
const ev = VehicleSpec(
  id: 'e',
  make: 'Test',
  model: 'EV',
  variant: 'Electric',
  category: 'Car / SUV',
  energy: 'ELECTRIC',
  supportedFuels: ['ELECTRIC'],
  connectors: ['type2_combo'],
  rangeKm: 250,
  efficiency: 5,
  source: 'https://example.test',
  edition: 'Test',
);
const vehicle = SavedVehicle(
  id: 'v',
  specId: 'p',
  rangeKm: 400,
  efficiency: 15,
);
TripStation stop(
  String id,
  double fraction, {
  List<String> fuels = const ['PETROL'],
  List<String> connectors = const [],
  bool electric = false,
  double offset = 0,
}) => TripStation(
  id: id,
  name: id,
  brand: '',
  address: '',
  point: const LatLng(19, 73),
  isFuel: !electric,
  isEv: electric,
  routeFraction: fraction,
  offsetMeters: offset,
  source: 'OSM',
  fuelCategories: fuels,
  connectorCodes: connectors,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'bundled catalogue has unique real selections and valid starting estimates',
    () async {
      final data =
          jsonDecode(await rootBundle.loadString('assets/vehicles/india.json'))
              as Map;
      final rows =
          (data['vehicles'] as List)
              .map(
                (v) =>
                    VehicleSpec.fromJson(Map<String, dynamic>.from(v as Map)),
              )
              .toList();
      expect(rows.map((s) => s.make).toSet().length, greaterThanOrEqualTo(25));
      expect(
        rows.map((s) => '${s.make}/${s.model}').toSet().length,
        greaterThanOrEqualTo(100),
      );
      expect(rows.map((s) => s.id).toSet().length, rows.length);
      for (final s in rows) {
        expect(s.supportedFuels, contains(s.energy));
        expect(s.rangeKm, inInclusiveRange(10, 2000));
        expect(s.efficiency, inExclusiveRange(0, 101));
        expect(Uri.parse(s.source).scheme, 'https');
        expect(s.electric || s.connectors.isEmpty, isTrue);
      }
      final comet = rows.firstWhere((s) => s.model == 'Comet EV');
      expect(comet.connectors, isNot(contains('type2_combo')));
      expect(
        rows.where((s) => s.make == 'Ather').every((s) => s.connectors.isEmpty),
        isTrue,
      );
    },
  );
  test('sufficient starting range requires no invented stops', () {
    final p = planTripEnergy(
      spec: petrol,
      vehicle: vehicle,
      remainingRangeKm: 400,
      routeKm: 200,
      stations: [],
    );
    expect(p.complete, isTrue);
    expect(p.stops, isEmpty);
    expect(p.arrivalRangeKm, 200);
    expect(p.consumptionUnits, closeTo(200 / 15, .001));
  });
  test(
    'planner selects reachable stops with reserve and access contingency',
    () {
      final p = planTripEnergy(
        spec: petrol,
        vehicle: vehicle,
        remainingRangeKm: 200,
        routeKm: 600,
        stations: [stop('a', .15), stop('b', .2), stop('c', .7)],
      );
      expect(p.complete, isTrue);
      expect(p.stops.map((s) => s.station.id), ['b', 'c']);
      expect(p.stops.first.backup?.id, 'a');
      expect(p.travelKm, 610);
      expect(p.stops.every((s) => s.arrivalRangeKm >= 60), isTrue);
      expect(
        p.arrivalRangeKm,
        closeTo(
          200 +
              p.stops.fold<double>(0, (n, s) => n + s.addRangeKm) -
              p.travelKm,
          .0001,
        ),
      );
    },
  );
  test(
    'unknown fuel type and wrong connectors never become compatible stops',
    () {
      expect(
        stationMatchesVehicle(stop('unknown', .2, fuels: []), petrol),
        isFalse,
      );
      expect(
        stationMatchesVehicle(stop('diesel', .2, fuels: ['DIESEL']), petrol),
        isFalse,
      );
      expect(
        stationMatchesVehicle(
          stop('wrong', .2, electric: true, connectors: ['chademo']),
          ev,
        ),
        isFalse,
      );
      expect(
        stationMatchesVehicle(
          stop('ccs', .2, electric: true, connectors: ['type2_combo']),
          ev,
        ),
        isTrue,
      );
    },
  );
  test('missing compatibility causes an explicit incomplete plan', () {
    final p = planTripEnergy(
      spec: petrol,
      vehicle: vehicle,
      remainingRangeKm: 100,
      routeKm: 600,
      stations: [stop('unknown', .05, fuels: []), stop('late', .5)],
    );
    expect(p.complete, isFalse);
    expect(p.stops, isEmpty);
    expect(p.gapAfterKm, 40);
    expect(p.unlistedCount, 1);
  });
  test(
    'access allowance prevents optimistic reachability at the range boundary',
    () {
      final p = planTripEnergy(
        spec: petrol,
        vehicle: vehicle,
        remainingRangeKm: 200,
        routeKm: 600,
        stations: [stop('too far', .23, offset: 1000)],
      );
      expect(p.complete, isFalse);
      expect(p.stops, isEmpty);
    },
  );
  test(
    'passed stations are excluded and distance starts at current progress',
    () {
      final p = planTripEnergy(
        spec: petrol,
        vehicle: vehicle,
        remainingRangeKm: 300,
        routeKm: 600,
        progressFraction: .5,
        stations: [stop('passed', .2), stop('ahead', .7)],
      );
      expect(p.routeKm, 300);
      expect(p.compatibleCount, 1);
      expect(p.stops.first.distanceKm, closeTo(120, .001));
    },
  );
  for (final value in [double.nan, double.infinity, -1.0]) {
    test(
      'invalid remaining range $value is rejected',
      () => expect(
        () => planTripEnergy(
          spec: petrol,
          vehicle: vehicle,
          remainingRangeKm: value,
          routeKm: 100,
          stations: [],
        ),
        throwsFormatException,
      ),
    );
  }
  test(
    'zero fuel never produces a reachable stop or a negative coverage distance',
    () {
      final p = planTripEnergy(
        spec: petrol,
        vehicle: vehicle,
        remainingRangeKm: 0,
        routeKm: 100,
        stations: [stop('near', .01)],
      );
      expect(p.complete, isFalse);
      expect(p.stops, isEmpty);
      expect(p.gapAfterKm, 0);
    },
  );
  test(
    'EV target charge and range reserve are preserved over several legs',
    () {
      const electricVehicle = SavedVehicle(
        id: 'ev',
        specId: 'e',
        rangeKm: 250,
        efficiency: 5,
      );
      final p = planTripEnergy(
        spec: ev,
        vehicle: electricVehicle,
        remainingRangeKm: 200,
        routeKm: 600,
        targetPercent: 80,
        stations: [
          for (final f in [.2, .45, .7, .85])
            stop('ev$f', f, electric: true, connectors: ['type2_combo']),
        ],
      );
      expect(p.complete, isTrue);
      expect(p.stops.length, 4);
      expect(
        p.stops.every(
          (s) =>
              s.arrivalRangeKm >= 37.5 &&
              s.addRangeKm + s.arrivalRangeKm == 200,
        ),
        isTrue,
      );
      expect(
        p.arrivalRangeKm,
        closeTo(
          200 +
              p.stops.fold<double>(0, (n, s) => n + s.addRangeKm) -
              p.travelKm,
          .0001,
        ),
      );
    },
  );
  test(
    'registered destinations use the generic private endpoint without vehicle data',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'));
      final paths = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            paths.add(options.path);
            if (paths.length == 1)
              expect((options.data as Map).keys.toSet(), {
                'trip_id',
                'origin',
                'destination',
              });
            handler.resolve(
              Response(
                requestOptions: options,
                data: {...navigationJson(), 'station_id': 'trip-test'},
              ),
            );
          },
        ),
      );
      final repo = DirectionsRepository(ApiClient(customDio: dio));
      repo.registerTrip('trip-test', const LatLng(19.001, 73.002));
      await repo.fetch('trip-test', fix(), CancelToken());
      repo.unregisterTrip('trip-test');
      await repo.fetch('trip-test', fix(), CancelToken());
      expect(paths, ['directions/trip', 'stations/trip-test/directions']);
      dio.close();
    },
  );
  test(
    'account changes clear in-memory selected vehicles and energy sessions',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final auth = FakeAuthController();
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((ref) => auth),
          garagePreferencesProvider.overrideWith((ref) async => prefs),
        ],
      );
      final garageSub = container.listen(garageProvider, (_, __) {});
      final energySub = container.listen(
        tripEnergyProvider('trip'),
        (_, __) {},
      );
      await Future<void>.delayed(Duration.zero);
      await container.read(garageProvider.notifier).save(vehicle);
      container
          .read(tripEnergyProvider('trip').notifier)
          .configure(
            vehicle: vehicle,
            spec: petrol,
            levelPercent: 50,
            reservePercent: 15,
            targetPercent: 100,
          );
      auth.setSession(testSession('other-account'));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(garageProvider).requireValue.vehicles, isEmpty);
      expect(container.read(tripEnergyProvider('trip')), isNull);
      expect(prefs.getString('vehicles.v1.guest'), isNotNull);
      garageSub.close();
      energySub.close();
      container.dispose();
    },
  );
  test(
    'vehicle persistence supports restart, default selection, editing and deletion',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final controller = GarageController(
        'vehicles.v1.guest',
        Future.value(prefs),
      );
      await Future<void>.delayed(Duration.zero);
      await controller.save(vehicle);
      await controller.save(
        const SavedVehicle(id: 'v2', specId: 'e', rangeKm: 250, efficiency: 5),
      );
      await controller.select('v2');
      final restored = GarageController(
        'vehicles.v1.guest',
        Future.value(prefs),
      );
      await Future<void>.delayed(Duration.zero);
      expect(restored.state.requireValue.selected?.id, 'v2');
      await restored.remove('v2');
      expect(restored.state.requireValue.selected?.id, 'v');
      await restored.save(
        const SavedVehicle(
          id: 'v',
          specId: 'p',
          nickname: 'Updated',
          rangeKm: 350,
          efficiency: 14,
        ),
      );
      expect(restored.state.requireValue.vehicles.length, 1);
      expect(restored.state.requireValue.selected?.nickname, 'Updated');
      controller.dispose();
      restored.dispose();
    },
  );
  test('guest and signed-in vehicle stores stay separate', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final guest = GarageController('vehicles.v1.guest', Future.value(prefs));
    final account = GarageController(
      'vehicles.v1.account',
      Future.value(prefs),
    );
    await Future<void>.delayed(Duration.zero);
    await guest.save(vehicle);
    expect(account.state.requireValue.vehicles, isEmpty);
    expect(prefs.getString('vehicles.v1.account'), isNull);
    guest.dispose();
    account.dispose();
  });
  test(
    'corrupt storage remains intact and does not become an empty writable garage',
    () async {
      SharedPreferences.setMockInitialValues({'bad': 'not-json'});
      final prefs = await SharedPreferences.getInstance();
      final c = GarageController('bad', Future.value(prefs));
      await Future<void>.delayed(Duration.zero);
      expect(c.state.hasError, isTrue);
      expect(prefs.getString('bad'), 'not-json');
      c.dispose();
    },
  );
  test('range decreases once per progress change and survives rerouting', () {
    final first = DrivingRoute.fromJson(navigationJson());
    final second = DrivingRoute.fromJson(navigationJson());
    final c = TripEnergyController();
    c.configure(
      vehicle: vehicle,
      spec: petrol,
      levelPercent: 50,
      reservePercent: 15,
      targetPercent: 100,
      navigation: NavigationState(route: first),
    );
    final nav = NavigationState(
      route: first,
      phase: NavigationPhase.navigating,
      progressFraction: .5,
    );
    c.progress(nav);
    final remaining = c.state!.remainingKm;
    expect(remaining, closeTo(200 - .1605, .00001));
    c.progress(nav);
    expect(c.state!.remainingKm, remaining);
    c.progress(
      NavigationState(route: second, phase: NavigationPhase.navigating),
    );
    expect(c.state!.remainingKm, remaining);
    c.progress(NavigationState(route: second, phase: NavigationPhase.paused));
    expect(c.state!.needsLevel, isTrue);
    c.dispose();
  });
  testWidgets(
    'company/model/variant selection prefills and saves without manual specifications',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final catalogue = await tester.runAsync(() async {
        final data =
            jsonDecode(
                  await rootBundle.loadString('assets/vehicles/india.json'),
                )
                as Map;
        return (data['vehicles'] as List)
            .map(
              (v) => VehicleSpec.fromJson(Map<String, dynamic>.from(v as Map)),
            )
            .toList();
      });
      await tester.binding.setSurfaceSize(const Size(430, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            vehicleCatalogueProvider.overrideWith((ref) async => catalogue!),
            garagePreferencesProvider.overrideWith((ref) async => prefs),
          ],
          child: const MaterialApp(home: GarageScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add your vehicle'));
      await tester.pumpAndSettle();
      Future<void> select(String label, String value) async {
        await tester.tap(
          find.widgetWithText(DropdownButtonFormField<String>, label),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(value).last);
        await tester.pumpAndSettle();
      }

      await select('Vehicle type', 'Car / SUV');
      await select('Company', 'Maruti Suzuki');
      await select('Model', 'Swift');
      await select('Engine / battery variant', 'Petrol manual');
      expect(find.text('400'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Save vehicle'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Save vehicle'));
      await tester.pumpAndSettle();
      expect(find.text('Maruti Suzuki Swift'), findsOneWidget);
      expect(find.text('Default'), findsOneWidget);
      expect(find.text('Plan a fuel / charging trip'), findsOneWidget);
    },
  );
}
