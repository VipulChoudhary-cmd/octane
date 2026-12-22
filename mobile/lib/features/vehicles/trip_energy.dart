import 'dart:math' as math;
import 'package:octane/features/directions/trip_station.dart';
import 'package:octane/features/vehicles/vehicle.dart';

class EnergyStop {
  const EnergyStop({
    required this.station,
    required this.distanceKm,
    required this.arrivalRangeKm,
    required this.addRangeKm,
    required this.accessAllowanceKm,
    this.backup,
  });
  final TripStation station;
  final TripStation? backup;
  final double distanceKm, arrivalRangeKm, addRangeKm, accessAllowanceKm;
}

class EnergyPlan {
  const EnergyPlan({
    required this.stops,
    required this.complete,
    required this.arrivalRangeKm,
    required this.routeKm,
    required this.travelKm,
    required this.consumptionUnits,
    required this.compatibleCount,
    required this.unlistedCount,
    this.gapAfterKm,
  });
  final List<EnergyStop> stops;
  final bool complete;
  final double arrivalRangeKm, routeKm, travelKm, consumptionUnits;
  final int compatibleCount, unlistedCount;
  final double? gapAfterKm;
}

bool stationMatchesVehicle(TripStation station, VehicleSpec spec) {
  if (spec.electric) {
    return station.isEv &&
        spec.connectors.isNotEmpty &&
        station.connectorCodes.any(spec.connectors.contains);
  }
  return station.isFuel && station.fuelCategories.contains(spec.energy);
}

/// A transparent range estimate, not a road-access or charger-availability claim.
/// Stop access includes 5 km contingency plus twice the mapped lateral offset.
EnergyPlan planTripEnergy({
  required VehicleSpec spec,
  required SavedVehicle vehicle,
  required double remainingRangeKm,
  required double routeKm,
  required List<TripStation> stations,
  double progressFraction = 0,
  double reservePercent = 15,
  double targetPercent = 100,
}) {
  if (![
        remainingRangeKm,
        routeKm,
        progressFraction,
        reservePercent,
        targetPercent,
        vehicle.rangeKm,
        vehicle.efficiency,
      ].every((n) => n.isFinite) ||
      remainingRangeKm < 0 ||
      routeKm < 0 ||
      vehicle.rangeKm <= 0 ||
      vehicle.efficiency <= 0 ||
      progressFraction < 0 ||
      progressFraction > 1 ||
      reservePercent < 5 ||
      reservePercent > 40 ||
      targetPercent > 100 ||
      targetPercent <= reservePercent) {
    throw const FormatException('Invalid trip energy settings');
  }
  final remainingRouteKm = routeKm * (1 - progressFraction);
  final reserve = vehicle.rangeKm * reservePercent / 100;
  final target = vehicle.rangeKm * targetPercent / 100;
  final candidates =
      stations
          .where(
            (s) =>
                s.routeFraction > progressFraction &&
                s.routeFraction < 1 &&
                stationMatchesVehicle(s, spec),
          )
          .toList()
        ..sort((a, b) => a.routeFraction.compareTo(b.routeFraction));
  final unknown =
      stations
          .where(
            (s) =>
                s.routeFraction > progressFraction &&
                (spec.electric
                    ? s.isEv && s.connectorCodes.isEmpty
                    : s.isFuel && s.fuelCategories.isEmpty),
          )
          .length;
  final stops = <EnergyStop>[];
  var position = 0.0, remaining = remainingRangeKm, accessTotal = 0.0;
  double distance(TripStation s) =>
      (s.routeFraction - progressFraction) * routeKm;
  double access(TripStation s) => 5 + s.offsetMeters * 2 / 1000;
  while (remainingRouteKm - position > remaining - reserve + .000001 &&
      stops.length < 20) {
    final reachable =
        candidates
            .where(
              (s) =>
                  distance(s) > position + .1 &&
                  distance(s) - position + access(s) <= remaining - reserve,
            )
            .toList();
    if (reachable.isEmpty) break;
    final primary = reachable.last;
    // Half of the access allowance is spent getting to the stop; the other
    // half remains to rejoin the route after topping up.
    final travel = distance(primary) - position + access(primary) / 2;
    final arrival = remaining - travel;
    // A stop must add range; never repeatedly recommend an unproductive stop.
    if (target <= arrival + .1) break;
    TripStation? backup;
    for (final other in reachable.reversed) {
      if (other.id != primary.id &&
          (distance(other) - distance(primary)).abs() > .2) {
        backup = other;
        break;
      }
    }
    stops.add(
      EnergyStop(
        station: primary,
        distanceKm: distance(primary),
        arrivalRangeKm: arrival,
        addRangeKm: target - arrival,
        accessAllowanceKm: access(primary),
        backup: backup,
      ),
    );
    accessTotal += access(primary);
    position = distance(primary);
    remaining = math.max(0.0, target - access(primary) / 2);
  }
  final arrival = remaining - (remainingRouteKm - position);
  final complete = arrival + .000001 >= reserve;
  return EnergyPlan(
    stops: List.unmodifiable(stops),
    complete: complete,
    arrivalRangeKm: arrival,
    routeKm: remainingRouteKm,
    travelKm: remainingRouteKm + accessTotal,
    consumptionUnits: (remainingRouteKm + accessTotal) / vehicle.efficiency,
    compatibleCount: candidates.length,
    unlistedCount: unknown,
    gapAfterKm: complete ? null : position + math.max(0, remaining - reserve),
  );
}
