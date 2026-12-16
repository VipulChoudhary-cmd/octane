import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octane/core/theme/app_colors.dart';
import 'package:octane/core/theme/app_theme.dart';
import 'package:octane/core/theme/components.dart';
import 'package:octane/features/map/station_marker.dart';
import 'package:octane/features/stations/fuel_status.dart';
import 'package:octane/features/stations/station.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader('Public Sans');
    for (final weight in [
      'Regular',
      'Medium',
      'SemiBold',
      'Bold',
      'ExtraBold',
    ]) {
      fonts.addFont(rootBundle.load('assets/fonts/PublicSans-$weight.ttf'));
    }
    await fonts.load();
  });
  for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
    test('Public Sans and status contrast in ${theme.brightness}', () {
      expect(theme.textTheme.bodyMedium!.fontFamily, 'Public Sans');
      expect(theme.textTheme.titleMedium!.fontWeight, FontWeight.w600);
      expect(Design.wordmark.fontWeight, FontWeight.w800);
      for (final signal in Signal.values) {
        final color = signal.foreground(theme.brightness == Brightness.dark);
        final background = Color.alphaBlend(
          signal.marker.withValues(alpha: .1),
          theme.scaffoldBackgroundColor,
        );
        final ratio =
            (color.computeLuminance() + .05) /
            (background.computeLuminance() + .05);
        expect(ratio > 1 ? ratio : 1 / ratio, greaterThanOrEqualTo(4.5));
      }
    });
    testWidgets(
      'Large type wraps and statuses have icons and labels in ${theme.brightness}',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: SizedBox(
                  width: 288,
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        const OctaneBrand(),
                        for (final status in FuelAvailability.values)
                          FuelStatus(
                            StationFuel(
                              id: 'id',
                              name: 'Long product name',
                              category: 'test',
                              availability: status,
                            ),
                          ),
                        const Notice(
                          'Check your connection and retry.',
                          error: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        for (final label in [
          'Available',
          'Unavailable',
          'Limited',
          'Unknown',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        expect(find.byIcon(Icons.help_outline_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  test(
    'Marker sprites distinguish trust and avoid aggregating several fuels',
    () async {
      const fuel = StationFuel(
        id: 'one',
        name: 'One',
        category: 'test',
        availability: FuelAvailability.available,
      );
      const station = FuelStation(
        id: 'id',
        name: 'Example',
        brand: '',
        latitude: 0,
        longitude: 0,
        distanceMeters: 0,
        verificationStatus: 'VERIFIED',
        fuels: [fuel],
      );
      expect(StationMarker.keyFor(station), 'octane-true-positive');
      expect(
        StationMarker.keyFor(
          station.copyWith(fuels: [fuel.copyWith(freshness: 'STALE')]),
        ),
        'octane-true-caution',
      );
      expect(
        StationMarker.keyFor(station.copyWith(fuels: [fuel, fuel])),
        'octane-true-station',
      );
      expect((await StationMarker.image(station)).take(4), [137, 80, 78, 71]);
    },
  );
}
