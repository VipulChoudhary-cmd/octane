import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/vehicles/vehicle.dart';

class Garage {
  const Garage({this.vehicles = const [], this.defaultId, this.saving = false});
  final List<SavedVehicle> vehicles;
  final String? defaultId;
  final bool saving;
  SavedVehicle? get selected {
    for (final v in vehicles) {
      if (v.id == defaultId) return v;
    }
    return vehicles.isEmpty ? null : vehicles.first;
  }
}

final garagePreferencesProvider = FutureProvider<SharedPreferences>(
  (ref) => SharedPreferences.getInstance(),
);
final garageProvider =
    StateNotifierProvider<GarageController, AsyncValue<Garage>>((ref) {
      final account = ref.watch(
        authControllerProvider.select((v) => v.userId ?? 'guest'),
      );
      return GarageController(
        'vehicles.v1.$account',
        ref.watch(garagePreferencesProvider.future),
      );
    });

class GarageController extends StateNotifier<AsyncValue<Garage>> {
  GarageController(this.key, this.preferences) : super(const AsyncLoading()) {
    _load();
  }
  final String key;
  final Future<SharedPreferences> preferences;
  Future<void> _load() async {
    try {
      final raw = (await preferences).getString(key);
      if (!mounted) return;
      if (raw == null) {
        state = const AsyncData(Garage());
        return;
      }
      final data = jsonDecode(raw) as Map;
      final rows = data['vehicles'] as List;
      if (rows.length > 20) throw const FormatException('Too many vehicles');
      final vehicles =
          rows
              .map(
                (v) =>
                    SavedVehicle.fromJson(Map<String, dynamic>.from(v as Map)),
              )
              .toList();
      if (vehicles.map((v) => v.id).toSet().length != vehicles.length) {
        throw const FormatException('Duplicate profiles');
      }
      state = AsyncData(
        Garage(
          vehicles: List.unmodifiable(vehicles),
          defaultId: data['default_id'] as String?,
        ),
      );
    } catch (error, stack) {
      if (mounted) state = AsyncError(error, stack);
    }
  }

  Future<void> _persist(Garage next) async {
    final previous = state.requireValue;
    if (previous.saving) {
      throw StateError('A vehicle change is already being saved.');
    }
    state = AsyncData(
      Garage(
        vehicles: previous.vehicles,
        defaultId: previous.defaultId,
        saving: true,
      ),
    );
    try {
      final ok = await (await preferences).setString(
        key,
        jsonEncode({
          'vehicles': next.vehicles.map((v) => v.toJson()).toList(),
          'default_id': next.defaultId,
        }),
      );
      if (!ok) throw StateError('Vehicle details could not be saved.');
      if (mounted) state = AsyncData(next);
    } catch (_) {
      if (mounted) state = AsyncData(previous);
      rethrow;
    }
  }

  Future<void> save(SavedVehicle vehicle) {
    // Validate before saving; profile values cannot introduce unsupported fuels.
    SavedVehicle.fromJson(vehicle.toJson());
    final garage = state.requireValue;
    final rows = [...garage.vehicles];
    final index = rows.indexWhere((v) => v.id == vehicle.id);
    if (index < 0) {
      if (rows.length >= 20) {
        throw StateError('You can save up to 20 vehicles.');
      }
      rows.add(vehicle);
    } else {
      rows[index] = vehicle;
    }
    return _persist(
      Garage(
        vehicles: List.unmodifiable(rows),
        defaultId: garage.selected?.id ?? vehicle.id,
      ),
    );
  }

  Future<void> select(String id) {
    final garage = state.requireValue;
    if (!garage.vehicles.any((v) => v.id == id)) {
      throw StateError('Vehicle no longer exists.');
    }
    return _persist(Garage(vehicles: garage.vehicles, defaultId: id));
  }

  Future<void> remove(String id) {
    final garage = state.requireValue;
    final rows = garage.vehicles.where((v) => v.id != id).toList();
    return _persist(
      Garage(
        vehicles: List.unmodifiable(rows),
        defaultId:
            garage.defaultId == id
                ? (rows.isEmpty ? null : rows.first.id)
                : garage.defaultId,
      ),
    );
  }
}
