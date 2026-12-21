import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/map/map_screen.dart';
import 'package:octane/features/profile/contribution_history_screen.dart';
import 'package:octane/features/profile/profile_screen.dart';
import 'package:octane/features/stations/evidence_gallery.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/report_image.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_details_screen.dart';
import 'package:octane/features/stations/station_repository.dart';
import 'helpers/auth_fakes.dart';

Map<String, dynamic> stationJson() => {
  'id': 'station-a',
  'name': 'Nerul test station',
  'brand': 'Test operator',
  'address': 'Sector test',
  'locality': 'Nerul',
  'latitude': 19.03,
  'longitude': 73.01,
  'verification_status': 'COMMUNITY_ADDED',
  'is_verified': false,
  'source': 'COMMUNITY',
  'created_at': '2026-12-10T10:00:00Z',
  'updated_at': '2026-12-10T10:00:00Z',
  'evaluated_at': '2026-12-10T12:00:00Z',
  'freshness_policy': {
    'fresh_minutes': 30,
    'recent_hours': 2,
    'stale_hours': 6,
  },
  'report_count': 2,
  'evidence_count': 0,
  'fuel_types': [
    {
      'id': 'petrol',
      'name': 'Petrol',
      'category': 'CONVENTIONAL',
      'availability_status': 'LIMITED',
      'reported_at': '2026-12-10T04:00:00Z',
      'freshness': 'STALE',
    },
    {
      'id': 'cng',
      'name': 'CNG',
      'category': 'GAS',
      'availability_status': 'UNKNOWN',
    },
  ],
};

Map<String, dynamic> report(String id) => {
  'id': id,
  'station_id': 'station-a',
  'station_name': 'Nerul test station',
  'reported_at': '2026-12-10T10:00:00Z',
  'verification_status': 'POSSIBLE',
  'evidence_count': 1,
  'items': [
    {
      'fuel_type_id': 'petrol',
      'fuel_name': 'Petrol',
      'availability_status': 'LIMITED',
    },
  ],
};
Map<String, dynamic> photo() => {
  ...report('photo-a'),
  'report_id': 'report-a',
  'uploaded_at': '2026-12-10T10:01:00Z',
  'image_url': '/api/v1/images/photo-a',
};

class _Repository extends StationRepository {
  _Repository() : super(ApiClient());
  Future<StationDetailsData>? detailsFuture;
  Object? detailsError;
  Object? historyError;
  int detailsCalls = 0;
  final queries =
      <({String path, String? user, String? fuel, int offset, int limit})>[];
  HistoryPage page = const HistoryPage(items: [], hasMore: false);
  final pending = <Future<HistoryPage>>[];
  @override
  Future<StationDetailsData> getDetails(String id) async {
    detailsCalls++;
    if (detailsError != null) throw detailsError!;
    return detailsFuture ?? StationDetailsData.fromJson(stationJson());
  }

  @override
  Future<HistoryPage> getHistory(
    String path, {
    String? userId,
    String? fuelId,
    int limit = 20,
    int offset = 0,
  }) async {
    queries.add((
      path: path,
      user: userId,
      fuel: fuelId,
      offset: offset,
      limit: limit,
    ));
    if (pending.isNotEmpty) return pending.removeAt(0);
    if (historyError != null) throw historyError!;
    if (path.endsWith('/evidence') &&
        page.items.isNotEmpty &&
        !page.items.first.containsKey('image_url')) {
      return const HistoryPage(items: [], hasMore: false);
    }
    return page;
  }

  @override
  Future<List<StationImageEvidence>> getStationEvidence(String id) async => [];
}

// Profile requests are deliberately delayed in account-isolation tests.
class _Client extends ApiClient {
  Object? error;
  final pending = <String, Completer<Response<Map<String, dynamic>>>>{};
  bool delay = false;
  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    String? userId,
  }) async {
    if (error != null) throw error!;
    if (delay) {
      return await (pending.putIfAbsent(
            '$userId:$path',
            () => Completer<Response<Map<String, dynamic>>>(),
          )).future
          as Response<T>;
    }
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      data:
          (path.endsWith('/stats')
                  ? {'reports': 3, 'stations': 1, 'evidence': 2}
                  : {
                    'display_name': 'Student $userId',
                    'email': '$userId@example.test',
                  })
              as T,
    );
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  Widget child,
  _Repository repo, {
  FakeAuthController? auth,
  GoRouter? router,
  _Client? client,
  bool images = false,
}) async {
  final testImage = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAEklEQVR4nGP4z8DwHx9mGBkKAMLXf4EvceABAAAAAElFTkSuQmCC',
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(
          (ref) => auth ?? FakeAuthController(),
        ),
        stationRepositoryProvider.overrideWithValue(repo),
        if (client != null) apiClientProvider.overrideWithValue(client),
        if (images) evidenceImageProvider.overrideWithValue((_) => testImage),
      ],
      child:
          router == null
              ? MaterialApp(home: child)
              : MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pump();
  if (images) {
    final context = tester.element(find.byType(child.runtimeType).first);
    await tester.runAsync(() async {
      await precacheImage(testImage, context);
      if (context.mounted) {
        await precacheImage(
          ResizeImage.resizeIfNeeded(600, null, testImage),
          context,
        );
      }
    });
    await tester.pump();
  }
  return ProviderScope.containerOf(
    tester.element(find.byType(child.runtimeType).first),
  );
}

Future<void> _visible(
  WidgetTester tester,
  Finder finder, {
  double delta = 300,
}) async {
  for (var i = 0; i < 30 && finder.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(Scrollable).first, Offset(0, -delta));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  testWidgets(
    'details display a neutral checklist without individual unknown labels',
    (tester) async {
      final repo =
          _Repository()
            ..detailsFuture = Future.value(
              StationDetailsData.fromJson({
                ...stationJson(),
                'facilities': [
                  for (final entry
                      in {
                        'wheelchair': 'Wheelchair access',
                        'air_filling': 'Air filling',
                        'toilets': 'Toilets',
                        'accessible_toilets': 'Wheelchair-accessible toilets',
                        'drinking_water': 'Drinking water',
                        'car_wash': 'Car wash',
                        'convenience_store': 'Convenience shop',
                        'atm': 'ATM',
                      }.entries)
                    {
                      'code': entry.key,
                      'label': entry.value,
                      'details': 'Not confirmed',
                      'source': null,
                      'availability': 'UNKNOWN',
                    },
                ],
              }),
            );
      await _mount(
        tester,
        const StationDetailsScreen(stationId: 'station-a'),
        repo,
      );
      await tester.pumpAndSettle();
      expect(find.text('Facilities to check'), findsOneWidget);
      expect(find.textContaining('Not confirmed'), findsNothing);
      expect(find.text('Air filling'), findsOneWidget);
      expect(find.text('Wheelchair access'), findsOneWidget);
      expect(
        find.text('Ask the station about availability and access.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'neutral checklist remains visible and retains mapped qualifications',
    (tester) async {
      final repo = _Repository();
      await _mount(
        tester,
        const StationDetailsScreen(stationId: 'station-a'),
        repo,
      );
      await tester.pumpAndSettle();
      expect(find.text('Facilities to check'), findsOneWidget);
      repo.detailsFuture = Future.value(
        StationDetailsData.fromJson({
          ...stationJson(),
          'facilities': [
            {
              'code': 'air_filling',
              'label': 'Air filling',
              'details': 'Customers only',
            },
            {'code': 'wheelchair', 'label': 'Limited wheelchair access'},
          ],
        }),
      );
      await tester.tap(find.byTooltip('Refresh station'));
      await tester.pumpAndSettle();
      expect(find.text('Facilities to check'), findsOneWidget);
      expect(find.text('Air filling · Customers only'), findsOneWidget);
      expect(find.text('Limited wheelchair access'), findsOneWidget);
      expect(find.text('Toilets'), findsOneWidget);
      expect(find.textContaining('Mapped in OpenStreetMap'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tapping a station loads its facilities in the map sheet', (
    tester,
  ) async {
    final pending = Completer<StationDetailsData>();
    final repo = _Repository()..detailsFuture = pending.future;
    final station = FuelStation.fromJson(stationJson());
    await _mount(
      tester,
      Scaffold(
        body: Builder(
          builder:
              (context) => TextButton(
                onPressed: () => showStationDetails(context, station),
                child: const Text('Station pin'),
              ),
        ),
      ),
      repo,
    );
    await tester.tap(find.text('Station pin'));
    await tester.pumpAndSettle();
    expect(find.text('Facilities to check'), findsOneWidget);
    pending.complete(
      StationDetailsData.fromJson({
        ...stationJson(),
        'facilities': [
          {
            'code': 'air_filling',
            'label': 'Air filling',
            'details': 'Customers only',
          },
        ],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Air filling · Customers only'), findsOneWidget);
    expect(repo.detailsCalls, 1);
    expect(find.text('Wheelchair accessible'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'details refresh failures are rendered without escaping the callback',
    (tester) async {
      final repo = _Repository();
      await _mount(
        tester,
        const StationDetailsScreen(stationId: 'station-a'),
        repo,
      );
      await tester.pumpAndSettle();
      repo.detailsError = Exception('offline');
      final refresh =
          tester
              .widget<RefreshIndicator>(find.byType(RefreshIndicator))
              .onRefresh();
      await tester.pumpAndSettle();
      await refresh;
      expect(find.text('Retry station'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('profile refresh failures remain recoverable', (tester) async {
    final client = _Client();
    await _mount(
      tester,
      const ProfileScreen(),
      _Repository(),
      client: client,
      auth: FakeAuthController(session: testSession()),
    );
    await tester.pumpAndSettle();
    client.error = Exception('offline');
    final refresh =
        tester
            .widget<RefreshIndicator>(find.byType(RefreshIndicator))
            .onRefresh();
    await tester.pumpAndSettle();
    await refresh;
    expect(find.text('Retry statistics'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test(
    'repository encodes public details and JWT-owned bounded history',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1/'));
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            handler.resolve(
              Response(
                requestOptions: request,
                data:
                    request.path.endsWith('station-a')
                        ? stationJson()
                        : {'items': [], 'has_more': false},
              ),
            );
          },
        ),
      );
      final repository = StationRepository(
        ApiClient(
          customDio: dio,
          auth: FakeAuthController(session: testSession('a', 'a-token')),
        ),
      );
      await repository.getDetails('station-a');
      await repository.getHistory(
        '/users/me/reports',
        userId: 'a',
        limit: 10,
        offset: 20,
      );
      await repository.getHistory(
        '/stations/station-a/reports',
        fuelId: 'petrol',
      );
      expect(requests.first.headers.containsKey('Authorization'), false);
      expect(requests[1].headers['Authorization'], 'Bearer a-token');
      expect(requests[1].queryParameters, {'limit': 10, 'offset': 20});
      expect(requests.last.queryParameters['fuel_type_id'], 'petrol');
      expect(requests.last.headers.containsKey('Authorization'), false);
    },
  );

  for (final logout in [false, true]) {
    testWidgets(
      'private fullscreen evidence clears on ${logout ? 'logout' : 'account switch'}',
      (tester) async {
        final auth = FakeAuthController(session: testSession('a'));
        final repo =
            _Repository()..page = HistoryPage(items: [photo()], hasMore: false);
        await _mount(
          tester,
          const ContributionHistoryScreen(kind: 'evidence'),
          repo,
          auth: auth,
          images: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(EvidenceTile));
        await tester.pumpAndSettle();
        expect(find.text('Report photograph'), findsOneWidget);
        auth.setSession(logout ? null : testSession('b'));
        await tester.pumpAndSettle();
        expect(
          find.text('Account changed. Reopen your photographic history.'),
          findsOneWidget,
        );
        expect(find.byType(InteractiveViewer), findsNothing);
      },
    );
  }

  testWidgets('gallery loads another bounded page', (tester) async {
    final repo =
        _Repository()..page = HistoryPage(items: [photo()], hasMore: true);
    await _mount(
      tester,
      const StationGalleryScreen(stationId: 'station-a'),
      repo,
      images: true,
    );
    await tester.pumpAndSettle();
    repo.page = HistoryPage(
      items: [photo()..['id'] = 'photo-b'],
      hasMore: false,
    );
    await _visible(tester, find.text('Load more'));
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(repo.queries.map((q) => q.offset), [0, 1]);
    expect(repo.queries.every((q) => q.limit == 20), true);
  });

  testWidgets('contributed station keeps unverified status and opens details', (
    tester,
  ) async {
    final repo =
        _Repository()
          ..page = HistoryPage(items: [stationJson()], hasMore: false);
    final router = GoRouter(
      initialLocation: '/profile/stations',
      routes: [
        GoRoute(
          path: '/profile/stations',
          builder: (_, __) => const ContributionHistoryScreen(kind: 'stations'),
        ),
        GoRoute(
          path: '/stations/:id',
          builder:
              (_, __) =>
                  const Scaffold(body: Text('Contributed station destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await _mount(
      tester,
      const ContributionHistoryScreen(kind: 'stations'),
      repo,
      router: router,
      auth: FakeAuthController(session: testSession()),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Unverified station'), findsOneWidget);
    await tester.tap(find.text('Nerul test station'));
    await tester.pumpAndSettle();
    expect(find.text('Contributed station destination'), findsOneWidget);
  });

  testWidgets('profile errors retry and recover both profile and stats', (
    tester,
  ) async {
    final client = _Client()..error = Exception('offline');
    await _mount(
      tester,
      const ProfileScreen(),
      _Repository(),
      client: client,
      auth: FakeAuthController(session: testSession('a')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Contribution statistics could not be loaded.'),
      findsOneWidget,
    );
    client.error = null;
    await tester.tap(find.text('Retry statistics'));
    await tester.pumpAndSettle();
    expect(find.text('3\nAvailability reports'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Student a'), findsOneWidget);
  });
  test(
    'history controller ignores obsolete refresh and coalesces pagination',
    () async {
      final old = Completer<HistoryPage>();
      final newer = Completer<HistoryPage>();
      final more = Completer<HistoryPage>();
      final queue = [old.future, newer.future, more.future];
      var calls = 0;
      final controller = HistoryController((_) => queue[calls++]);
      final refresh = controller.refresh();
      newer.complete(HistoryPage(items: [report('new')], hasMore: true));
      await refresh;
      old.complete(HistoryPage(items: [report('old')], hasMore: false));
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.items.single['id'], 'new');
      final next = controller.more();
      await controller.more();
      expect(calls, 3);
      more.complete(
        HistoryPage(items: [report('new'), report('next')], hasMore: false),
      );
      await next;
      expect(controller.state.items.map((i) => i['id']), ['new', 'next']);
      controller.dispose();
    },
  );

  test('disposed history ignores completion', () async {
    final pending = Completer<HistoryPage>();
    final controller = HistoryController((_) => pending.future);
    controller.dispose();
    pending.complete(const HistoryPage(items: [], hasMore: false));
    await Future<void>.delayed(Duration.zero);
  });

  test('history retry keeps the offset and existing page', () async {
    var count = 0;
    final offsets = <int>[];
    final controller = HistoryController((offset) async {
      offsets.add(offset);
      if (count++ == 1) throw Exception('offline');
      return HistoryPage(
        items: [report(offset == 0 ? 'first' : 'second')],
        hasMore: offset == 0,
      );
    });
    await Future<void>.delayed(Duration.zero);
    await controller.more();
    expect(controller.state.items.length, 1);
    expect(controller.state.error, isNotNull);
    await controller.more();
    expect(offsets, [0, 1, 1]);
    expect(controller.state.items.length, 2);
    controller.dispose();
  });

  testWidgets('details public loading then all fuel and freshness states', (
    tester,
  ) async {
    final repo = _Repository();
    final pending = Completer<StationDetailsData>();
    repo.detailsFuture = pending.future;
    await _mount(
      tester,
      const StationDetailsScreen(stationId: 'station-a'),
      repo,
    );
    expect(find.bySemanticsLabel('Loading station'), findsOneWidget);
    pending.complete(StationDetailsData.fromJson(stationJson()));
    await tester.pumpAndSettle();
    expect(find.text('Nerul test station'), findsOneWidget);
    expect(find.textContaining('Unverified station'), findsOneWidget);
    await _visible(tester, find.text('Petrol'));
    expect(find.text('Petrol'), findsOneWidget);
    expect(find.text('Limited'), findsOneWidget);
    expect(find.textContaining('Freshness: STALE'), findsOneWidget);
    await _visible(tester, find.text('CNG'));
    expect(find.text('CNG'), findsOneWidget);
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('No availability reports'), findsOneWidget);
    expect(find.textContaining('away'), findsNothing);
    expect(repo.queries.map((q) => q.limit), containsAll([5, 3]));
  });

  for (final notFound in [false, true]) {
    testWidgets(
      'details ${notFound ? 'not found' : 'network error'} and retry',
      (tester) async {
        final repo =
            _Repository()
              ..detailsError =
                  notFound
                      ? DioException(
                        requestOptions: RequestOptions(),
                        response: Response(
                          requestOptions: RequestOptions(),
                          statusCode: 404,
                        ),
                      )
                      : Exception('offline');
        await _mount(
          tester,
          const StationDetailsScreen(stationId: 'station-a'),
          repo,
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            notFound ? 'Station not found' : 'Station could not be loaded',
          ),
          findsOneWidget,
        );
        repo.detailsError = null;
        await tester.tap(find.text('Retry station'));
        await tester.pumpAndSettle();
        expect(find.text('Nerul test station'), findsOneWidget);
      },
    );
  }

  testWidgets('details report preview filter and more use bounded queries', (
    tester,
  ) async {
    final repo =
        _Repository()
          ..page = HistoryPage(items: [report('report-a')], hasMore: true);
    await _mount(
      tester,
      const StationDetailsScreen(stationId: 'station-a'),
      repo,
    );
    await tester.pumpAndSettle();
    await _visible(tester, find.text('Historical reports (2)'));
    expect(find.textContaining('Petrol: LIMITED'), findsWidgets);
    await _visible(tester, find.text('Load more'));
    repo.page = HistoryPage(items: [report('report-b')], hasMore: false);
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(
      repo.queries.any((q) => q.offset == 1 && q.path.endsWith('/reports')),
      isTrue,
    );
    await _visible(
      tester,
      find.byType(DropdownButtonFormField<String>),
      delta: -300,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CNG').last);
    await tester.pumpAndSettle();
    expect(
      repo.queries.lastWhere((q) => q.path.endsWith('/reports')).fuel,
      'cng',
    );
  });

  testWidgets('details empty history and gallery states', (tester) async {
    await _mount(
      tester,
      const StationDetailsScreen(stationId: 'station-a'),
      _Repository(),
    );
    await tester.pumpAndSettle();
    await _visible(
      tester,
      find.text('No public availability reports for this fuel.'),
    );
    await _visible(
      tester,
      find.textContaining('No photographic evidence yet.'),
    );
  });

  testWidgets('details history error retries', (tester) async {
    final repo = _Repository()..historyError = Exception('offline');
    await _mount(
      tester,
      const StationDetailsScreen(stationId: 'station-a'),
      repo,
    );
    await tester.pumpAndSettle();
    await _visible(tester, find.text('Retry history'));
    repo.historyError = null;
    await tester.tap(find.text('Retry history').first);
    await tester.pumpAndSettle();
    expect(
      find.text('No public availability reports for this fuel.'),
      findsOneWidget,
    );
  });

  testWidgets('guest report action opens existing login route', (tester) async {
    final router = GoRouter(
      initialLocation: '/stations/station-a',
      routes: [
        GoRoute(
          path: '/stations/:id',
          builder:
              (_, __) => const StationDetailsScreen(stationId: 'station-a'),
        ),
        GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(body: Text('Login prompt')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await _mount(
      tester,
      const StationDetailsScreen(stationId: 'station-a'),
      _Repository(),
      router: router,
    );
    await tester.pumpAndSettle();
    await _visible(tester, find.text('Report availability'));
    await tester.tap(find.text('Report availability'));
    await tester.pumpAndSettle();
    expect(find.text('Login prompt'), findsOneWidget);
  });

  testWidgets('details view map reuses selected station identity', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/stations/station-a',
      routes: [
        GoRoute(
          path: '/stations/:id',
          builder:
              (_, __) => const StationDetailsScreen(stationId: 'station-a'),
        ),
        GoRoute(
          path: '/map',
          builder: (_, __) => const Scaffold(body: Text('Map destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    final container = await _mount(
      tester,
      const StationDetailsScreen(stationId: 'station-a'),
      _Repository(),
      router: router,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('View on map'));
    await tester.pumpAndSettle();
    expect(find.text('Map destination'), findsOneWidget);
    expect(container.read(selectedMapStationProvider)?.id, 'station-a');
  });

  testWidgets('map preview opens dedicated details without removing preview', (
    tester,
  ) async {
    final station = FuelStation.fromJson({...stationJson(), 'distance_m': 100});
    final router = GoRouter(
      initialLocation: '/preview',
      routes: [
        GoRoute(
          path: '/preview',
          builder:
              (context, _) => Scaffold(
                body: TextButton(
                  onPressed: () => showStationDetails(context, station),
                  child: const Text('Map marker'),
                ),
              ),
        ),
        GoRoute(
          path: '/stations/:id',
          builder:
              (_, __) => const Scaffold(body: Text('Dedicated destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((ref) => FakeAuthController()),
          stationRepositoryProvider.overrideWithValue(_Repository()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Map marker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open station details'));
    await tester.pumpAndSettle();
    expect(find.text('Dedicated destination'), findsOneWidget);
  });

  testWidgets('contribution revision refreshes details and paged histories', (
    tester,
  ) async {
    final repo = _Repository();
    final container = await _mount(
      tester,
      const StationDetailsScreen(stationId: 'station-a'),
      repo,
    );
    await tester.pumpAndSettle();
    final before = repo.queries.length;
    container.read(discoveryRevisionProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(repo.detailsCalls, 2);
    expect(repo.queries.length, before + 2);
  });

  for (final kind in ['reports', 'stations', 'evidence']) {
    testWidgets(
      'private $kind guest rejection and empty authenticated history',
      (tester) async {
        final auth = FakeAuthController();
        final repo = _Repository();
        await _mount(
          tester,
          ContributionHistoryScreen(kind: kind),
          repo,
          auth: auth,
        );
        await tester.pumpAndSettle();
        expect(find.text('Log in to view your contributions.'), findsOneWidget);
        expect(repo.queries, isEmpty);
        auth.setSession(testSession('account-a'));
        await tester.pumpAndSettle();
        expect(repo.queries.single.user, 'account-a');
        expect(
          find.text(
            kind == 'evidence'
                ? 'No photographic evidence yet.'
                : 'No contributions yet.',
          ),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('private reports paginate retry and open associated station', (
    tester,
  ) async {
    final repo =
        _Repository()
          ..page = HistoryPage(items: [report('first')], hasMore: true);
    final router = GoRouter(
      initialLocation: '/profile/reports',
      routes: [
        GoRoute(
          path: '/profile/reports',
          builder: (_, __) => const ContributionHistoryScreen(kind: 'reports'),
        ),
        GoRoute(
          path: '/stations/:id',
          builder: (_, __) => const Scaffold(body: Text('Associated station')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await _mount(
      tester,
      const ContributionHistoryScreen(kind: 'reports'),
      repo,
      auth: FakeAuthController(session: testSession()),
      router: router,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('POSSIBLE'), findsOneWidget);
    repo.historyError = Exception('offline');
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.text('Nerul test station'), findsOneWidget);
    repo.historyError = null;
    repo.page = HistoryPage(items: [report('second')], hasMore: false);
    await tester.tap(find.text('Retry history'));
    await tester.pumpAndSettle();
    expect(repo.queries.map((q) => q.offset), [0, 1, 1]);
    await tester.tap(find.text('Nerul test station').first);
    await tester.pumpAndSettle();
    expect(find.text('Associated station'), findsOneWidget);
  });

  testWidgets(
    'account change and logout hide old history and discard late result',
    (tester) async {
      final auth = FakeAuthController(session: testSession('a'));
      final old = Completer<HistoryPage>();
      final newer = Completer<HistoryPage>();
      final repo = _Repository()..pending.addAll([old.future, newer.future]);
      await _mount(
        tester,
        const ContributionHistoryScreen(kind: 'reports'),
        repo,
        auth: auth,
      );
      auth.setSession(testSession('b'));
      await tester.pump();
      newer.complete(
        HistoryPage(
          items: [report('b')..['station_name'] = 'Account B'],
          hasMore: false,
        ),
      );
      await tester.pumpAndSettle();
      old.complete(
        HistoryPage(
          items: [report('a')..['station_name'] = 'Account A'],
          hasMore: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Account B'), findsOneWidget);
      expect(find.text('Account A'), findsNothing);
      await auth.logout();
      await tester.pumpAndSettle();
      expect(find.text('Account B'), findsNothing);
      expect(find.text('Log in to view your contributions.'), findsOneWidget);
    },
  );

  testWidgets('profile statistics and histories preserve logout', (
    tester,
  ) async {
    final auth = FakeAuthController(session: testSession('a'));
    await _mount(
      tester,
      const ProfileScreen(),
      _Repository(),
      auth: auth,
      client: _Client(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Student a'), findsOneWidget);
    expect(find.text('3\nAvailability reports'), findsOneWidget);
    await _visible(tester, find.text('My photographic evidence'));
    await _visible(tester, find.text('Log out'));
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Student a'), findsNothing);
    expect(find.text('3\nAvailability reports'), findsNothing);
    expect(
      find.text('Browse stations as a guest. Log in to contribute.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'profile late responses cannot expose old identity or statistics',
    (tester) async {
      final auth = FakeAuthController(session: testSession('a'));
      final client = _Client()..delay = true;
      await _mount(
        tester,
        const ProfileScreen(),
        _Repository(),
        auth: auth,
        client: client,
      );
      auth.setSession(testSession('b'));
      await tester.pump();
      for (final entry in client.pending.entries.where(
        (e) => e.key.startsWith('b:'),
      )) {
        entry.value.complete(
          Response(
            requestOptions: RequestOptions(),
            data:
                entry.key.endsWith('/stats')
                    ? {'reports': 0, 'stations': 0, 'evidence': 0}
                    : {
                      'display_name': 'New account',
                      'email': 'b@test.invalid',
                    },
          ),
        );
      }
      await tester.pumpAndSettle();
      for (final entry in client.pending.entries.where(
        (e) => e.key.startsWith('a:'),
      )) {
        entry.value.complete(
          Response(
            requestOptions: RequestOptions(),
            data:
                entry.key.endsWith('/stats')
                    ? {'reports': 999, 'stations': 999, 'evidence': 999}
                    : {'display_name': 'Old account'},
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('New account'), findsOneWidget);
      expect(find.text('Old account'), findsNothing);
      expect(find.text('999\nAvailability reports'), findsNothing);
      expect(find.text('0\nAvailability reports'), findsOneWidget);
    },
  );

  testWidgets('gallery loading error retry empty and pagination', (
    tester,
  ) async {
    final pending = Completer<HistoryPage>();
    final repo = _Repository()..pending.add(pending.future);
    await _mount(
      tester,
      const StationGalleryScreen(stationId: 'station-a'),
      repo,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.text('Retry history'), findsOneWidget);
    await tester.tap(find.text('Retry history'));
    await tester.pumpAndSettle();
    expect(find.text('No photographic evidence yet.'), findsOneWidget);
  });

  testWidgets('gallery image double opens fullscreen pinch viewer', (
    tester,
  ) async {
    final repo =
        _Repository()..page = HistoryPage(items: [photo()], hasMore: false);
    await _mount(
      tester,
      const StationGalleryScreen(stationId: 'station-a'),
      repo,
      images: true,
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Image could not load'), findsNothing);
    await tester.tap(find.byType(EvidenceTile));
    await tester.pumpAndSettle();
    expect(find.text('Report photograph'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.textContaining('POSSIBLE'), findsWidgets);
  });

  testWidgets('broken evidence image exposes retry', (tester) async {
    await _mount(
      tester,
      const Scaffold(
        body: SizedBox(
          height: 200,
          child: EvidenceImage(path: '/invalid-image'),
        ),
      ),
      _Repository(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Image could not load'), findsOneWidget);
    await tester.tap(find.text('Retry image'));
    await tester.pumpAndSettle();
    expect(find.text('Retry image'), findsOneWidget);
  });
}
