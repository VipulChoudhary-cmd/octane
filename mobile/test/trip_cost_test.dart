import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/vehicles/trip_cost.dart';
import 'package:octane/features/vehicles/trip_energy.dart';
import 'package:octane/features/vehicles/trip_planner_screen.dart';
import 'package:octane/features/vehicles/garage_controller.dart';
import 'package:octane/features/vehicles/vehicle.dart';
import 'package:octane/features/directions/trip_station.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'vehicle_planner_test.dart' show petrol, ev, vehicle;
import 'navigation_test.dart' show navigationJson;

const origin = LatLng(19.076, 72.8777);
final today = DateTime.utc(2026, 12, 23);
Future<EnergyPriceBook> book() async => EnergyPriceBook.fromJson(
  jsonDecode(await rootBundle.loadString('assets/vehicles/energy_prices.json'))
      as Map,
);
EnergyPlan plan({
  List<EnergyStop> stops = const [],
  double distance = 100,
  double units = 10,
}) => EnergyPlan(
  stops: stops,
  complete: true,
  arrivalRangeKm: 100,
  routeKm: distance,
  travelKm: distance + stops.fold(0, (n, s) => n + s.accessAllowanceKm),
  consumptionUnits: units,
  compatibleCount: stops.length,
  unlistedCount: 0,
);
TripStation station(EnergyRate? price) => TripStation(
  id: 'ev',
  name: 'EV',
  brand: '',
  address: '',
  point: origin,
  isFuel: false,
  isEv: true,
  routeFraction: .5,
  offsetMeters: 0,
  source: 'EV_INDIA',
  connectorCodes: const ['type2_combo'],
  chargingPrice: price,
);
final evVehicle = SavedVehicle(
  id: 'ev',
  specId: 'e',
  rangeKm: 250,
  efficiency: 5,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'automatic fuel estimate needs no override and uses a dated area reference',
    () async {
      final b = await book();
      final p = planTripEnergy(
        spec: petrol,
        vehicle: vehicle,
        remainingRangeKm: 400,
        routeKm: 150,
        stations: [],
      );
      final c = estimateTripCost(
        plan: p,
        vehicle: vehicle,
        spec: petrol,
        origin: origin,
        book: b,
        now: today,
      );
      expect(c.amount, closeTo(1112.1, .001));
      expect(c.purchaseAmount, 0);
      expect(c.initialRate.basis, 'published_reference');
      expect(c.initialRate.day, '2026-12-22');
      expect(c.low, lessThan(c.amount));
      expect(c.high, greaterThan(c.amount));
    },
  );
  test('remote areas and stale references are labelled estimates', () async {
    final b = await book();
    final remote = b.forPoint('PETROL', const LatLng(21.15, 79.08), now: today);
    expect(remote.area, contains('outside city'));
    expect(remote.low, closeTo(remote.amount * .9, .001));
    expect(
      b.forPoint('CNG', const LatLng(21.15, 79.08), now: today).basis,
      'assumption',
    );
    expect(
      b.forPoint('PETROL', origin, now: DateTime.utc(2027, 1, 10)).basis,
      'assumption',
    );
    expect(
      b.forPoint('CNG', const LatLng(18.52, 73.85), now: today).amount,
      99,
    );
  });
  test('EV fallback includes explicitly modelled charging losses', () async {
    final c = estimateTripCost(
      plan: plan(units: 20),
      vehicle: evVehicle,
      spec: ev,
      origin: origin,
      book: await book(),
      now: today,
    );
    expect(c.units, closeTo(22, .0001));
    expect(c.amount, closeTo(484, .0001));
    expect(c.low, closeTo(264, .0001));
    expect(c.high, closeTo(770, .0001));
    expect(c.initialRate.basis, 'assumption');
  });
  test(
    'published stop prices weight consumed energy separately from purchased top-ups',
    () async {
      const rate = EnergyRate(
        amount: 18,
        low: 18,
        high: 18,
        source: 'Test',
        area: 'Site',
        day: '2026-12-20',
        url: 'https://example.test',
        basis: 'station_tariff',
      );
      final stops = [
        EnergyStop(
          station: station(rate),
          distanceKm: 50,
          arrivalRangeKm: 30,
          addRangeKm: 150,
          accessAllowanceKm: 6,
        ),
      ];
      final c = estimateTripCost(
        plan: plan(stops: stops, units: 21.2),
        vehicle: evVehicle,
        spec: ev,
        origin: origin,
        book: await book(),
        now: today,
      );
      expect(c.amount, closeTo((53 / 5 * 22 + 53 / 5 * 18) * 1.1, .0001));
      expect(c.stops.single.units, 33);
      expect(c.purchaseAmount, 594);
      expect(c.stops.single.rate.basis, 'station_tariff');
    },
  );
  test(
    'stale site tariffs use an estimate and explicit free tariffs remain zero',
    () async {
      for (final day in ['2024-01-01', '2026-12-20']) {
        final rate =
            EnergyRate.station({
              'low': 0,
              'high': 0,
              'reference_date': day,
              'source': 'Directory',
              'source_url': 'https://example.test',
            })!;
        final stops = [
          EnergyStop(
            station: station(rate),
            distanceKm: 50,
            arrivalRangeKm: 30,
            addRangeKm: 100,
            accessAllowanceKm: 6,
          ),
        ];
        final c = estimateTripCost(
          plan: plan(stops: stops),
          vehicle: evVehicle,
          spec: ev,
          origin: origin,
          book: await book(),
          now: today,
        );
        expect(
          c.stops.single.rate.basis,
          day.startsWith('2024') ? 'assumption' : 'station_tariff',
        );
        if (day.startsWith('2026')) expect(c.purchaseAmount, 0);
      }
    },
  );
  test(
    'manual override replaces automatic rates and invalid optional prices cannot break routing',
    () async {
      final c = estimateTripCost(
        plan: planTripEnergy(
          spec: petrol,
          vehicle: vehicle,
          remainingRangeKm: 400,
          routeKm: 150,
          stations: [],
        ),
        vehicle: vehicle,
        spec: petrol,
        origin: origin,
        book: await book(),
        override: 100,
        now: today,
      );
      expect(c.amount, 1000);
      expect(c.low, c.high);
      expect(c.initialRate.basis, 'manual');
      for (final bad in [double.nan, -1.0, 0.0]) {
        expect(
          () => estimateTripCost(
            plan: plan(),
            vehicle: vehicle,
            spec: petrol,
            origin: origin,
            book: EnergyPriceBook([]),
            override: bad,
          ),
          throwsFormatException,
        );
      }
      expect(EnergyRate.station({'low': 10, 'high': 5}), isNull);
      expect(EnergyRate.station({'low': double.infinity, 'high': 20}), isNull);
    },
  );
  test(
    'price download failure keeps bundled prices and sends no route or account details',
    () async {
      var calls = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            calls++;
            expect(o.path, 'energy/prices');
            expect(o.data, isNull);
            expect(o.queryParameters, isEmpty);
            expect(o.headers.containsKey('Authorization'), isFalse);
            h.reject(DioException(requestOptions: o));
          },
        ),
      );
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(ApiClient(customDio: dio)),
        ],
      );
      final sub = container.listen(energyPriceBookProvider, (_, __) {});
      final first = await container.read(energyPriceBookProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(first.rates.length, 11);
      expect(calls, 1);
      expect(
        container.read(energyPriceBookProvider).valueOrNull!.rates.length,
        11,
      );
      sub.close();
      container.dispose();
      dio.close();
    },
  );
  testWidgets(
    'planner shows trip cost with a blank price and allows an override',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'vehicles.v1.guest': jsonEncode({
          'vehicles': [vehicle.toJson()],
          'default_id': 'v',
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      final b = await tester.runAsync(book);
      final route = DrivingRoute.fromJson({
        ...navigationJson(),
        'distance_m': 150000,
      });
      await tester.binding.setSurfaceSize(const Size(430, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            garagePreferencesProvider.overrideWith((ref) async => prefs),
            vehicleCatalogueProvider.overrideWith((ref) async => [petrol]),
            energyPriceBookProvider.overrideWith((ref) => Stream.value(b!)),
          ],
          child: MaterialApp(home: TripEnergyScreen(preview: route)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Calculate stop plan'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Calculate stop plan'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('trip-cost-total')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('trip-cost-total')), findsOneWidget);
      expect(find.textContaining('No purchase is planned'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Edit price (optional)'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Edit price (optional)'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('trip-price-override')),
        '100',
      );
      await tester.scrollUntilVisible(
        find.text('Calculate stop plan'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Calculate stop plan'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('trip-cost-total')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('₹1000'), findsOneWidget);
    },
  );
}
