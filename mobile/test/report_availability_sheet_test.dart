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
import 'package:octane/features/stations/evidence_image_picker.dart';
import 'package:octane/features/stations/evidence_image_validator.dart';
import 'package:octane/features/stations/report_availability_sheet.dart';
import 'package:octane/features/stations/report_image.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_repository.dart';
import 'helpers/auth_fakes.dart';

void main() {
  test(
    'client preflight checks image size and supported file signatures',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'octane-validator-test',
      );
      try {
        final validFile = File(
          '${directory.path}${Platform.pathSeparator}photo.jpg',
        );
        await validFile.writeAsBytes([0xff, 0xd8, 0xff, 0x00]);
        final validator = EvidenceImageValidator();
        expect(await validator.validate(XFile(validFile.path)), isNull);

        final invalidFile = File(
          '${directory.path}${Platform.pathSeparator}bad.bin',
        );
        await invalidFile.writeAsBytes([0x00, 0x01, 0x02, 0x03]);
        expect(
          await validator.validate(XFile(invalidFile.path)),
          contains('valid JPEG'),
        );

        final oversizedFile = File(
          '${directory.path}${Platform.pathSeparator}large.png',
        );
        await oversizedFile.writeAsBytes(
          List<int>.filled(maxEvidenceImageBytes + 1, 0),
        );
        expect(
          await validator.validate(XFile(oversizedFile.path)),
          contains('8 MB'),
        );
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('station evidence metadata parses from the API response', () {
    final item = StationImageEvidence.fromJson({
      'id': 'image-id',
      'report_id': 'report-id',
      'station_id': 'station-id',
      'mime_type': 'image/jpeg',
      'file_size_bytes': 1234,
      'uploaded_at': '2026-09-27T10:00:00Z',
      'image_url': '/api/v1/images/image-id',
      'reported_at': '2026-09-27T09:59:00Z',
      'fuel_type_name': 'Petrol',
      'availability_status': 'AVAILABLE',
      'verification_status': 'VERIFIED',
      'freshness': 'FRESH',
    });

    expect(item.reportId, 'report-id');
    expect(item.fuelTypeName, 'Petrol');
    expect(item.freshness, 'FRESH');
  });

  testWidgets('photo can be selected, replaced, and removed', (tester) async {
    final firstImage = XFile('first.png');
    final secondImage = XFile('second.png');
    final picker = _FakeImagePicker([firstImage, secondImage]);
    final repository = _FakeStationRepository();
    await tester.pumpWidget(_reportApp(repository, picker));
    await _openReportSheet(tester);

    await _tapVisible(tester, find.text('Choose photo'));
    await tester.pumpAndSettle();
    expect(find.text('first.png'), findsOneWidget);

    await _tapVisible(tester, find.text('Choose photo'));
    await tester.pumpAndSettle();
    expect(find.text('second.png'), findsOneWidget);
    expect(find.text('first.png'), findsNothing);

    await _tapVisible(tester, find.byTooltip('Remove photo'));
    await tester.pumpAndSettle();
    expect(find.text('second.png'), findsNothing);
  });

  testWidgets('photo retry does not submit a second availability report', (
    tester,
  ) async {
    final image = XFile('evidence.png');
    final repository = _FakeStationRepository()..failFirstUpload = true;
    await tester.pumpWidget(_reportApp(repository, _FakeImagePicker([image])));
    await _openReportSheet(tester);
    await _tapVisible(tester, find.text('Choose photo'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Submit report'));
    await tester.pumpAndSettle();

    expect(repository.reportCalls, 1);
    expect(repository.uploadCalls, 1);
    expect(find.textContaining('report was submitted'), findsOneWidget);
    expect(find.text('Retry photo upload'), findsOneWidget);

    await _tapVisible(tester, find.text('Retry photo upload'));
    await tester.pumpAndSettle();
    expect(repository.reportCalls, 1);
    expect(repository.uploadCalls, 2);
    expect(find.text('Open report form'), findsOneWidget);
  });
}

Future<void> _openReportSheet(WidgetTester tester) async {
  await tester.tap(find.text('Open report form'));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
}

Widget _reportApp(_FakeStationRepository repository, _FakeImagePicker picker) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(
        (ref) => FakeAuthController(session: testSession()),
      ),
      stationRepositoryProvider.overrideWithValue(repository),
      locationServiceProvider.overrideWithValue(_FakeLocationService()),
      evidenceImagePickerProvider.overrideWithValue(picker),
      evidenceImageValidatorProvider.overrideWithValue(
        _FakeEvidenceImageValidator(),
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder:
              (context) => TextButton(
                onPressed:
                    () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder:
                          (_) =>
                              const ReportAvailabilitySheet(station: _station),
                    ),
                child: const Text('Open report form'),
              ),
        ),
      ),
    ),
  );
}

const _station = FuelStation(
  id: 'station-id',
  name: 'Test station',
  brand: 'Test fuel',
  latitude: 19.03305,
  longitude: 73.01625,
  distanceMeters: 25,
  verificationStatus: 'VERIFIED',
  fuels: [
    StationFuel(
      id: 'fuel-id',
      name: 'Petrol',
      category: 'CONVENTIONAL',
      availability: FuelAvailability.unknown,
    ),
  ],
);

class _FakeLocationService extends LocationService {
  @override
  Future<GpsReading> getCurrentLocation({Duration? timeLimit}) async =>
      GpsReading(
        latitude: 19.03305,
        longitude: 73.01625,
        accuracyMeters: 5,
        timestamp: DateTime.utc(2026, 9, 27),
      );
}

class _FakeImagePicker implements EvidenceImagePicker {
  _FakeImagePicker(this.results);
  final List<XFile> results;
  int _index = 0;

  @override
  Future<XFile?> choosePhoto() async {
    return results[_index++];
  }

  @override
  Future<XFile?> takePhoto() async => results[_index++];
}

class _FakeEvidenceImageValidator extends EvidenceImageValidator {
  @override
  Future<String?> validate(XFile image) async => null;
}

class _FakeStationRepository extends StationRepository {
  _FakeStationRepository() : super(ApiClient(customDio: Dio()));

  int reportCalls = 0;
  int uploadCalls = 0;
  bool failFirstUpload = false;

  @override
  Future<Map<String, dynamic>> submitAvailability({
    required String userId,
    required String stationId,
    required String fuelTypeId,
    required String availabilityStatus,
    required double latitude,
    required double longitude,
    required double gpsAccuracyMeters,
  }) async {
    reportCalls++;
    return {
      'id': 'report-id',
      'current_availability': {
        'availability_status': availabilityStatus,
        'freshness': 'FRESH',
        'reported_at': DateTime.utc(2026, 9, 27).toIso8601String(),
      },
    };
  }

  @override
  Future<ImageUploadReceipt> uploadEvidence({
    required String userId,
    required String reportId,
    required XFile image,
  }) async {
    uploadCalls++;
    if (failFirstUpload && uploadCalls == 1) {
      throw DioException(
        requestOptions: RequestOptions(path: '/reports/report-id/images'),
        type: DioExceptionType.connectionError,
      );
    }
    return ImageUploadReceipt(
      id: 'image-id',
      reportId: reportId,
      stationId: _station.id,
      mimeType: 'image/png',
      fileSizeBytes: 1024,
      uploadedAt: DateTime.utc(2026, 9, 27),
      imageUrl: '/api/v1/images/image-id',
    );
  }

  @override
  Future<NearbyStations> getNearby({
    required double latitude,
    required double longitude,
    double radiusMeters = 5000,
  }) async => const NearbyStations(radiusMeters: 5000, stations: []);
}
