import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/auth/auth_screen.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';
import 'helpers/auth_fakes.dart';

void main() {
  test('client configuration refuses backend secret keys', () {
    expect(EnvConfig.isPublicSupabaseKey('sb_secret_test'), isFalse);
    expect(EnvConfig.isPublicSupabaseKey('sb_publishable_test'), isTrue);
    expect(EnvConfig.isPublicSupabaseKey('not-a-key'), isFalse);
    expect(
      EnvConfig.isPublicSupabaseKey('e30.eyJyb2xlIjoiYW5vbiJ9.signature'),
      isTrue,
    );
    expect(
      EnvConfig.isPublicSupabaseKey(
        'e30.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.signature',
      ),
      isFalse,
    );
  });
  test(
    'protected requests read the latest token and public requests omit it',
    () async {
      final auth = FakeAuthController(session: testSession());
      final dio = Dio(BaseOptions(baseUrl: 'https://backend.test/'));
      final headers = <String?>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            headers.add(options.headers['Authorization'] as String?);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: <String, dynamic>{},
              ),
            );
          },
        ),
      );
      final client = ApiClient(customDio: dio, auth: auth);
      await client.post('/reports/availability', userId: 'test-user');
      auth.setSession(testSession('test-user', 'refreshed-token'));
      await client.post('/reports/availability', userId: 'test-user');
      await client.get('/stations/nearby');
      expect(headers, ['Bearer test-token', 'Bearer refreshed-token', null]);
      auth.dispose();
      dio.close();
    },
  );

  test(
    'missing or switched account cannot dispatch a pending contribution',
    () async {
      final auth = FakeAuthController();
      final dio = Dio();
      var calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            calls++;
            handler.resolve(Response(requestOptions: options, statusCode: 200));
          },
        ),
      );
      final client = ApiClient(customDio: dio, auth: auth);
      await expectLater(
        client.post('/reports/availability', userId: 'test-user'),
        throwsA(isA<SessionRequired>()),
      );
      auth.setSession(testSession('different-user'));
      await expectLater(
        client.post('/reports/availability', userId: 'test-user'),
        throwsA(isA<SessionRequired>()),
      );
      expect(calls, 0);
      auth.dispose();
      dio.close();
    },
  );

  test('401 invalidates the session once without replaying a write', () async {
    final auth = FakeAuthController(session: testSession());
    final dio = Dio();
    var calls = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls++;
          handler.reject(
            DioException(
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: 401),
            ),
          );
        },
      ),
    );
    await expectLater(
      ApiClient(
        customDio: dio,
        auth: auth,
      ).post('/reports/availability', userId: 'test-user'),
      throwsA(isA<DioException>()),
    );
    expect(calls, 1);
    expect(auth.rejectedTokens, 1);
    auth.dispose();
    dio.close();
  });

  test('logout and account changes clear pending photo state', () async {
    final auth = FakeAuthController(session: testSession());
    final container = ProviderContainer(
      overrides: [authControllerProvider.overrideWith((ref) => auth)],
    );
    final subscription = container.listen(
      pendingEvidenceUploadProvider,
      (_, __) {},
    );
    container
        .read(pendingEvidenceUploadProvider.notifier)
        .state = PendingEvidenceUpload(
      reportId: 'report',
      stationId: 'station',
      image: XFile('photo.png'),
      userId: 'test-user',
    );
    expect(container.read(pendingEvidenceUploadProvider), isNotNull);
    await auth.logout();
    await container.pump();
    expect(container.read(pendingEvidenceUploadProvider), isNull);
    auth.setSession(testSession('different-user'));
    await container.pump();
    expect(container.read(pendingEvidenceUploadProvider), isNull);
    subscription.close();
    container.dispose();
  });

  testWidgets('login validates input and returns to the intended action', (
    tester,
  ) async {
    final auth = FakeAuthController();
    final router = GoRouter(
      initialLocation: '/action',
      routes: [
        GoRoute(
          path: '/action',
          builder:
              (context, state) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    final result = await context.push<bool>('/login');
                    if (context.mounted && result == true) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Continue reporting')),
                      );
                    }
                  },
                  child: const Text('Report'),
                ),
              ),
        ),
        GoRoute(path: '/login', builder: (_, __) => const AuthScreen()),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith((ref) => auth)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.tap(find.text('Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pump();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'student@example.test',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Continue reporting'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
  });

  testWidgets(
    'registration without a session offers login without claiming ownership',
    (tester) async {
      final auth = FakeAuthController()..confirmationRequired = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authControllerProvider.overrideWith((ref) => auth)],
          child: const MaterialApp(home: AuthScreen(register: true)),
        ),
      );
      expect(
        find.textContaining('does not verify email ownership'),
        findsOneWidget,
      );
      expect(
        find.textContaining('password recovery may be unavailable'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField).at(0), 'Student');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'student@example.test',
      );
      await tester.enterText(find.byType(TextFormField).at(2), 'password123');
      await tester.enterText(find.byType(TextFormField).at(3), 'password123');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Register'));
      await tester.tap(find.widgetWithText(FilledButton, 'Register'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Check your email'), findsNothing);
      expect(find.textContaining('Try logging in'), findsOneWidget);
      expect(auth.state.userId, isNull);
    },
  );
}
