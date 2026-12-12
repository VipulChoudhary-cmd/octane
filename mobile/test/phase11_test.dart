import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octane/startup.dart';
import 'package:octane/core/config/env_config.dart';

void main() {
  test('Release accepts only the Render HTTPS API', () {
    expect(EnvConfig.releaseUrl('https://octane.onrender.com/api/v1'), true);
    for (final u in [
      'http://10.0.2.2:8000/api/v1',
      'http://octane.onrender.com/api/v1',
      'https://octane.onrender.com.evil.invalid/api/v1',
      'https://x@octane.onrender.com/api/v1',
    ]) {
      expect(EnvConfig.releaseUrl(u), false);
    }
  });
  testWidgets('Startup bounds retries and recovers manually', (tester) async {
    int attempts = 0;
    await tester.pumpWidget(
      Startup(
        probe: () async => ++attempts > 2,
        child: const SizedBox(key: Key('ready')),
      ),
    );
    expect(find.textContaining('Connecting'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ready')), findsOneWidget);
    expect(attempts, 3);
  });
}
