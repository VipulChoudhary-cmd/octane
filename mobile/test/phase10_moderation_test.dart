import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/admin/admin_screen.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/profile/profile_screen.dart';
import 'package:octane/features/profile/pending_uploads_screen.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';
import 'package:octane/features/stations/photo_queue_controller.dart';
import 'package:octane/features/stations/add_station_screen.dart';
import 'package:octane/features/stations/fuel_suggestion.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_contribution.dart';
import 'helpers/auth_fakes.dart';
import 'helpers/photo_fakes.dart';

const station = FuelStation(
  id: 'station',
  name: 'Reviewed station',
  brand: 'Operator',
  latitude: 19.03,
  longitude: 73.01,
  distanceMeters: 0,
  verificationStatus: 'COMMUNITY_ADDED',
  fuels: [
    StationFuel(
      id: 'petrol',
      name: 'Petrol',
      category: 'GAS',
      availability: FuelAvailability.unknown,
    ),
  ],
);
const catalog = FuelCatalog(
  fuels: [
    CatalogFuel(id: 'petrol', name: 'Petrol', category: 'GAS'),
    CatalogFuel(id: 'cng', name: 'CNG', category: 'GAS'),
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

class ReviewApi {
  final requests = <RequestOptions>[];
  String level = 'critical';
  String deletion = 'DELETED';
  String role = 'ADMIN';
  int? failure;
  final items = <String, List<Map<String, dynamic>>>{
    'stations': [
      {
        'id': 'station',
        'name': 'Reviewed station',
        'brand': 'Operator',
        'address': 'Nerul',
        'source': 'OSM',
        'is_verified': false,
        'verification_status': 'COMMUNITY_ADDED',
        'provenance': [],
      },
    ],
    'fuel-suggestions': [
      {
        'id': 'suggestion',
        'station_name': 'Reviewed station',
        'fuel_name': 'CNG',
        'state': 'PENDING',
      },
    ],
    'reports': [
      {
        'id': 'report',
        'station_name': 'Reviewed station',
        'items': [],
        'moderation_state': 'VISIBLE',
        'verification_status': 'VERIFIED',
      },
    ],
    'evidence': [
      {
        'id': 'image',
        'file_size_bytes': 950,
        'report_id': 'report',
        'station_name': 'Reviewed station',
        'moderation_state': 'HIDDEN',
        'report_moderation_state': 'VISIBLE',
      },
    ],
    'audit': [],
  };
  ApiClient client(FakeAuthController auth) {
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          if (failure != null) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(
                  requestOptions: options,
                  statusCode: failure,
                ),
                type: DioExceptionType.badResponse,
              ),
            );
            return;
          }
          dynamic data;
          if (options.method != 'GET') {
            data = {
              'id': 'action-result',
              'state': options.path.endsWith('/delete') ? deletion : 'PENDING',
            };
          } else if (options.path.endsWith('/storage')) {
            data = {
              'percent': 95,
              'level': level,
              'capacity': 1000,
              'bytes': 950,
              'checked_at': '2026-12-12T12:00:00Z',
            };
          } else if (options.path.endsWith('/fuels')) {
            data = {
              'items': [
                {
                  'id': 'petrol',
                  'name': 'Petrol',
                  'active': true,
                  'catalog_active': true,
                },
              ],
              'has_more': false,
            };
          } else if (options.path.endsWith('fuel-suggestions/me')) {
            data = {'items': <Map<String, dynamic>>[], 'has_more': false};
          } else {
            data = {
              'items': items[options.path.split('/').last] ?? [],
              'has_more': false,
            };
          }
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: data),
          );
        },
      ),
    );
    return ApiClient(customDio: dio, auth: auth);
  }
}

Future<void> mount(
  WidgetTester tester,
  Widget screen,
  ReviewApi api, {
  bool guest = false,
}) async {
  final auth = FakeAuthController(session: guest ? null : testSession());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((ref) => auth),
        pendingPhotoStoreProvider.overrideWithValue(MemoryPhotoStore()),
        apiClientProvider.overrideWithValue(api.client(auth)),
        currentProfileProvider.overrideWith(
          (ref) async => {
            'role': api.role,
            'display_name': 'Student',
            'email': 'student@tests.invalid',
          },
        ),
        contributionStatsProvider.overrideWith(
          (ref) async => {'reports': 0, 'stations': 0, 'evidence': 0},
        ),
        fuelCatalogProvider.overrideWith((ref) async => catalog),
      ],
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> selectKind(WidgetTester tester, String name) async {
  await tester.tap(find.byType(DropdownButton<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

Future<void> confirm(WidgetTester tester) async {
  await tester.enterText(
    find.byType(TextFormField),
    'Reviewed accurate station information',
  );
  await tester.tap(find.text('Confirm'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'guest missing-fuel action prompts login without sending a suggestion',
    (tester) async {
      final auth = FakeAuthController();
      final router = GoRouter(
        initialLocation: '/station',
        routes: [
          GoRoute(
            path: '/station',
            builder:
                (_, __) =>
                    const Scaffold(body: FuelSuggestionPanel(station: station)),
          ),
          GoRoute(
            path: '/login',
            builder:
                (_, __) =>
                    const Scaffold(body: Text('Sign in to suggest a fuel')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authControllerProvider.overrideWith((ref) => auth)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suggest a missing fuel offering'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to suggest a fuel'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    },
  );

  testWidgets(
    'pending uploads restore status and confirm discard without changing the report',
    (tester) async {
      final auth = FakeAuthController(session: testSession());
      final store = MemoryPhotoStore();
      await store.enqueue(
        PendingEvidenceUpload(
          reportId: 'saved-report',
          stationId: 'station',
          image: XFile('missing-preview.png'),
          userId: 'test-user',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((ref) => auth),
            pendingPhotoStoreProvider.overrideWithValue(store),
          ],
          child: const MaterialApp(home: PendingUploadsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Report saved-report'), findsOneWidget);
      expect(find.textContaining('PENDING · Attempts 0'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('report and any photo already accepted'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
      await tester.pumpAndSettle();
      expect(store.items, isEmpty);
      expect(find.textContaining('No pending photographs'), findsOneWidget);
    },
  );

  testWidgets('guest pending-upload screen hides previous account details', (
    tester,
  ) async {
    final store = MemoryPhotoStore();
    await store.enqueue(
      PendingEvidenceUpload(
        reportId: 'private-report',
        stationId: 'station',
        image: XFile('private.png'),
        userId: 'another-account',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((ref) => FakeAuthController()),
          pendingPhotoStoreProvider.overrideWithValue(store),
        ],
        child: const MaterialApp(home: PendingUploadsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Log in to view'), findsOneWidget);
    expect(find.textContaining('private-report'), findsNothing);
  });

  for (final role in ['USER', 'ADMIN']) {
    testWidgets('Profile administrator entry follows backend role $role', (
      tester,
    ) async {
      await mount(tester, const ProfileScreen(), ReviewApi()..role = role);
      expect(
        find.text('Administrator review'),
        role == 'ADMIN' ? findsOneWidget : findsNothing,
      );
    });
  }
  testWidgets('ordinary user cannot open direct administrator screen', (
    tester,
  ) async {
    final api = ReviewApi()..role = 'USER';
    await mount(tester, const AdminScreen(), api);
    expect(find.text('Administrator access required.'), findsOneWidget);
    expect(api.requests, isEmpty);
  });
  testWidgets(
    'station verification confirms reason and refreshes after success',
    (tester) async {
      final api = ReviewApi();
      await mount(tester, const AdminScreen(), api);
      expect(find.textContaining('OpenStreetMap · Unverified'), findsOneWidget);
      await tester.tap(find.text('Verify station'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Enter at least 5 characters.'), findsOneWidget);
      expect(api.requests.where((r) => r.method == 'POST'), isEmpty);
      await confirm(tester);
      final mutation = api.requests.singleWhere((r) => r.method == 'POST');
      expect(mutation.path, 'admin/stations/station/verification/verify');
      expect(mutation.data['reason'], 'Reviewed accurate station information');
      expect(
        api.requests.where((r) => r.method == 'GET').length,
        greaterThan(1),
      );
    },
  );
  for (final action in ['Approve suggestion', 'Reject suggestion']) {
    testWidgets('fuel suggestion review supports $action', (tester) async {
      final api = ReviewApi();
      await mount(tester, const AdminScreen(), api);
      await selectKind(tester, 'Fuel suggestions');
      expect(find.textContaining('CNG · PENDING'), findsOneWidget);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      await confirm(tester);
      expect(
        api.requests.singleWhere((r) => r.method == 'POST').path,
        endsWith(action.startsWith('Approve') ? '/approve' : '/reject'),
      );
    });
  }
  testWidgets(
    'availability report review preserves geographic label while hiding report',
    (tester) async {
      final api = ReviewApi();
      await mount(tester, const AdminScreen(), api);
      await selectKind(tester, 'Availability reports');
      expect(find.textContaining('Location: VERIFIED'), findsOneWidget);
      await tester.tap(find.text('Hide'));
      await tester.pumpAndSettle();
      await confirm(tester);
      expect(
        api.requests.singleWhere((r) => r.method == 'POST').path,
        'admin/reports/report/hide',
      );
    },
  );
  testWidgets('Storage warnings and permanent deletion confirmation', (
    tester,
  ) async {
    final api = ReviewApi();
    await mount(tester, const AdminScreen(), api);
    await selectKind(tester, 'Photographic evidence');
    expect(find.textContaining('Critical'), findsOneWidget);
    await tester.ensureVisible(find.text('Permanently delete'));
    await tester.tap(find.text('Permanently delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Backups'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.requests.where((r) => r.method == 'POST'), isEmpty);
  });
  for (final pending in [true, false]) {
    testWidgets('Confirmed deletion with pending=$pending', (tester) async {
      final api = ReviewApi()..level = pending ? 'warning' : 'normal';
      api.items['evidence']!.single['deletion_pending'] = pending;
      api.deletion = pending ? 'DELETED' : 'PENDING';
      await mount(tester, const AdminScreen(), api);
      await selectKind(tester, 'Photographic evidence');
      expect(find.textContaining('950 bytes'), findsOneWidget);
      expect(
        find.textContaining('Warning'),
        pending ? findsOneWidget : findsNothing,
      );
      final button = find.textContaining(
        pending ? 'Retry deletion' : 'Permanently delete',
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete permanently'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.textContaining('5 characters'), findsOneWidget);
      await confirm(tester);
      expect(
        api.requests.singleWhere((r) => r.method == 'POST').data['confirm_id'],
        'image',
      );
      expect(
        api.requests.where((r) => r.path.endsWith('/storage')).length,
        greaterThan(1),
      );
      expect(
        find.text('Review saved.'),
        pending ? findsOneWidget : findsNothing,
      );
    });
  }
  testWidgets('hidden evidence can be restored with a reason', (tester) async {
    final api = ReviewApi();
    await mount(tester, const AdminScreen(), api);
    await selectKind(tester, 'Photographic evidence');
    expect(find.text('Inspect photograph'), findsOneWidget);
    await tester.ensureVisible(find.text('Restore'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    await confirm(tester);
    expect(
      api.requests.singleWhere((r) => r.method == 'POST').path,
      'admin/evidence/image/restore',
    );
  });
  testWidgets(
    'fuel offering controls use catalog and preserve relationships when disabling',
    (tester) async {
      final api = ReviewApi();
      await mount(tester, const AdminStationScreen(id: 'station'), api);
      await tester.tap(find.text('Disable'));
      await tester.pumpAndSettle();
      await confirm(tester);
      final patch = api.requests.singleWhere((r) => r.method == 'PATCH');
      expect(patch.data['active'], isFalse);
      await tester.tap(find.text('Add offering'));
      await tester.pumpAndSettle();
      await confirm(tester);
      expect(
        api.requests
            .singleWhere((r) => r.method == 'POST')
            .data['fuel_type_id'],
        'cng',
      );
    },
  );
  testWidgets(
    'administrator list errors and empty audit history have recovery states',
    (tester) async {
      final api = ReviewApi()..failure = 503;
      await mount(tester, const AdminScreen(), api);
      expect(find.text('Retry review'), findsOneWidget);
      api.failure = null;
      await tester.tap(find.text('Retry review'));
      await tester.pumpAndSettle();
      await selectKind(tester, 'Audit history');
      expect(find.text('No items awaiting review.'), findsOneWidget);
    },
  );
  testWidgets(
    'revoked administrator receives authorization message and controls disappear',
    (tester) async {
      final api = ReviewApi();
      await mount(tester, const AdminScreen(), api);
      await tester.tap(find.text('Verify station'));
      await tester.pumpAndSettle();
      api.failure = 403;
      api.role = 'USER';
      await confirm(tester);
      expect(find.text('Administrator access required.'), findsOneWidget);
      expect(find.text('Verify station'), findsNothing);
    },
  );
  testWidgets(
    'missing-fuel suggestion excludes offered fuel and remains pending after submission',
    (tester) async {
      final api = ReviewApi();
      await mount(
        tester,
        const Scaffold(body: FuelSuggestionPanel(station: station)),
        api,
      );
      await tester.tap(find.text('Suggest a missing fuel offering'));
      await tester.pumpAndSettle();
      expect(find.text('Petrol'), findsNothing);
      await tester.tap(find.text('CNG'));
      await tester.pumpAndSettle();
      final sent = api.requests.singleWhere((r) => r.method == 'POST');
      expect(sent.path, 'stations/station/fuel-suggestions');
      expect(sent.data['fuel_type_id'], 'cng');
      expect(
        find.textContaining('Suggestion submitted for administrator review'),
        findsOneWidget,
      );
      expect(station.fuels, hasLength(1));
    },
  );
}
