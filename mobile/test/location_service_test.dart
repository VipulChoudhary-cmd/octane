import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:octane/core/location/location_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.baseflow.com/geolocator');
  var serviceEnabled = true;
  var permission = 2; // whileInUse
  var requestedPermission = 2;
  late List<String> calls;

  setUp(() {
    serviceEnabled = true;
    permission = 2;
    requestedPermission = 2;
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'isLocationServiceEnabled':
              return serviceEnabled;
            case 'checkPermission':
              return permission;
            case 'requestPermission':
              return requestedPermission;
            case 'getCurrentPosition':
              return {
                'latitude': 19.03305,
                'longitude': 73.01625,
                'accuracy': 5.0,
                'altitude': 0.0,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
              };
          }
          throw StateError('Unexpected location call: ${call.method}');
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('disabled services stop before permission or GPS acquisition', () async {
    serviceEnabled = false;
    await expectLater(
      LocationService().getCurrentLocation(),
      throwsA(predicate((e) => e.toString().contains('disabled on device'))),
    );
    expect(calls, ['isLocationServiceEnabled']);
  });

  test('permission denial does not request a position', () async {
    permission = 0;
    requestedPermission = 0;
    await expectLater(
      LocationService().getCurrentLocation(),
      throwsA(
        predicate((e) => e.toString().contains('permissions are denied')),
      ),
    );
    expect(calls, contains('requestPermission'));
    expect(calls, isNot(contains('getCurrentPosition')));
  });

  test(
    'permanent denial directs the user to settings without another prompt',
    () async {
      permission = 1;
      await expectLater(
        LocationService().getCurrentLocation(),
        throwsA(predicate((e) => e.toString().contains('permanently denied'))),
      );
      expect(calls, isNot(contains('requestPermission')));
      expect(calls, isNot(contains('getCurrentPosition')));
    },
  );

  test(
    'foreground permission grant returns GPS coordinates and accuracy',
    () async {
      permission = 0;
      final reading = await LocationService().getCurrentLocation();
      expect(reading.latitude, 19.03305);
      expect(reading.longitude, 73.01625);
      expect(reading.accuracyMeters, 5);
      expect(
        calls,
        containsAllInOrder([
          'checkPermission',
          'requestPermission',
          'getCurrentPosition',
        ]),
      );
    },
  );
}
