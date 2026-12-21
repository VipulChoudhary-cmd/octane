import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/map/map_screen.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/osm_attribution.dart';
import 'package:octane/features/stations/report_image.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_details_screen.dart';
import 'package:octane/features/stations/station_repository.dart';
import 'helpers/auth_fakes.dart';

Map<String, dynamic> imported({bool fuels = false}) => {
  'id': 'osm-fixture',
  'name': 'Unnamed fuel station (OpenStreetMap)',
  'brand': '',
  'address': '',
  'locality': '',
  'latitude': 19.03,
  'longitude': 73.01,
  'source': 'OSM',
  'verification_status': 'COMMUNITY_ADDED',
  'is_verified': false,
  'report_count': 0,
  'evidence_count': 0,
  'fuel_types': [
    if (fuels)
      {
        'id': 'diesel',
        'name': 'Diesel (Regular)',
        'category': 'CONVENTIONAL',
        'availability_status': 'UNKNOWN',
      },
  ],
};

class _Repository extends StationRepository {
  _Repository(this.data) : super(ApiClient());
  final Map<String, dynamic> data;
  @override
  Future<StationDetailsData> getDetails(String id) async =>
      StationDetailsData.fromJson(data);
  @override
  Future<HistoryPage> getHistory(
    String path, {
    String? userId,
    String? fuelId,
    int limit = 20,
    int offset = 0,
  }) async => const HistoryPage(items: [], hasMore: false);
  @override
  Future<List<StationImageEvidence>> getStationEvidence(String id) async => [];
}

Future<void> mount(
  WidgetTester tester,
  Widget child,
  Map<String, dynamic> data,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((ref) => FakeAuthController()),
        stationRepositoryProvider.overrideWithValue(_Repository(data)),
      ],
      child: MaterialApp(home: child),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('optional imported identity fields have safe display fallbacks', () {
    final station = FuelStation.fromJson(
      imported()..addAll({'name': null, 'brand': null, 'address': null}),
    );
    expect(station.name, 'Unnamed fuel station');
    expect(station.brand, isEmpty);
    expect(station.address, isEmpty);
    expect(station.fuels, isEmpty);
    expect(station.sourceLabel, 'OpenStreetMap');
    expect(station.verified, isFalse);
  });

  testWidgets(
    'imported details explain unknown offerings and disable reporting',
    (tester) async {
      await mount(
        tester,
        const StationDetailsScreen(stationId: 'osm-fixture'),
        imported(),
      );
      expect(find.text('Source: OpenStreetMap'), findsOneWidget);
      expect(find.textContaining('Unverified station'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Fuel offerings have not yet been established'),
        200,
      );
      expect(
        find.textContaining('Fuel offerings have not yet been established'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('Report availability'), 200);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Report availability'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('known OSM offerings show Unknown without report time', (
    tester,
  ) async {
    await mount(
      tester,
      const StationDetailsScreen(stationId: 'osm-fixture'),
      imported(fuels: true),
    );
    await tester.scrollUntilVisible(find.text('Diesel (Regular)'), 200);
    expect(find.text('Diesel (Regular)'), findsOneWidget);
    expect(find.text('Unknown'), findsOneWidget);
    expect(
      find.textContaining('Fuel offerings have not yet been established'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Map and Nearby shared preview supports imported stations with no fuels',
    (tester) async {
      final data = imported();
      await mount(
        tester,
        Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () => showStationDetails(
                        context,
                        FuelStation.fromJson(data),
                      ),
                  child: const Text('Open preview'),
                ),
          ),
        ),
        data,
      );
      await tester.tap(find.text('Open preview'));
      await tester.pumpAndSettle();
      expect(find.text('Source: OpenStreetMap'), findsOneWidget);
      expect(
        find.textContaining('Fuel offerings have not yet been established'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Report availability'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'database attribution stays visible and opens source/license information',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: OsmAttribution())),
      );
      expect(
        find.text('Station data: OpenStreetMap + EV directories · licences'),
        findsOneWidget,
      );
      await tester.tap(find.byType(TextButton));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('https://www.openstreetmap.org/copyright'),
        findsOneWidget,
      );
      expect(
        find.textContaining('does not provide live fuel stock'),
        findsOneWidget,
      );
    },
  );
}
