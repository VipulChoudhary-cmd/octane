import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/station.dart';

class StationTypeFilter extends ConsumerWidget {
  const StationTypeFilter({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = ref.watch(nearbyControllerProvider).filters;
    void select(bool ev) {
      if (filters.evOnly == ev) return;
      ref
          .read(nearbyControllerProvider.notifier)
          .setFilters(
            filters.copyWith(
              evOnly: ev,
              fuelIds: ev ? [] : filters.fuelIds,
              clearAvailability: ev,
            ),
          );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('All stations'),
            selected: !filters.evOnly,
            onSelected: (_) => select(false),
          ),
          ChoiceChip(
            avatar: const Icon(Icons.ev_station, size: 18),
            label: const Text('EV charging'),
            selected: filters.evOnly,
            onSelected: (_) => select(true),
          ),
        ],
      ),
    );
  }
}

class EvChargingDetails extends StatelessWidget {
  const EvChargingDetails({required this.station, super.key});
  final FuelStation station;
  @override
  Widget build(BuildContext context) {
    if (!station.isEv) return const SizedBox.shrink();
    final info = station.charging;
    final connectors = info?.connectors ?? const <ChargingConnector>[];
    return Card.filled(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('EV charging', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (connectors.isEmpty)
              const Text('Connector details are not mapped for this location.'),
            for (final connector in connectors)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  [
                    connector.label,
                    if (connector.count != null)
                      '${connector.count} mapped connector${connector.count == 1 ? '' : 's'}',
                    if (connector.outputKw != null)
                      '${_power(connector.outputKw!)} kW',
                  ].join(' · '),
                ),
              ),
            if (info?.openingHours != null)
              Text('Mapped hours: ${info!.openingHours}'),
            if (info?.access != null) Text('Access: ${_access(info!.access!)}'),
            if (info?.fee != null) Text('Charging fee: ${_fee(info!.fee!)}'),
            if (info?.network != null) Text('Network: ${info!.network}'),
            if (info?.pricing != null)
              Text('Listed price (snapshot): ${info!.pricing}'),
            if (info?.snapshotDate != null)
              Text('Directory snapshot: ${info!.snapshotDate}'),
            if (info?.sourceUpdatedAt != null)
              Text(
                'Latest source update: ${info!.sourceUpdatedAt!.split('T').first}',
              ),
            if (info != null && info.listedBy.isNotEmpty)
              Text('Listed by: ${info.listedBy.join(', ')}'),
            const SizedBox(height: 8),
            const Text(
              'Mapped connector details are not live availability. Check your vehicle’s connector and the operator before charging.',
            ),
            if (info?.source != null)
              Text(
                'Source: ${info!.source}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (info != null && info.attributions.isNotEmpty)
              TextButton(
                onPressed:
                    () => showDialog<void>(
                      context: context,
                      builder:
                          (dialog) => AlertDialog(
                            title: const Text('Sources & data licences'),
                            content: SingleChildScrollView(
                              child: SelectableText(
                                info.attributions
                                    .map(
                                      (a) =>
                                          '${a['attribution']}\n${a['license']}\n${a['source_url']}\n${a['license_url']}',
                                    )
                                    .join('\n\n'),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialog),
                                child: const Text('Close'),
                              ),
                            ],
                          ),
                    ),
                child: const Text('Sources & data licences'),
              ),
          ],
        ),
      ),
    );
  }

  String _power(double value) =>
      value == value.roundToDouble()
          ? value.toInt().toString()
          : value.toStringAsFixed(1);
  String _access(String value) => switch (value) {
    'yes' => 'Public',
    'customers' => 'Customers only',
    'private' => 'Private',
    'no' => 'No public access',
    _ => value,
  };
  String _fee(String value) => switch (value) {
    'yes' => 'Applies',
    'no' => 'Mapped as no fee',
    _ => value,
  };
}
