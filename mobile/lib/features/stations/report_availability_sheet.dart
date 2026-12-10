import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/theme/app_colors.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/evidence_image_picker.dart';
import 'package:octane/features/stations/evidence_image_validator.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/core/network/submission_intent.dart';
import 'package:octane/features/stations/photo_queue_controller.dart';

/// Mirrors MAX_ACCEPTABLE_GPS_ACCURACY_M from the backend configuration.
const double _maxGpsAccuracyMeters = 35;

class ReportAvailabilitySheet extends ConsumerStatefulWidget {
  const ReportAvailabilitySheet({required this.station, super.key});

  final FuelStation station;

  @override
  ConsumerState<ReportAvailabilitySheet> createState() =>
      _ReportAvailabilitySheetState();
}

class _ReportAvailabilitySheetState
    extends ConsumerState<ReportAvailabilitySheet> {
  late FuelStation _station = widget.station;
  String? _fuelTypeId;
  String _availability = 'AVAILABLE';
  GpsReading? _location;
  bool _loadingLocation = true;
  bool _submitting = false;
  bool _selectingImage = false;
  String? _error;
  XFile? _selectedImage;
  String? _submittedReportId;
  String? _evidenceError;
  final _intent = SubmissionIntent();
  GpsReading? _attemptLocation;
  String? _attemptFuel, _attemptAvailability;
  bool _offerAppSettings = false;
  late final String? _ownerId;
  late final int _authGeneration;
  bool get _sameAccount =>
      mounted &&
      _ownerId != null &&
      ref.read(authControllerProvider).userId == _ownerId &&
      ref.read(authControllerProvider.notifier).generation == _authGeneration;

  @override
  void initState() {
    super.initState();
    _ownerId = ref.read(authControllerProvider).userId;
    _authGeneration = ref.read(authControllerProvider.notifier).generation;
    _fuelTypeId = _station.fuels.isEmpty ? null : _station.fuels.first.id;
    if (_ownerId != null && _station.fuels.isNotEmpty) {
      unawaited(_acquireLocation());
    }
  }

  Future<GpsReading?> _acquireLocation() async {
    if (mounted) {
      setState(() {
        _loadingLocation = true;
        _error = null;
      });
    }
    try {
      final reading = await ref
          .read(locationServiceProvider)
          .getCurrentLocation(timeLimit: const Duration(seconds: 15));
      if (mounted) {
        setState(() {
          _location = reading;
          _loadingLocation = false;
          if (reading.accuracyMeters > _maxGpsAccuracyMeters) {
            _error =
                'GPS accuracy is too low. Move to an open area and try again.';
          }
        });
      }
      return reading;
    } on TimeoutException {
      _setLocationError('Could not get your location in time. Try again.');
    } catch (error) {
      _setLocationError(_friendlyLocationError(error));
    }
    return null;
  }

  void _setLocationError(String message) {
    if (!mounted) return;
    setState(() {
      _location = null;
      _loadingLocation = false;
      _error = message;
    });
  }

  Future<void> _submit() async {
    final ownerId = _ownerId;
    if (ownerId == null || !_sameAccount) return;
    if (_submitting || _fuelTypeId == null || _submittedReportId != null) {
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final unchanged =
          _attemptFuel == _fuelTypeId && _attemptAvailability == _availability;
      final location =
          unchanged && _attemptLocation != null
              ? _attemptLocation
              : await _acquireLocation();
      if (!_sameAccount) return;
      if (location == null) return;
      if (location.accuracyMeters > _maxGpsAccuracyMeters) {
        _setLocationError(
          'GPS accuracy is too low. Move to an open area and try again.',
        );
        return;
      }
      _attemptLocation = location;
      _attemptFuel = _fuelTypeId;
      _attemptAvailability = _availability;
      final key = _intent.keyFor({
        'station_id': _station.id,
        'fuel_type_id': _fuelTypeId,
        'availability_status': _availability,
        'latitude': location.latitude,
        'longitude': location.longitude,
        'gps_accuracy_meters': location.accuracyMeters,
      });

      final result = await ref
          .read(stationRepositoryProvider)
          .submitAvailability(
            userId: ownerId,
            stationId: _station.id,
            fuelTypeId: _fuelTypeId!,
            availabilityStatus: _availability,
            latitude: location.latitude,
            longitude: location.longitude,
            gpsAccuracyMeters: location.accuracyMeters,
            idempotencyKey: key,
          );
      if (!_sameAccount) return;
      final reportId = result['id'] as String;
      ref.read(discoveryRevisionProvider.notifier).state++;
      final current = result['current_availability'] as Map<String, dynamic>;
      final reportedAt = DateTime.parse(current['reported_at'] as String);
      final currentFuel = _station.fuels.firstWhere(
        (fuel) => fuel.id == _fuelTypeId,
      );
      setState(() {
        _submittedReportId = reportId;
        _station = _station.copyWith(
          fuels: _station.fuels
              .map(
                (fuel) =>
                    fuel.id == _fuelTypeId
                        ? fuel.copyWith(
                          availability: fuelAvailabilityFromJson(
                            current['availability_status'],
                          ),
                          freshness: current['freshness'] as String?,
                          reportedAt: reportedAt,
                        )
                        : fuel,
              )
              .toList(growable: false),
        );
      });
      if (_selectedImage != null) {
        if (!await _uploadEvidence(reportId)) return;
      }
      await _finishSubmission(currentFuel.name);
    } on DioException catch (error) {
      if (error.response != null && error.response!.statusCode! < 500) {
        _attemptLocation = null;
      }
      if (mounted) setState(() => _error = _friendlyApiError(error));
    } on SessionRequired {
      if (mounted) {
        setState(() => _error = 'Please log in again before reporting.');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not submit the report. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<bool> _uploadEvidence(String reportId) async {
    if (!_sameAccount) return false;
    final selected = _selectedImage;
    if (selected == null) return true;
    try {
      final queue = ref.read(photoQueueProvider.notifier);
      final saved = await queue.enqueue(
        PendingEvidenceUpload(
          reportId: reportId,
          stationId: _station.id,
          image: selected,
          userId: _ownerId!,
        ),
      );
      if (!_sameAccount) return false;
      ref.read(pendingEvidenceUploadProvider.notifier).state = saved;
      if (!await queue.retry(saved)) {
        if (_sameAccount) {
          setState(
            () =>
                _evidenceError =
                    'The report was submitted; its photo is saved in Profile → Pending uploads. Retry there or here.',
          );
        }
        return false;
      }
      if (!_sameAccount) return false;
      ref.read(discoveryRevisionProvider.notifier).state++;
      final pending = ref.read(pendingEvidenceUploadProvider);
      if (pending?.reportId == reportId) {
        ref.read(pendingEvidenceUploadProvider.notifier).state = null;
      }
      if (mounted) setState(() => _evidenceError = null);
      return true;
    } on DioException catch (error) {
      if (mounted) setState(() => _evidenceError = _friendlyUploadError(error));
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _evidenceError =
                  'The report was submitted, but this device could not preserve or upload the photo. Keep this form open and retry, or choose a new photo later.',
        );
      }
    }
    return false;
  }

  Future<void> _retryEvidenceUpload() async {
    final reportId = _submittedReportId;
    if (reportId == null || _selectedImage == null || _submitting) return;
    setState(() {
      _submitting = true;
      _evidenceError = null;
    });
    try {
      if (await _uploadEvidence(reportId)) {
        await _finishSubmission('Availability');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _finishSubmission(String fuelName) async {
    if (!_sameAccount) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _selectedImage == null
              ? '$fuelName availability report submitted.'
              : '$fuelName report and photo submitted.',
        ),
      ),
    );
    try {
      await ref.read(mapControllerProvider.notifier).load();
    } catch (_) {
      // The submitted response already contains the updated availability state.
    }
    if (mounted && _sameAccount) Navigator.of(context).pop(_station);
  }

  Future<void> _chooseImage({required bool useCamera}) async {
    if (!_sameAccount) return;
    if (_submitting || _selectingImage || _submittedReportId != null) return;
    setState(() {
      _selectingImage = true;
      _error = null;
      _offerAppSettings = false;
    });
    try {
      final picker = ref.read(evidenceImagePickerProvider);
      final image =
          useCamera ? await picker.takePhoto() : await picker.choosePhoto();
      if (image == null || !mounted) return;
      final validationError = await ref
          .read(evidenceImageValidatorProvider)
          .validate(image);
      if (!_sameAccount) return;
      if (validationError != null) {
        setState(() => _error = validationError);
        return;
      }
      setState(() => _selectedImage = image);
    } on PlatformException catch (error) {
      if (!mounted) return;
      final message = error.message?.toLowerCase() ?? '';
      final permissionDenied =
          message.contains('denied') ||
          error.code.contains('denied') ||
          error.code.contains('permission');
      setState(() {
        _error =
            permissionDenied
                ? 'Photo access was denied. Allow camera or photo access in Android Settings to add evidence.'
                : 'Could not open the ${useCamera ? 'camera' : 'photo gallery'}. Please try again.';
        _offerAppSettings = permissionDenied;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not read that photo. Choose another image.',
        );
      }
    } finally {
      if (mounted) setState(() => _selectingImage = false);
    }
  }

  String _friendlyUploadError(DioException error) {
    final status = error.response?.statusCode;
    if (status == 401 || status == 403) {
      return 'Log in as the report owner to upload evidence.';
    }
    if (status == 413) {
      return 'The report was submitted, but the photo is too large. Choose a smaller photo and retry.';
    }
    if (status == 422) {
      return 'The report was submitted, but the photo is invalid or unsupported. Choose a JPEG, PNG, or WebP image and retry.';
    }
    if (status == 409) {
      return 'The report was submitted, but the server already has an image for it.';
    }
    if (error.response == null) {
      return 'The report was submitted, but the photo could not upload while offline. Retry when connected.';
    }
    return 'The report was submitted, but the photo upload failed. Retry the photo without resubmitting the report.';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider.select((state) => state.userId), (
      _,
      next,
    ) {
      if (_ownerId != null && next != _ownerId) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).pop();
        });
      }
    });
    if (_ownerId == null) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Log in to report fuel availability.'),
              FilledButton(
                onPressed: () async {
                  await context.push('/login');
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('Log in'),
              ),
            ],
          ),
        ),
      );
    }
    return PopScope(
      canPop: !_submitting,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Report Fuel Availability',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close report form',
                      onPressed:
                          _submitting
                              ? null
                              : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  _station.name,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 18),
                Text(
                  'Fuel type',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                if (_station.fuels.isEmpty)
                  const Text('This station has no listed fuel products.')
                else
                  DropdownButtonFormField<String>(
                    // `value` remains supported by the project's declared Flutter 3.16 minimum.
                    // ignore: deprecated_member_use
                    value: _fuelTypeId,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                    items: _station.fuels
                        .map(
                          (fuel) => DropdownMenuItem(
                            value: fuel.id,
                            child: Text(fuel.name),
                          ),
                        )
                        .toList(growable: false),
                    onChanged:
                        _submitting
                            ? null
                            : (value) => setState(() => _fuelTypeId = value),
                  ),
                const SizedBox(height: 18),
                Text(
                  'Availability',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'AVAILABLE', label: Text('Available')),
                    ButtonSegment(
                      value: 'UNAVAILABLE',
                      label: Text('Not available'),
                    ),
                  ],
                  selected: {_availability},
                  onSelectionChanged:
                      _submitting
                          ? null
                          : (selection) =>
                              setState(() => _availability = selection.first),
                ),
                const SizedBox(height: 18),
                Text(
                  'Photo evidence (optional)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                const Text('One JPEG, PNG, or WebP photo · maximum 8 MB'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            _submitting ||
                                    _selectingImage ||
                                    _submittedReportId != null
                                ? null
                                : () => _chooseImage(useCamera: true),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: const Text('Take photo'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            _submitting ||
                                    _selectingImage ||
                                    _submittedReportId != null
                                ? null
                                : () => _chooseImage(useCamera: false),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Choose photo'),
                      ),
                    ),
                  ],
                ),
                if (_selectedImage != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    height: 92,
                    decoration: BoxDecoration(
                      border: Border.all(color: Theme.of(context).dividerColor),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(8),
                          ),
                          child: Image.file(
                            File(_selectedImage!.path),
                            width: 92,
                            height: 92,
                            fit: BoxFit.cover,
                            errorBuilder:
                                (_, __, ___) => const SizedBox(
                                  width: 92,
                                  height: 92,
                                  child: Icon(Icons.broken_image_outlined),
                                ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _selectedImage!.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove photo',
                          onPressed:
                              _submitting ||
                                      _selectingImage ||
                                      _submittedReportId != null
                                  ? null
                                  : () => setState(() => _selectedImage = null),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_selectingImage) ...[
                  const SizedBox(height: 8),
                  const Row(
                    children: [
                      SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Text('Opening and checking photo…'),
                    ],
                  ),
                ],
                if (_evidenceError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _evidenceError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Icon(Icons.my_location, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_locationDescription)),
                    if (_loadingLocation)
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      IconButton(
                        tooltip: 'Refresh location',
                        onPressed:
                            _submitting
                                ? null
                                : () {
                                  _attemptLocation = null;
                                  _intent.reset();
                                  _acquireLocation();
                                },
                        icon: const Icon(Icons.refresh),
                      ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (_offerAppSettings)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: Geolocator.openAppSettings,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Open Android Settings'),
                    ),
                  ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed:
                        _submitting ||
                                _selectingImage ||
                                (_submittedReportId == null &&
                                    (_loadingLocation ||
                                        _station.fuels.isEmpty))
                            ? null
                            : _submittedReportId == null
                            ? _submit
                            : _retryEvidenceUpload,
                    icon:
                        _submitting
                            ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                            : const Icon(Icons.send),
                    label: Text(
                      _submitting
                          ? _submittedReportId == null
                              ? 'Submitting…'
                              : 'Uploading photo…'
                          : _submittedReportId == null
                          ? 'Submit report'
                          : 'Retry photo upload',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get _locationDescription {
    if (_loadingLocation) return 'Getting your current location…';
    final location = _location;
    if (location == null) return 'Current location unavailable';
    return 'GPS acquired · Accuracy ${location.accuracyMeters.toStringAsFixed(0)} m';
  }

  String _friendlyLocationError(Object error) {
    final message = error.toString().toLowerCase();
    if (message.contains('permanently denied')) {
      return 'Location access is blocked. Enable it in your device settings.';
    }
    if (message.contains('permissions are denied')) {
      return 'Allow location access to submit a report.';
    }
    if (message.contains('disabled on device')) {
      return 'Turn on device location and try again.';
    }
    return 'Could not get your location. Check location access and try again.';
  }

  String _friendlyApiError(DioException error) {
    final status = error.response?.statusCode;
    if (status == 401) return 'Your session expired. Please log in again.';
    final detail =
        (error.response?.data is Map<String, dynamic>)
            ? (error.response!.data as Map<String, dynamic>)['detail']
                ?.toString()
            : null;
    if (status == 404) {
      return detail == 'Station not found'
          ? 'This station could not be found.'
          : 'This fuel type could not be found.';
    }
    if (status == 409) {
      final body = error.response?.data;
      if (body is Map &&
          body['detail'] is Map &&
          body['detail']['code'] == 'IDEMPOTENCY_CONFLICT') {
        return 'This submission changed after it was sent. Close and reopen the form for a new report.';
      }
      return 'You recently submitted the same report for this station.';
    }
    if (status == 422 && detail?.contains('not offered') == true) {
      return 'This fuel is not listed for the selected station.';
    }
    if (status == 422 && detail?.contains('accuracy') == true) {
      return 'GPS accuracy is too low. Move to an open area and try again.';
    }
    if (status == 422 && detail?.contains('far') == true) {
      return 'You appear to be too far from this station to report availability.';
    }
    if (error.response == null) {
      return 'The submission outcome is uncertain. Retry unchanged to recover your report safely.';
    }
    if ((status ?? 0) >= 500) {
      return 'The service could not confirm this submission. Retry unchanged to recover it safely.';
    }
    return 'The report could not be accepted. Please try again.';
  }
}
