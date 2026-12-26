import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/admin/operations.dart';
import 'package:octane/features/stations/community_details.dart';
import 'package:octane/features/stations/evidence_image_picker.dart';
import 'package:octane/features/stations/evidence_image_validator.dart';
import 'package:octane/features/stations/add_station_screen.dart';
import 'package:octane/features/stations/station_contribution.dart';
import 'package:octane/features/stations/station.dart';
import 'helpers/auth_fakes.dart';

const station = FuelStation(
  id: 'station',
  name: 'Test station with no mapped fuels',
  brand: '',
  latitude: 19,
  longitude: 73,
  distanceMeters: 0,
  verificationStatus: 'UNVERIFIED',
  fuels: [],
);
const catalog = FuelCatalog(
  fuels: [CatalogFuel(id: 'petrol', name: 'Petrol', category: 'PETROL')],
  policy: StationCreationPolicy(
    maxGpsAccuracy: 35,
    maxDistance: 150,
    south: 15.6,
    north: 22.1,
    west: 72.6,
    east: 80.95,
  ),
);

class Picker implements EvidenceImagePicker {
  Picker(this.photo);
  final XFile photo;
  @override
  Future<XFile?> takePhoto() async => photo;
  @override
  Future<XFile?> choosePhoto() async => photo;
}

class Gps extends LocationService {
  int calls = 0;
  @override
  Future<GpsReading> getCurrentLocation({Duration? timeLimit}) async {
    calls++;
    return GpsReading(
      latitude: 19,
      longitude: 73,
      accuracyMeters: 5,
      timestamp: DateTime.now(),
    );
  }
}

class ValidPhoto extends EvidenceImageValidator {
  @override
  Future<String?> validate(XFile image) async => null;
}

void main() {
  for (final charging in [false, true]) {
    testWidgets(
      '${charging ? 'charging' : 'fuel'} publishes with photo and retains submission on retry',
      (tester) async {
        final dir =
            (await tester.runAsync(
              () => Directory.systemTemp.createTemp('octane-community-'),
            ))!;
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/photo.jpg');
        await tester.runAsync(
          () => file.writeAsBytes([0xff, 0xd8, 0xff, 0x00]),
        );
        final auth = FakeAuthController(session: testSession()), gps = Gps();
        final attempts = <Map<String, dynamic>>[];
        final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'));
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (o, h) {
              expect(o.path, 'stations/station/community-details');
              expect(o.headers['Authorization'], 'Bearer test-token');
              final body = o.data as FormData;
              expect(body.files.single.key, 'image_file');
              attempts.add(
                jsonDecode(body.fields.single.value) as Map<String, dynamic>,
              );
              h.reject(
                DioException(
                  requestOptions: o,
                  type: DioExceptionType.receiveTimeout,
                ),
              );
            },
          ),
        );
        addTearDown(() => dio.close());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith((ref) => auth),
              apiClientProvider.overrideWithValue(
                ApiClient(customDio: dio, auth: auth),
              ),
              adminProvider.overrideWithValue(false),
              fuelCatalogProvider.overrideWith((ref) async => catalog),
              communityOptionsProvider.overrideWith(
                (ref) async => {
                  'connectors': [
                    {'code': 'type2_combo', 'label': 'CCS2'},
                  ],
                },
              ),
              evidenceImagePickerProvider.overrideWithValue(
                Picker(XFile(file.path)),
              ),
              evidenceImageValidatorProvider.overrideWithValue(ValidPhoto()),
              locationServiceProvider.overrideWithValue(gps),
            ],
            child: const MaterialApp(
              home: CommunityDetailForm(station: station),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (charging) {
          await tester.tap(find.text('Charging'));
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find.byKey(Key(charging ? 'community-connector' : 'community-fuel')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(charging ? 'CCS2' : 'Petrol').last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Publish as Community reported'));
        await tester.tap(find.text('Publish as Community reported'));
        await tester.pumpAndSettle();
        expect(attempts, isEmpty);
        expect(
          find.text('Select a fuel or connector and attach a photo.'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Choose photo'));
        await tester.runAsync(() async {
          await tester.tap(find.text('Choose photo'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();
        expect(find.text('Photo attached'), findsOneWidget);
        for (var i = 0; i < 2; i++) {
          await tester.scrollUntilVisible(
            find.text('Publish as Community reported'),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.runAsync(() async {
            await tester.tap(find.text('Publish as Community reported'));
            for (var retry = 0; retry < 200 && attempts.length <= i; retry++) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
            }
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
          await tester.pumpAndSettle();
        }
        expect(attempts.length, 2);
        expect(attempts[0], attempts[1]);
        expect(gps.calls, 1);
        expect(attempts.singleOrNull, isNull);
        expect(
          attempts.first[charging ? 'connector_code' : 'fuel_type_id'],
          charging ? 'type2_combo' : 'petrol',
        );
        auth.setSession(testSession('another-user'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Publish as Community reported'));
        await tester.pumpAndSettle();
        expect(attempts.length, 2);
      },
    );
  }
  testWidgets(
    'empty catalogue station exposes the community contribution button',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((ref) => FakeAuthController()),
            adminProvider.overrideWithValue(false),
            communityDetailsProvider((
              'station',
              0,
            )).overrideWith((ref) async => {'items': [], 'has_more': false}),
          ],
          child: const MaterialApp(
            home: Scaffold(body: CommunityDetailsPanel(station: station)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Add fuel / charging details + photo'), findsOneWidget);
      expect(find.text('No community photos or details yet.'), findsOneWidget);
    },
  );
}
