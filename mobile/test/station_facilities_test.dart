import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octane/features/stations/station_facilities.dart';

void main() {
  testWidgets(
    'empty or older cached data still shows eight neutral categories',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StationFacilities(facilities: []),
            ),
          ),
        ),
      );
      expect(find.text('Facilities to check'), findsOneWidget);
      expect(find.byType(Chip), findsNWidgets(8));
      expect(find.text('Wheelchair access'), findsOneWidget);
      expect(find.textContaining('Not confirmed'), findsNothing);
      expect(find.textContaining('Demo'), findsNothing);
      expect(find.textContaining('available'), findsNothing);
    },
  );

  testWidgets('unknown source labels are replaced by neutral category names', (
    tester,
  ) async {
    final unknown = StationFacility.fromJson({
      'code': 'wheelchair',
      'label': 'Wheelchair accessible',
      'details': 'Not confirmed',
      'availability': 'UNKNOWN',
      'source': null,
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StationFacilities(facilities: [unknown])),
      ),
    );
    expect(find.text('Wheelchair access'), findsOneWidget);
    expect(find.text('Wheelchair accessible'), findsNothing);
    expect(find.textContaining('Not confirmed'), findsNothing);
  });

  testWidgets('checklist fits a narrow screen with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: StationFacilities(facilities: []),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(Chip), findsNWidgets(8));
    expect(tester.takeException(), isNull);
  });
}
