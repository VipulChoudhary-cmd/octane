import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:octane/features/vehicles/trip_cost.dart';

String costRange(double amount, double low, double high) =>
    (high - low).abs() < .01
        ? '₹${amount.toStringAsFixed(0)}'
        : '₹${amount.toStringAsFixed(0)} · budget ₹${low.floor()}–₹${high.ceil()}';

class EnergyRateView extends StatelessWidget {
  const EnergyRateView({required this.rate, required this.unit, super.key});
  final EnergyRate rate;
  final String unit;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('${rate.label}: ₹${rate.amount.toStringAsFixed(2)}/$unit'),
      if (rate.high - rate.low > .01)
        Text(
          'Planning range: ₹${rate.low.toStringAsFixed(2)}–₹${rate.high.toStringAsFixed(2)}/$unit',
        ),
      Text('${rate.area} · ${rate.source} · dated ${rate.day}'),
      if (rate.url.isNotEmpty)
        TextButton(
          onPressed: () async {
            try {
              await launchUrl(
                Uri.parse(rate.url),
                mode: LaunchMode.externalApplication,
              );
            } catch (_) {}
          },
          child: const Text('View price source'),
        ),
    ],
  );
}

class TripCostView extends StatelessWidget {
  const TripCostView({
    required this.cost,
    required this.unit,
    required this.electric,
    required this.complete,
    super.key,
  });
  final TripCost cost;
  final String unit;
  final bool electric, complete;
  @override
  Widget build(BuildContext context) => Card.outlined(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Estimated trip energy cost',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            costRange(cost.amount, cost.low, cost.high),
            key: const Key('trip-cost-total'),
          ),
          Text(
            'For ${cost.units.toStringAsFixed(1)} $unit on the remaining route and planned access allowances. Includes the value of energy already in your vehicle.',
          ),
          const SizedBox(height: 8),
          Text(
            'Planned top-ups: ${costRange(cost.purchaseAmount, cost.purchaseLow, cost.purchaseHigh)}',
            key: const Key('trip-cost-purchases'),
          ),
          Text(
            cost.stops.isEmpty
                ? 'No purchase is planned with your current level and reserve.'
                : 'Purchases at the suggested stops; extra energy may remain at arrival. This is separate from trip energy consumed.',
          ),
          if (!complete)
            const Text(
              'Stop coverage is incomplete. The trip estimate assumes energy can be obtained; listed top-ups may not cover the whole journey.',
            ),
          if (electric)
            const Text(
              'Includes a 10% charging-loss planning allowance. Actual charging losses vary.',
            ),
          const SizedBox(height: 8),
          EnergyRateView(rate: cost.initialRate, unit: unit),
          const Text(
            'Budget ranges are planning assumptions, not guaranteed price bounds. Published area rates are references, not quotes for every station. Tolls, parking, idle/session fees, unlisted taxes and premium fuel surcharges are excluded.',
          ),
        ],
      ),
    ),
  );
}
