import 'package:flutter/material.dart';
import 'package:octane/features/stations/station.dart';

class StationVerificationLabel extends StatelessWidget {
  const StationVerificationLabel({required this.station, super.key});
  final FuelStation station;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      station.verified
          ? station.verificationLabel
          : '${station.verificationLabel} · Location and existence await review.',
      style: TextStyle(color: station.verified ? Colors.green : Colors.orange),
    ),
  );
}
