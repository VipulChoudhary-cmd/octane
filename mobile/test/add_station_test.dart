import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/add_station_screen.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_contribution.dart';
import 'package:octane/features/stations/station_location_picker.dart';
import 'package:octane/features/stations/station_repository.dart';
import 'package:octane/features/stations/station_verification_label.dart';
import 'helpers/auth_fakes.dart';

const _catalog = FuelCatalog(
  fuels: [
    CatalogFuel(id: 'fuel-a', name: 'Catalog product A', category: 'GAS'),
    CatalogFuel(id: 'fuel-b', name: 'Catalog product B', category: 'ELECTRIC'),
  ],
  policy: StationCreationPolicy(
    maxGpsAccuracy: 35,
    maxDistance: 150,
    south: 19.015,
    north: 19.055,
    west: 72.995,
    east: 73.035,
  ),
);

const _created = FuelStation(
  id: 'created',
  name: 'New station',
  brand: 'Operator',
  latitude: 19.04,
  longitude: 73.025,
  distanceMeters: 0,
  verificationStatus: 'COMMUNITY_ADDED',
  isVerified: false,
  source: 'COMMUNITY',
  fuels: [],
);

const _candidate = DuplicateCandidate(
  id: 'existing',
  name: 'Nearby existing station',
  brand: 'Existing operator',
  address: 'Existing Nerul address',
  latitude: 19.04,
  longitude: 73.0254,
  distance: 42,
  blocksCreation: false,
  strength: 'POSSIBLE',
  verificationStatus: 'COMMUNITY_ADDED',
);

class _Repository extends StationRepository {
  _Repository() : super(ApiClient());
  Future<FuelCatalog>? catalogFuture;
  Future<List<DuplicateCandidate>>? duplicateFuture;
  Future<FuelStation>? createFuture;
  List<DuplicateCandidate> candidates = [];
  Object? createError;
  int catalogCalls = 0, duplicateCalls = 0, createCalls = 0;
  StationContribution? contribution;
  String? userId;
  final keys = <String?>[];
  final sentPayloads = <Map<String, dynamic>>[];
  @override
  Future<FuelCatalog> getFuelCatalog() {
    catalogCalls++;
    return catalogFuture ?? Future.value(_catalog);
  }

  @override
  Future<List<DuplicateCandidate>> checkDuplicates({
    required double latitude,
    required double longitude,
    required String name,
    required String brand,
  }) {
    duplicateCalls++;
    return duplicateFuture ?? Future.value(candidates);
  }

  @override
  Future<FuelStation> createStation({
    required String userId,
    required StationContribution contribution,
    String? idempotencyKey,
  }) async {
    createCalls++;
    keys.add(idempotencyKey);
    sentPayloads.add(contribution.toJson());
    this.contribution = contribution;
    this.userId = userId;
    if (createError != null) throw createError!;
    return createFuture ?? Future.value(_created);
  }
}

class _Location extends LocationService {
  double accuracy = 5;
  Object? error;
  @override
  Future<GpsReading> getCurrentLocation({Duration? timeLimit}) async {
    if (error != null) throw error!;
    return GpsReading(
      latitude: 19.04,
      longitude: 73.025,
      accuracyMeters: accuracy,
      timestamp: DateTime.now(),
    );
  }
}

Future<void> _mount(
  WidgetTester tester,
  _Repository repository, {
  FakeAuthController? auth,
  _Location? location,
  ValueChanged<FuelStation>? onCreated,
}) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(
          (ref) => auth ?? FakeAuthController(session: testSession()),
        ),
        stationRepositoryProvider.overrideWithValue(repository),
        locationServiceProvider.overrideWithValue(location ?? _Location()),
        stationLocationMapBuilderProvider.overrideWithValue(
          (point, select) => SizedBox(
            height: 40,
            child: TextButton(
              onPressed: () => select(const LatLng(19.041, 73.026)),
              child: const Text('Select map point'),
            ),
          ),
        ),
      ],
      child: MaterialApp(
        home: AddStationScreen(onCreated: onCreated ?? (_) {}),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<void> _fill(WidgetTester tester) async {
  await tester.pumpAndSettle();
  for (final entry
      in {
        'Station name': 'New station',
        'Brand / operator': 'Operator',
        'Address / locality': 'Nerul sector test',
      }.entries) {
    final field = find.widgetWithText(TextFormField, entry.key);
    await tester.ensureVisible(field);
    await tester.enterText(field, entry.value);
  }
  await _tap(tester, 'Catalog product A');
}

void main() {
  testWidgets(
    'unchanged station retry recovers the intent with the same key and GPS',
    (tester) async {
      final repository =
          _Repository()
            ..createError = DioException(
              requestOptions: RequestOptions(path: '/stations'),
              type: DioExceptionType.receiveTimeout,
            );
      await _mount(tester, repository);
      await _fill(tester);
      await _tap(tester, 'Review station');
      await _tap(tester, 'Create unverified station');
      repository.createError = null;
      await _tap(tester, 'Create unverified station');
      expect(repository.createCalls, 2);
      expect(repository.keys[1], repository.keys[0]);
      expect(repository.keys[0], isNotNull);
      expect(repository.sentPayloads[1], repository.sentPayloads[0]);
    },
  );

  testWidgets(
    'station input change after uncertain outcome creates a new intent',
    (tester) async {
      final repository =
          _Repository()
            ..createError = DioException(
              requestOptions: RequestOptions(path: '/stations'),
              type: DioExceptionType.receiveTimeout,
            );
      await _mount(tester, repository);
      await _fill(tester);
      await _tap(tester, 'Review station');
      await _tap(tester, 'Create unverified station');
      final address = find.widgetWithText(TextFormField, 'Address / locality');
      await tester.ensureVisible(address);
      await tester.enterText(address, 'Corrected Nerul address');
      await tester.pumpAndSettle();
      await _tap(tester, 'Review station');
      await _tap(tester, 'Create unverified station');
      expect(repository.keys[1], isNot(repository.keys[0]));
    },
  );

  testWidgets(
    'server duplicate conflict refreshes candidates before another submission',
    (tester) async {
      final options = RequestOptions(path: '/stations');
      final repository =
          _Repository()
            ..createError = DioException(
              requestOptions: options,
              response: Response(
                requestOptions: options,
                statusCode: 409,
                data: {
                  'detail': {
                    'code': 'STATION_DUPLICATE_REVIEW',
                    'candidates': [
                      {
                        'id': 'new-candidate',
                        'name': 'Newly discovered station',
                        'brand': 'Another operator',
                        'address': 'Nearby Nerul',
                        'latitude': 19.04,
                        'longitude': 73.0254,
                        'distance_m': 42,
                        'blocks_creation': false,
                        'strength': 'POSSIBLE',
                        'verification_status': 'COMMUNITY_ADDED',
                      },
                    ],
                  },
                },
              ),
            );
      await _mount(tester, repository);
      await _fill(tester);
      await _tap(tester, 'Review station');
      await _tap(tester, 'Create unverified station');
      expect(find.text('Newly discovered station'), findsOneWidget);
      expect(find.textContaining('Nearby stations changed'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Create unverified station'),
            )
            .onPressed,
        isNull,
      );
      expect(repository.createCalls, 1);
    },
  );

  testWidgets(
    'expired-session response asks user to log in without replaying creation',
    (tester) async {
      final options = RequestOptions(path: '/stations');
      final repository =
          _Repository()
            ..createError = DioException(
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: 401),
            );
      await _mount(tester, repository);
      await _fill(tester);
      await _tap(tester, 'Review station');
      await _tap(tester, 'Create unverified station');
      expect(
        find.text('Your session expired. Please log in again.'),
        findsOneWidget,
      );
      expect(repository.createCalls, 1);
    },
  );

  testWidgets(
    'late success for an earlier account cannot complete the current contribution',
    (tester) async {
      final auth = FakeAuthController(session: testSession());
      final pending = Completer<FuelStation>();
      final repository = _Repository()..createFuture = pending.future;
      var successes = 0;
      await _mount(
        tester,
        repository,
        auth: auth,
        onCreated: (_) => successes++,
      );
      await _fill(tester);
      await _tap(tester, 'Review station');
      await tester.tap(find.text('Create unverified station'));
      await tester.pump();
      await tester.pump();
      expect(repository.createCalls, 1);
      auth.setSession(testSession('different-account'));
      await tester.pumpAndSettle();
      pending.complete(_created);
      await tester.pumpAndSettle();
      expect(successes, 0);
      expect(find.textContaining('Station added as unverified.'), findsNothing);
    },
  );

  testWidgets(
    'guest sees login/register prompt without location or catalog calls',
    (tester) async {
      final repository = _Repository();
      await _mount(
        tester,
        repository,
        auth: FakeAuthController(),
        location: _Location()..error = StateError('must not acquire'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Log in'), findsOneWidget);
      expect(find.text('Register'), findsOneWidget);
      expect(find.textContaining('browse the map as a guest'), findsOneWidget);
      expect(repository.catalogCalls, 0);
    },
  );

  testWidgets(
    'fuel catalog loads dynamically with loading and failure states',
    (tester) async {
      final pending = Completer<FuelCatalog>();
      final repository = _Repository()..catalogFuture = pending.future;
      await _mount(tester, repository);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      pending.completeError(Exception('network'));
      await tester.pumpAndSettle();
      expect(find.text('Could not load supported fuels.'), findsOneWidget);
      repository.catalogFuture = null;
      await _tap(tester, 'Retry fuel catalog');
      expect(find.text('Catalog product A'), findsOneWidget);
      expect(find.text('Catalog product B'), findsOneWidget);
      expect(repository.catalogCalls, 2);
    },
  );

  testWidgets(
    'form rejects missing station information and empty fuel selection',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, repository);
      await tester.pumpAndSettle();
      await _tap(tester, 'Review station');
      expect(find.textContaining('Enter Station name'), findsOneWidget);
      expect(
        find.text('Select at least one supported fuel type.'),
        findsOneWidget,
      );
      expect(repository.duplicateCalls, 0);
      await _fill(tester);
      await _tap(tester, 'Catalog product A');
      await _tap(tester, 'Review station');
      expect(repository.duplicateCalls, 0);
    },
  );

  testWidgets('poor GPS accuracy blocks review and can recover', (
    tester,
  ) async {
    final repository = _Repository();
    final location = _Location()..accuracy = 36;
    await _mount(tester, repository, location: location);
    await _fill(tester);
    await _tap(tester, 'Review station');
    expect(
      find.textContaining('GPS accuracy must be 35 m or better.'),
      findsWidgets,
    );
    expect(repository.duplicateCalls, 0);
    location.accuracy = 8;
    await _tap(tester, 'Review station');
    expect(find.text('No nearby duplicate candidates found.'), findsOneWidget);
  });

  testWidgets('denied location permission gives recovery guidance', (
    tester,
  ) async {
    final repository = _Repository();
    final location =
        _Location()
          ..error = Exception('Location permissions are permanently denied');
    await _mount(tester, repository, location: location);
    await tester.pumpAndSettle();
    expect(find.textContaining('Open device settings'), findsOneWidget);
    location.error = null;
    await _tap(tester, 'Refresh GPS');
    expect(find.textContaining('GPS accuracy: ±5.0 m'), findsOneWidget);
  });

  testWidgets(
    'map selection invalidates duplicate review and recenter restores GPS point',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, repository);
      await _fill(tester);
      await _tap(tester, 'Review station');
      await _tap(tester, 'Select map point');
      expect(find.text('Create unverified station'), findsNothing);
      expect(
        find.text('Selected station: 19.041000, 73.026000'),
        findsOneWidget,
      );
      await _tap(tester, 'Recenter on me');
      expect(
        find.text('Selected station: 19.040000, 73.025000'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'duplicate candidates require explicit distinct confirmation and inspection',
    (tester) async {
      final repository = _Repository()..candidates = [_candidate];
      await _mount(tester, repository);
      await _fill(tester);
      await _tap(tester, 'Review station');
      expect(find.textContaining('about 42 m'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Create unverified station'),
            )
            .onPressed,
        isNull,
      );
      await _tap(tester, 'Nearby existing station');
      expect(find.textContaining('Existing Nerul address'), findsOneWidget);
      await _tap(tester, 'Close');
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      await _tap(tester, 'Create unverified station');
      expect(repository.contribution!.confirmedDistinctIds, ['existing']);
    },
  );

  testWidgets('obvious duplicate cannot be confirmed or submitted', (
    tester,
  ) async {
    final repository =
        _Repository()
          ..candidates = [
            const DuplicateCandidate(
              id: 'same',
              name: 'New station',
              brand: 'Operator',
              address: 'Nerul',
              latitude: 19.04,
              longitude: 73.025,
              distance: 2,
              blocksCreation: true,
              strength: 'STRONG',
              verificationStatus: 'VERIFIED',
            ),
          ];
    await _mount(tester, repository);
    await _fill(tester);
    await _tap(tester, 'Review station');
    expect(find.textContaining('Adding it again is blocked'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Create unverified station'),
          )
          .onPressed,
      isNull,
    );
    expect(repository.createCalls, 0);
  });

  testWidgets(
    'multiple fuels submit once and success explains unverified state',
    (tester) async {
      final pending = Completer<FuelStation>();
      final repository = _Repository()..createFuture = pending.future;
      FuelStation? result;
      await _mount(
        tester,
        repository,
        onCreated: (station) => result = station,
      );
      await _fill(tester);
      await _tap(tester, 'Catalog product B');
      await _tap(tester, 'Review station');
      await tester.tap(find.text('Create unverified station'));
      await tester.pump();
      await tester.pump();
      expect(repository.createCalls, 1);
      expect(repository.contribution!.fuelIds, ['fuel-a', 'fuel-b']);
      expect(repository.userId, 'test-user');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Submitting…'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Submitting…'));
      await tester.pump();
      expect(repository.createCalls, 1);
      pending.complete(_created);
      await tester.pumpAndSettle();
      expect(result, _created);
      expect(
        find.textContaining('Station added as unverified.'),
        findsOneWidget,
      );
      expect(repository.createCalls, 1);
    },
  );

  testWidgets('API validation failure preserves form values for correction', (
    tester,
  ) async {
    final options = RequestOptions(path: '/stations');
    final repository =
        _Repository()
          ..createError = DioException(
            requestOptions: options,
            response: Response(
              requestOptions: options,
              statusCode: 422,
              data: {
                'detail':
                    'Station is outside the supported Nerul development boundary',
              },
            ),
          );
    await _mount(tester, repository);
    await _fill(tester);
    await _tap(tester, 'Review station');
    await _tap(tester, 'Create unverified station');
    expect(
      find.text('Station is outside the supported Nerul development boundary'),
      findsOneWidget,
    );
    expect(find.text('New station'), findsOneWidget);
    expect(find.text('Review station'), findsOneWidget);
    expect(repository.createCalls, 1);
  });

  testWidgets(
    'ambiguous network failure does not retry creation automatically',
    (tester) async {
      final repository =
          _Repository()
            ..createError = DioException(
              requestOptions: RequestOptions(path: '/stations'),
              type: DioExceptionType.receiveTimeout,
            );
      await _mount(tester, repository);
      await _fill(tester);
      await _tap(tester, 'Review station');
      await _tap(tester, 'Create unverified station');
      expect(
        find.textContaining('submission outcome is uncertain'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 10));
      expect(repository.createCalls, 1);
    },
  );

  testWidgets('account change discards stale duplicate work and form data', (
    tester,
  ) async {
    final auth = FakeAuthController(session: testSession());
    final pending = Completer<List<DuplicateCandidate>>();
    final repository = _Repository()..duplicateFuture = pending.future;
    await _mount(tester, repository, auth: auth);
    await _fill(tester);
    await tester.tap(find.text('Review station'));
    await tester.pump();
    await tester.pump();
    auth.setSession(testSession('another-account'));
    await tester.pumpAndSettle();
    pending.complete([_candidate]);
    await tester.pumpAndSettle();
    expect(find.text('Nearby existing station'), findsNothing);
    expect(find.text('New station'), findsNothing);
    expect(repository.createCalls, 0);
  });

  testWidgets('unverified label and unknown availability remain explicit', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: StationVerificationLabel(station: _created)),
    );
    expect(find.textContaining('Unverified station'), findsOneWidget);
    expect(_created.verified, isFalse);
    expect(fuelAvailabilityFromJson('UNKNOWN'), FuelAvailability.unknown);
    expect(fuelAvailabilityFromJson(null), FuelAvailability.unknown);
  });

  test('policy rejects invalid accuracy and out-of-scope locations', () {
    for (final accuracy in [0.0, -1.0, 36.0, double.nan]) {
      final gps = GpsReading(
        latitude: 19.04,
        longitude: 73.025,
        accuracyMeters: accuracy,
        timestamp: DateTime.now(),
      );
      expect(_catalog.policy.locationError(gps, 19.04, 73.025), isNotNull);
    }
    final gps = GpsReading(
      latitude: 19.04,
      longitude: 73.025,
      accuracyMeters: 5,
      timestamp: DateTime.now(),
    );
    expect(
      _catalog.policy.locationError(gps, 19.1, 73.025),
      contains('Maharashtra'),
    );
  });

  test(
    'station repository sends offered fuel IDs and confirmations without client ownership fields',
    () async {
      final auth = FakeAuthController(session: testSession());
      final dio = Dio();
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 201,
                data: {
                  'id': 'new-id',
                  'name': 'Name',
                  'brand': 'Brand',
                  'latitude': 19.04,
                  'longitude': 73.025,
                  'distance_m': 0,
                  'verification_status': 'COMMUNITY_ADDED',
                  'is_verified': false,
                  'source': 'COMMUNITY',
                  'fuel_types': <dynamic>[],
                },
              ),
            );
          },
        ),
      );
      final repository = StationRepository(
        ApiClient(customDio: dio, auth: auth),
      );
      final station = await repository.createStation(
        userId: 'test-user',
        idempotencyKey: '12345678-1234-4234-8234-123456789abc',
        contribution: StationContribution(
          name: 'Name',
          brand: 'Brand',
          address: 'Nerul',
          latitude: 19.04,
          longitude: 73.025,
          gps: GpsReading(
            latitude: 19.04,
            longitude: 73.025,
            accuracyMeters: 5,
            timestamp: DateTime.now(),
          ),
          fuelIds: ['a', 'b'],
          confirmedDistinctIds: ['c'],
        ),
      );
      expect(requests.single.path, 'stations');
      expect(requests.single.headers['Authorization'], 'Bearer test-token');
      expect(
        requests.single.headers['Idempotency-Key'],
        '12345678-1234-4234-8234-123456789abc',
      );
      expect(requests.single.data['fuel_type_ids'], ['a', 'b']);
      expect(requests.single.data['confirmed_distinct_station_ids'], ['c']);
      expect((requests.single.data as Map).containsKey('user_id'), isFalse);
      expect(
        (requests.single.data as Map).containsKey('verification_status'),
        isFalse,
      );
      expect(station.verificationLabel, 'Unverified station');
      auth.dispose();
      dio.close();
    },
  );
}
