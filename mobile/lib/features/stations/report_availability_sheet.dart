import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/theme/app_colors.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/station.dart';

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
  String? _error;

  @override
  void initState() {
    super.initState();
    _fuelTypeId = _station.fuels.isEmpty ? null : _station.fuels.first.id;
    unawaited(_acquireLocation());
  }

  Future<GpsReading?> _acquireLocation() async {
    if (mounted) {
      setState(() {
        _loadingLocation = true;
        _error = null;
      });
    }
    try {
      final reading =
          await ref.read(locationServiceProvider).getCurrentLocation(
                timeLimit: const Duration(seconds: 15),
              );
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
    if (_fuelTypeId == null) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final location = await _acquireLocation();
      if (location == null) return;
      if (location.accuracyMeters > _maxGpsAccuracyMeters) {
        _setLocationError(
            'GPS accuracy is too low. Move to an open area and try again.');
        return;
      }

      final result =
          await ref.read(stationRepositoryProvider).submitAvailability(
                stationId: _station.id,
                fuelTypeId: _fuelTypeId!,
                availabilityStatus: _availability,
                latitude: location.latitude,
                longitude: location.longitude,
                gpsAccuracyMeters: location.accuracyMeters,
              );
      final current = result['current_availability'] as Map<String, dynamic>;
      final reportedAt = DateTime.parse(current['reported_at'] as String);
      final currentFuel =
          _station.fuels.firstWhere((fuel) => fuel.id == _fuelTypeId);
      setState(() {
        _station = _station.copyWith(
          fuels: _station.fuels
              .map((fuel) => fuel.id == _fuelTypeId
                  ? fuel.copyWith(
                      availability: fuelAvailabilityFromJson(
                          current['availability_status']),
                      freshness: current['freshness'] as String?,
                      reportedAt: reportedAt,
                    )
                  : fuel)
              .toList(growable: false),
        );
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text('${currentFuel.name} availability report submitted.')),
        );
      }
      try {
        await ref.read(mapControllerProvider.notifier).load();
      } catch (_) {
        // The submitted response already contains the current availability state.
      }
      if (mounted) Navigator.of(context).pop(_station);
    } on DioException catch (error) {
      setState(() => _error = _friendlyApiError(error));
    } catch (_) {
      setState(() => _error = 'Could not submit the report. Please try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Report Fuel Availability',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(_station.name,
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 18),
                Text('Fuel type',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                if (_station.fuels.isEmpty)
                  const Text('This station has no listed fuel products.')
                else
                  DropdownButtonFormField<String>(
                    // `value` remains supported by the project's declared Flutter 3.16 minimum.
                    // ignore: deprecated_member_use
                    value: _fuelTypeId,
                    decoration:
                        const InputDecoration(border: OutlineInputBorder()),
                    items: _station.fuels
                        .map((fuel) => DropdownMenuItem(
                            value: fuel.id, child: Text(fuel.name)))
                        .toList(growable: false),
                    onChanged: _submitting
                        ? null
                        : (value) => setState(() => _fuelTypeId = value),
                  ),
                const SizedBox(height: 18),
                Text('Availability',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'AVAILABLE', label: Text('Available')),
                    ButtonSegment(
                        value: 'UNAVAILABLE', label: Text('Not available')),
                  ],
                  selected: {_availability},
                  onSelectionChanged: _submitting
                      ? null
                      : (selection) =>
                          setState(() => _availability = selection.first),
                ),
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
                        onPressed: _submitting ? null : _acquireLocation,
                        icon: const Icon(Icons.refresh),
                      ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _submitting ||
                            _loadingLocation ||
                            _station.fuels.isEmpty
                        ? null
                        : _submit,
                    icon: _submitting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                    label: Text(_submitting ? 'Submitting…' : 'Submit report'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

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
    final detail = (error.response?.data is Map<String, dynamic>)
        ? (error.response!.data as Map<String, dynamic>)['detail']?.toString()
        : null;
    if (status == 404) {
      return detail == 'Station not found'
          ? 'This station could not be found.'
          : 'This fuel type could not be found.';
    }
    if (status == 409) {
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
      return 'Network unavailable. Check your connection and try again.';
    }
    return 'The report could not be accepted. Please try again.';
  }
}
