import 'package:octane/core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:octane/features/stations/station.dart';

class StationVerificationLabel extends StatelessWidget {
  const StationVerificationLabel({required this.station, super.key});
  final FuelStation station;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          station.verified ? Icons.verified_rounded : Icons.pending_outlined,
          size: 18,
          color: (station.verified ? Signal.positive : Signal.caution).of(
            context,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            station.verified
                ? station.verificationLabel
                : '${station.verificationLabel} · Location and existence await review.',
            style: Theme.of(context).textTheme.bodySmall!.copyWith(
              color: (station.verified ? Signal.positive : Signal.caution).of(
                context,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
