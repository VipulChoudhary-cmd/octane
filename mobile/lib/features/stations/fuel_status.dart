import 'package:flutter/material.dart';
import 'package:octane/core/theme/app_colors.dart';
import 'package:octane/core/theme/app_theme.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/discovery_format.dart';

Signal fuelSignal(StationFuel fuel) {
  if (fuel.freshness == 'STALE' || fuel.freshness == 'AGING') {
    return Signal.caution;
  }
  return switch (fuel.availability) {
    FuelAvailability.available => Signal.positive,
    FuelAvailability.unavailable => Signal.danger,
    FuelAvailability.limited => Signal.caution,
    FuelAvailability.unknown => Signal.neutral,
  };
}

class FuelStatus extends StatelessWidget {
  const FuelStatus(
    this.fuel, {
    this.policy,
    this.detailed = false,
    this.compact = false,
    this.selected = false,
    super.key,
  });
  final StationFuel fuel;
  final NearbyStations? policy;
  final bool detailed, compact, selected;
  @override
  Widget build(BuildContext context) {
    final tone = fuelSignal(fuel);
    final color = tone.of(context);
    final text = Theme.of(context).textTheme;
    final label = availabilityLabel(fuel.availability);
    final stale = fuel.freshness == 'STALE' || fuel.freshness == 'AGING';
    final age = formatFreshness(fuel, now: policy?.evaluatedAt, policy: policy);
    final icon =
        stale
            ? Icons.schedule_rounded
            : switch (fuel.availability) {
              FuelAvailability.available => Icons.check_circle_rounded,
              FuelAvailability.unavailable => Icons.cancel_rounded,
              FuelAvailability.limited => Icons.warning_amber_rounded,
              FuelAvailability.unknown => Icons.help_outline_rounded,
            };
    return MergeSemantics(
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: Space.xs),
        padding: EdgeInsets.all(compact ? Space.sm : Space.md),
        decoration: BoxDecoration(
          color: tone.marker.withValues(alpha: 0.10),
          borderRadius: const BorderRadius.all(Design.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${selected ? '✓ ' : ''}${fuel.name}',
                  style: text.titleMedium,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: color, size: Design.smallIcon),
                    const SizedBox(width: Space.xs),
                    Flexible(
                      child: Text(
                        compact && fuel.reportedAt != null
                            ? 'Last reported ${label.toLowerCase()}'
                            : label,
                        style: Design.status.copyWith(color: color),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (fuel.administrative)
              Text(
                'Administrator update · no GPS verification',
                style: text.labelMedium,
              ),
            if (detailed && fuel.reportedAt != null)
              Text(
                fuel.reportedAt!.toLocal().toString().split('.').first,
                style: text.bodySmall,
              ),
            const SizedBox(height: Space.xs),
            Text(
              '$age${detailed && fuel.freshness != null
                  ? '\nFreshness: ${fuel.freshness}'
                  : stale && !age.toUpperCase().contains(fuel.freshness!)
                  ? ' · ${fuel.freshness}'
                  : ''}',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
