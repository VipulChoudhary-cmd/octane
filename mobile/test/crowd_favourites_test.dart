import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/crowd_level.dart';
import 'package:octane/features/stations/discovery_tools.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_contribution.dart';
import 'helpers/auth_fakes.dart';
import 'ev_charging_test.dart' show chargerJson;

Map<String, dynamic> crowdJson(
  DateTime start, {
  String? level = 'BUSY',
  DateTime? evaluated,
}) => {
  'station_id': 'station-a',
  'level': level,
  'reported_at': level == null ? null : start.toIso8601String(),
  'expires_at':
      level == null
          ? null
          : start.add(const Duration(hours: 1)).toIso8601String(),
  'evaluated_at': (evaluated ?? start).toIso8601String(),
  'report_count': level == null ? 0 : 1,
};

class CrowdGps extends LocationService {
  Completer<GpsReading>? pending;
  double accuracy = 5;
  @override
  Future<GpsReading> getCurrentLocation({Duration? timeLimit}) async =>
      pending == null
          ? GpsReading(
            latitude: 19.001,
            longitude: 73.002,
            accuracyMeters: accuracy,
            timestamp: DateTime.now(),
          )
          : pending!.future;
}

void main() {
  test(
    'crowd status expires exactly at one hour and rejects future reports',
    () {
      final start = DateTime.utc(2026, 12, 21, 10);
      final data = CrowdSnapshot.fromJson(crowdJson(start));
      expect(
        data.freshAt(start.add(const Duration(minutes: 59, seconds: 59))),
        isTrue,
      );
      expect(data.freshAt(start.add(const Duration(hours: 1))), isFalse);
      expect(data.freshAt(start.subtract(const Duration(seconds: 1))), isFalse);
      expect(
        CrowdSnapshot.fromJson(crowdJson(start, level: null)).freshAt(start),
        isFalse,
      );
      expect(crowdLabel(null), 'No recent crowd reports');
      // Device clock does not determine the displayed crowd freshness.
      expect(data.serverNow.difference(start).inSeconds, lessThan(5));
    },
  );

  test('station creation policy covers Maharashtra cities beyond Nerul', () {
    const policy = StationCreationPolicy(
      maxGpsAccuracy: 35,
      maxDistance: 150,
      south: 15.6,
      north: 22.1,
      west: 72.6,
      east: 80.95,
    );
    for (final city in [
      (21.1458, 79.0882),
      (18.5204, 73.8567),
      (16.9944, 73.3000),
    ]) {
      expect(policy.contains(city.$1, city.$2), isTrue);
    }
    final gps = GpsReading(
      latitude: 28.6,
      longitude: 77.2,
      accuracyMeters: 5,
      timestamp: DateTime.now(),
    );
    expect(policy.locationError(gps, 28.6, 77.2), contains('Maharashtra'));
  });

  testWidgets(
    'heart favourites survive restart and preserve legacy saved IDs',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'stars.guest': ['legacy-id'],
      });
      await loadPreferences();
      final station = FuelStation.fromJson(chargerJson());
      Widget app() => ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => FakeAuthController()),
        ],
        child: MaterialApp(
          home: Scaffold(body: FavouriteButton(station.id, station: station)),
        ),
      );
      await tester.pumpWidget(app());
      await tester.tap(find.byTooltip('Add favourite'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove favourite'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('stars.guest'), ['legacy-id', station.id]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(app());
      expect(find.byTooltip('Remove favourite'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove favourite'));
      await tester.pumpAndSettle();
      expect(prefs.getStringList('stars.guest'), ['legacy-id']);
    },
  );

  test(
    'favourites stay account scoped and withdrawn IDs remain hidden',
    () async {
      SharedPreferences.setMockInitialValues({
        'stars.guest': ['station-a', excludedDirectoryStationIds.first],
      });
      await loadPreferences();
      final auth = FakeAuthController();
      final container = ProviderContainer(
        overrides: [authControllerProvider.overrideWith((_) => auth)],
      );
      addTearDown(container.dispose);
      expect(container.read(favouriteStationIdsProvider), ['station-a']);
      auth.setSession(testSession('another-user'));
      expect(container.read(favouriteStationIdsProvider), isEmpty);
      auth.setSession(null);
      expect(container.read(favouriteStationIdsProvider), ['station-a']);
    },
  );

  testWidgets('saved station name remains visible when offline refresh fails', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'stars.guest': ['station-a'],
      'star-info.guest.station-a': '{"name":"Saved EV station"}',
    });
    await loadPreferences();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => FakeAuthController()),
          stationDetailsProvider('station-a').overrideWith(
            (_) => Future<StationDetailsData>.error(Exception('offline')),
          ),
        ],
        child: const MaterialApp(home: FavouritesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Saved EV station'), findsOneWidget);
    expect(find.byTooltip('Remove favourite'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'crowd panel shows a current report and explains one-hour expiry',
    (tester) async {
      final data = CrowdSnapshot.fromJson(
        crowdJson(DateTime.utc(2026, 12, 21)),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            crowdProvider('station-a').overrideWith((_) async => data),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: CrowdLevelPanel(
                station: FuelStation.fromJson(chargerJson()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Busy · just now'), findsOneWidget);
      expect(
        find.textContaining('Reports expire after 1 hour'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'crowd submission uses authenticated GPS and retries the same key',
    (tester) async {
      final auth = FakeAuthController(session: testSession());
      final gps = CrowdGps();
      final requests = <Map<String, dynamic>>[];
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(request.headers['Authorization'], 'Bearer test-token');
            requests.add(Map<String, dynamic>.from(request.data as Map));
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.receiveTimeout,
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((_) => auth),
            apiClientProvider.overrideWithValue(
              ApiClient(customDio: dio, auth: auth),
            ),
            locationServiceProvider.overrideWithValue(gps),
          ],
          child: const MaterialApp(
            home: Scaffold(body: CrowdReportSheet(stationId: 'station-a')),
          ),
        ),
      );
      await tester.tap(find.text('Moderate'));
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Submit crowd report'));
        await tester.pumpAndSettle();
      }
      expect(requests, hasLength(2));
      expect(requests[0]['level'], 'MODERATE');
      expect(requests[0]['latitude'], 19.001);
      expect(requests[1]['submission_id'], requests[0]['submission_id']);
    },
  );

  testWidgets(
    'changing accounts while GPS is pending prevents crowd submission',
    (tester) async {
      final auth = FakeAuthController(session: testSession());
      final gps = CrowdGps()..pending = Completer<GpsReading>();
      var sent = 0;
      final dio =
          Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (r, h) {
                  sent++;
                  h.resolve(Response(requestOptions: r, statusCode: 201));
                },
              ),
            );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((_) => auth),
            apiClientProvider.overrideWithValue(
              ApiClient(customDio: dio, auth: auth),
            ),
            locationServiceProvider.overrideWithValue(gps),
          ],
          child: const MaterialApp(
            home: Scaffold(body: CrowdReportSheet(stationId: 'station-a')),
          ),
        ),
      );
      await tester.tap(find.text('Submit crowd report'));
      await tester.pump();
      auth.setSession(testSession('another-user'));
      gps.pending!.complete(
        GpsReading(
          latitude: 19.001,
          longitude: 73.002,
          accuracyMeters: 5,
          timestamp: DateTime.now(),
        ),
      );
      await tester.pumpAndSettle();
      expect(sent, 0);
    },
  );

  testWidgets(
    'crowd choices stay reachable on a small screen at double text size',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              (_) => FakeAuthController(session: testSession()),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: CrowdReportSheet(stationId: 'station-a')),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Busy'));
      await tester.tap(find.text('Busy'));
      await tester.pump();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Busy'))
            .selected,
        isTrue,
      );
      await tester.ensureVisible(find.text('Submit crowd report'));
      expect(tester.takeException(), isNull);
    },
  );
}
