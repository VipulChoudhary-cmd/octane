import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/features/directions/navigation_controller.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/vehicles/vehicle.dart';
import 'package:octane/features/auth/auth_controller.dart';

class EnergySession {
  const EnergySession({
    required this.vehicle,
    required this.spec,
    required this.remainingKm,
    required this.reservePercent,
    required this.targetPercent,
    this.price,
    this.needsLevel = false,
  });
  final SavedVehicle vehicle;
  final VehicleSpec spec;
  final double remainingKm, reservePercent, targetPercent;
  final double? price;
  final bool needsLevel;
  EnergySession copy({double? remainingKm, bool? needsLevel}) => EnergySession(
    vehicle: vehicle,
    spec: spec,
    remainingKm: remainingKm ?? this.remainingKm,
    reservePercent: reservePercent,
    targetPercent: targetPercent,
    price: price,
    needsLevel: needsLevel ?? this.needsLevel,
  );
}

final tripEnergyProvider = StateNotifierProvider.autoDispose
    .family<TripEnergyController, EnergySession?, String>((ref, id) {
      ref.watch(authControllerProvider.select((s) => s.userId));
      final controller = TripEnergyController();
      ref.listen(
        navigationProvider(id),
        (_, next) => controller.progress(next),
      );
      return controller;
    });

class TripEnergyController extends StateNotifier<EnergySession?> {
  TripEnergyController() : super(null);
  DrivingRoute? _route;
  double _along = 0;
  void configure({
    required SavedVehicle vehicle,
    required VehicleSpec spec,
    required double levelPercent,
    required double reservePercent,
    required double targetPercent,
    double? price,
    NavigationState navigation = const NavigationState(),
  }) {
    if (![
          levelPercent,
          reservePercent,
          targetPercent,
        ].every((n) => n.isFinite) ||
        levelPercent < 0 ||
        levelPercent > 100 ||
        reservePercent < 5 ||
        reservePercent > 40 ||
        targetPercent <= reservePercent ||
        targetPercent > 100 ||
        (price != null && (!price.isFinite || price <= 0 || price > 10000))) {
      throw const FormatException('Invalid energy settings');
    }
    _route = navigation.route;
    _along = (_route?.distanceMeters ?? 0) * navigation.progressFraction / 1000;
    state = EnergySession(
      vehicle: vehicle,
      spec: spec,
      remainingKm: vehicle.rangeKm * levelPercent / 100,
      reservePercent: reservePercent,
      targetPercent: targetPercent,
      price: price,
    );
  }

  void progress(NavigationState navigation) {
    final current = state;
    if (current == null) return;
    if (navigation.phase == NavigationPhase.paused) {
      if (!current.needsLevel) state = current.copy(needsLevel: true);
      return;
    }
    final route = navigation.route;
    if (route == null || navigation.rerouting || navigation.guidanceHeld) {
      return;
    }
    final along = route.distanceMeters * navigation.progressFraction / 1000;
    if (route != _route) {
      _route = route;
      _along = along;
      return;
    }
    final travelled = math.max(0.0, along - _along);
    _along = math.max(_along, along);
    if (travelled > 0) {
      state = current.copy(
        remainingKm: math.max(0.0, current.remainingKm - travelled),
      );
    }
  }

  void requireLevel() {
    if (state != null) state = state!.copy(needsLevel: true);
  }
}
