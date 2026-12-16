import 'package:octane/core/theme/components.dart';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_contribution.dart';
import 'package:octane/features/stations/station_location_picker.dart';
import 'package:octane/core/network/submission_intent.dart';

final fuelCatalogProvider = FutureProvider.autoDispose<FuelCatalog>(
  (ref) => ref.watch(stationRepositoryProvider).getFuelCatalog(),
);

class AddStationScreen extends ConsumerStatefulWidget {
  const AddStationScreen({super.key, this.onCreated});
  final ValueChanged<FuelStation>? onCreated;
  @override
  ConsumerState<AddStationScreen> createState() => _AddStationScreenState();
}

class _AddStationScreenState extends ConsumerState<AddStationScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _address = TextEditingController();
  final _fuelIds = <String>{};
  final _confirmedIds = <String>{};
  String? _ownerId;
  int _generation = 0;
  int _accountEpoch = 0;
  GpsReading? _gps;
  LatLng? _selected;
  bool _locating = false, _busy = false, _reviewed = false, _completed = false;
  String? _error;
  List<DuplicateCandidate> _candidates = [];
  final _intent = SubmissionIntent();
  StationContribution? _attempt;

  bool get _sameAccount =>
      mounted &&
      _ownerId != null &&
      ref.read(authControllerProvider).userId == _ownerId &&
      ref.read(authControllerProvider.notifier).generation == _generation;
  bool _active(int epoch) => _sameAccount && _accountEpoch == epoch;

  @override
  void initState() {
    super.initState();
    _ownerId = ref.read(authControllerProvider).userId;
    _generation = ref.read(authControllerProvider.notifier).generation;
    if (_ownerId != null) unawaited(_locate());
  }

  @override
  void dispose() {
    _name.dispose();
    _brand.dispose();
    _address.dispose();
    super.dispose();
  }

  void _invalidateReview() {
    _attempt = null;
    _intent.reset();
    setState(() {
      _reviewed = false;
      _candidates = [];
      _confirmedIds.clear();
      _error = null;
    });
  }

  Future<GpsReading?> _locate({bool recenter = false}) async {
    if (!_sameAccount) return null;
    final owner = _ownerId;
    final generation = _generation;
    setState(() => _locating = true);
    try {
      final gps = await ref.read(locationServiceProvider).getCurrentLocation();
      if (!_sameAccount || owner != _ownerId || generation != _generation) {
        return null;
      }
      setState(() {
        _gps = gps;
        if (_selected == null || recenter) {
          _selected = LatLng(gps.latitude, gps.longitude);
        }
      });
      return gps;
    } catch (error) {
      if (_sameAccount && owner == _ownerId && generation == _generation) {
        setState(() {
          _gps = null;
          final message = error.toString();
          _error =
              message.contains('permanently denied')
                  ? 'Location access is blocked. Open device settings, allow location, then refresh GPS.'
                  : message.contains('denied')
                  ? 'Allow foreground location permission, then refresh GPS.'
                  : message.contains('disabled')
                  ? 'Turn on device location, then refresh GPS.'
                  : 'Could not get a GPS fix. Move to an open area and refresh GPS.';
        });
      }
      return null;
    } finally {
      if (_sameAccount && owner == _ownerId && generation == _generation) {
        setState(() => _locating = false);
      }
    }
  }

  bool _validForm() {
    final valid = _form.currentState?.validate() ?? false;
    if (_fuelIds.isEmpty) {
      setState(() => _error = 'Select at least one supported fuel type.');
    }
    return valid && _fuelIds.isNotEmpty;
  }

  bool _validLocation(FuelCatalog catalog, GpsReading? gps) {
    if (gps == null || _selected == null) {
      if (_error == null) {
        setState(() => _error = 'Acquire your current GPS location first.');
      }
      return false;
    }
    final error = catalog.policy.locationError(
      gps,
      _selected!.latitude,
      _selected!.longitude,
    );
    if (error != null) {
      setState(() => _error = error);
      return false;
    }
    return true;
  }

  Future<void> _review(FuelCatalog catalog) async {
    if (_busy || _locating || _completed || !_sameAccount || !_validForm()) {
      return;
    }
    final epoch = _accountEpoch;
    setState(() {
      _busy = true;
      _error = null;
      _reviewed = false;
      _confirmedIds.clear();
    });
    try {
      final gps = await _locate();
      if (!_active(epoch) || !_validLocation(catalog, gps)) return;
      final candidates = await ref
          .read(stationRepositoryProvider)
          .checkDuplicates(
            latitude: _selected!.latitude,
            longitude: _selected!.longitude,
            name: _name.text.trim(),
            brand: _brand.text.trim(),
          );
      if (!_active(epoch)) return;
      setState(() {
        _candidates = candidates;
        _reviewed = true;
      });
    } catch (error) {
      if (_active(epoch)) {
        setState(
          () =>
              _error =
                  'Could not check existing stations. Check your connection and review again.',
        );
      }
    } finally {
      if (_active(epoch)) setState(() => _busy = false);
    }
  }

  Future<void> _submit(FuelCatalog catalog) async {
    if (_busy ||
        _locating ||
        _completed ||
        !_sameAccount ||
        !_reviewed ||
        !_validForm()) {
      return;
    }
    if (_candidates.any(
      (c) => c.blocksCreation || !_confirmedIds.contains(c.id),
    )) {
      return;
    }
    final epoch = _accountEpoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final gps = _attempt?.gps ?? await _locate();
      if (!_active(epoch) || !_validLocation(catalog, gps)) return;
      final attempt =
          _attempt ??= StationContribution(
            name: _name.text.trim(),
            brand: _brand.text.trim(),
            address: _address.text.trim(),
            latitude: _selected!.latitude,
            longitude: _selected!.longitude,
            gps: gps!,
            fuelIds: _fuelIds.toList(),
            confirmedDistinctIds: _confirmedIds.toList(),
          );
      final station = await ref
          .read(stationRepositoryProvider)
          .createStation(
            userId: _ownerId!,
            contribution: attempt,
            idempotencyKey: _intent.keyFor(attempt.toJson()),
          );
      if (!_active(epoch)) return;
      setState(() => _completed = true);
      ref.invalidate(mapControllerProvider);
      ref.read(discoveryRevisionProvider.notifier).state++;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Station added as unverified. Its location and existence await review. Fuel availability is unknown.',
          ),
        ),
      );
      if (widget.onCreated != null) {
        widget.onCreated!(station);
      } else {
        context.go('/map');
      }
    } on DioException catch (error) {
      if (!_active(epoch)) return;
      final data = error.response?.data;
      final detail = data is Map ? data['detail'] : null;
      setState(() {
        if (error.response != null && error.response!.statusCode! < 500) {
          _attempt = null;
        }
        if (error.response?.statusCode == 409 &&
            detail is Map &&
            detail['candidates'] is List) {
          _candidates =
              (detail['candidates'] as List)
                  .map(
                    (c) => DuplicateCandidate.fromJson(
                      Map<String, dynamic>.from(c as Map),
                    ),
                  )
                  .toList();
          _confirmedIds.clear();
          _reviewed = true;
          _error =
              'Nearby stations changed. Inspect them and confirm only if this is a distinct station.';
        } else if (error.response?.statusCode == 409 &&
            detail is Map &&
            detail['code'] == 'IDEMPOTENCY_CONFLICT') {
          _reviewed = false;
          _error =
              'This submission key was already used for different information. Review the corrected station as a new submission.';
        } else {
          if (error.response != null && error.response!.statusCode! < 500) {
            _reviewed = false;
          }
          _error =
              detail is String
                  ? detail
                  : error.response?.statusCode == 401
                  ? 'Your session expired. Please log in again.'
                  : error.response?.statusCode == 422
                  ? 'Check the station information and GPS values.'
                  : 'The submission outcome is uncertain. Retry unchanged to recover this station safely.';
        }
      });
    } on SessionRequired {
      if (_active(epoch)) {
        setState(() => _error = 'Please log in again before adding a station.');
      }
    } catch (_) {
      if (_active(epoch)) {
        setState(() {
          _error =
              'The submission outcome is uncertain. Retry unchanged to recover this station safely.';
        });
      }
    } finally {
      if (_active(epoch)) setState(() => _busy = false);
    }
  }

  void _inspect(DuplicateCandidate candidate) {
    showDialog<void>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(candidate.name),
            content: Text(
              '${candidate.brand}\n${candidate.address}\n'
              '${candidate.latitude.toStringAsFixed(6)}, ${candidate.longitude.toStringAsFixed(6)}\n'
              '${candidate.distance.round()} m from selected location\n${candidate.verificationLabel}\n'
              'Compare this address and location before contributing another station.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    ref.listen(authControllerProvider.select((a) => a.userId), (
      previous,
      next,
    ) {
      if (previous == next) return;
      setState(() {
        _accountEpoch++;
        _ownerId = next;
        _generation = ref.read(authControllerProvider.notifier).generation;
        _name.clear();
        _brand.clear();
        _address.clear();
        _fuelIds.clear();
        _confirmedIds.clear();
        _gps = null;
        _selected = null;
        _candidates = [];
        _reviewed = false;
        _busy = false;
        _locating = false;
        _completed = false;
        _error = null;
        _attempt = null;
        _intent.reset();
      });
      if (next != null) unawaited(_locate());
    });
    if (auth.userId == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Add Station')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.add_location_alt_outlined, size: 40),
                const SizedBox(height: 16),
                const Text(
                  'Log in or register to contribute a fuel station. You can browse the map as a guest.',
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.push('/login?from=/add'),
                  child: const Text('Log in'),
                ),
                TextButton(
                  onPressed: () => context.push('/register?from=/add'),
                  child: const Text('Register'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final catalog = ref.watch(fuelCatalogProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Add Station')),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error:
            (_, __) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Could not load supported fuels.'),
                  TextButton(
                    onPressed: () => ref.invalidate(fuelCatalogProvider),
                    child: const Text('Retry fuel catalog'),
                  ),
                ],
              ),
            ),
        data: (catalog) => _buildForm(catalog),
      ),
    );
  }

  Widget _buildForm(FuelCatalog catalog) => Form(
    key: _form,
    child: ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(16),
      children: [
        const Notice(
          'Contribute a station you can see nearby. New stations are unverified until reviewed.',
        ),
        const SizedBox(height: 12),
        _textField('Station name', _name, 255, 2),
        _textField('Brand / operator', _brand, 128, 1),
        _textField('Address / locality', _address, 1000, 3),
        Text(
          'Supported fuel types',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'Select products offered here. Current availability will remain UNKNOWN.',
        ),
        if (catalog.fuels.isEmpty)
          const Text(
            'No supported fuels are available. Retry the catalog later.',
          ),
        Wrap(
          spacing: 8,
          children:
              catalog.fuels
                  .map(
                    (fuel) => FilterChip(
                      label: Text(fuel.name),
                      selected: _fuelIds.contains(fuel.id),
                      onSelected:
                          _busy || _completed
                              ? null
                              : (selected) {
                                _invalidateReview();
                                setState(() {
                                  if (selected) {
                                    _fuelIds.add(fuel.id);
                                  } else {
                                    _fuelIds.remove(fuel.id);
                                  }
                                });
                              },
                    ),
                  )
                  .toList(),
        ),
        const SizedBox(height: 16),
        Text('Station location', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          _gps == null
              ? 'GPS fix not available'
              : 'GPS accuracy: ±${_gps!.accuracyMeters.toStringAsFixed(1)} m',
        ),
        if (_locating) const LinearProgressIndicator(),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed:
                  _busy || _locating || _completed
                      ? null
                      : () {
                        _invalidateReview();
                        unawaited(_locate());
                      },
              icon: const Icon(Icons.my_location),
              label: const Text('Refresh GPS'),
            ),
            TextButton(
              onPressed:
                  _busy || _locating || _completed
                      ? null
                      : () {
                        _invalidateReview();
                        unawaited(_locate(recenter: true));
                      },
              child: const Text('Recenter on me'),
            ),
            TextButton(
              onPressed: () => Geolocator.openAppSettings(),
              child: const Text('Location settings'),
            ),
          ],
        ),
        if (_selected != null && _gps != null)
          ref.watch(stationLocationMapBuilderProvider)(_selected!, (point) {
            if (_busy || _completed) return;
            _invalidateReview();
            setState(() => _selected = point);
          }),
        if (_selected != null)
          Text(
            'Selected station: ${_selected!.latitude.toStringAsFixed(6)}, ${_selected!.longitude.toStringAsFixed(6)}',
          ),
        Text(
          'Tap the map to position the station. Stay within ${catalog.policy.maxDistance.round()} m effective distance of your GPS fix. '
          'Navi Mumbai development area: ${catalog.policy.south}–${catalog.policy.north} N, ${catalog.policy.west}–${catalog.policy.east} E. '
          'This approximate boundary is not administrative.',
        ),
        if (_gps != null &&
            _selected != null &&
            catalog.policy.locationError(
                  _gps!,
                  _selected!.latitude,
                  _selected!.longitude,
                ) !=
                null)
          Text(
            catalog.policy.locationError(
              _gps!,
              _selected!.latitude,
              _selected!.longitude,
            )!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 12),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              _error!,
              key: const Key('station-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_reviewed) ...[
          Text(
            _candidates.isEmpty
                ? 'No nearby duplicate candidates found.'
                : 'Review existing stations before adding another.',
          ),
          ..._candidates.map(
            (candidate) => Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text(candidate.name),
                    subtitle: Text(
                      '${candidate.brand} · about ${candidate.distance.round()} m · ${candidate.strength == 'STRONG' ? 'Very close' : 'Nearby'}',
                    ),
                    trailing: const Icon(Icons.info_outline),
                    onTap: () => _inspect(candidate),
                  ),
                  if (candidate.blocksCreation)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'This appears to be the same station. Adding it again is blocked.',
                      ),
                    )
                  else
                    CheckboxListTile(
                      title: const Text(
                        'I inspected this station; my contribution is a distinct station.',
                      ),
                      value: _confirmedIds.contains(candidate.id),
                      onChanged:
                          _busy || _completed
                              ? null
                              : (value) => setState(() {
                                if (value == true) {
                                  _confirmedIds.add(candidate.id);
                                } else {
                                  _confirmedIds.remove(candidate.id);
                                }
                              }),
                    ),
                ],
              ),
            ),
          ),
          FilledButton(
            onPressed:
                _busy ||
                        _locating ||
                        _completed ||
                        _candidates.any(
                          (c) =>
                              c.blocksCreation || !_confirmedIds.contains(c.id),
                        )
                    ? null
                    : () => _submit(catalog),
            child: Text(_busy ? 'Submitting…' : 'Create unverified station'),
          ),
        ] else
          FilledButton(
            onPressed:
                _busy || _locating || _completed || catalog.fuels.isEmpty
                    ? null
                    : () => _review(catalog),
            child: Text(_busy ? 'Checking…' : 'Review station'),
          ),
        const SizedBox(height: 32),
      ],
    ),
  );

  Widget _textField(
    String label,
    TextEditingController controller,
    int maximum,
    int minimum,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      enabled: !_busy && !_completed,
      maxLength: maximum,
      decoration: InputDecoration(labelText: label),
      onChanged: (_) => _invalidateReview(),
      validator:
          (value) =>
              (value?.trim().length ?? 0) < minimum
                  ? 'Enter $label (at least $minimum characters).'
                  : null,
    ),
  );
}
