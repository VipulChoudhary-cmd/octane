import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/app.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/profile/profile_screen.dart';
import 'package:octane/routing/app_router.dart';
import 'helpers/auth_fakes.dart';

void main() {
  testWidgets('Octane guest can open registration from Profile', (
    tester,
  ) async {
    final auth = FakeAuthController();
    final router = GoRouter(
      initialLocation: '/profile',
      routes: [
        GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
        GoRoute(
          path: '/register',
          builder: (_, __) => const Scaffold(body: Text('Registration opened')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((ref) => auth),
          appRouterProvider.overrideWithValue(router),
        ],
        child: const OctaneApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Browse stations as a guest. Log in to contribute.'),
      findsOneWidget,
    );
    expect(find.text('Log in'), findsOneWidget);
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    expect(find.text('Registration opened'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
  });
}
