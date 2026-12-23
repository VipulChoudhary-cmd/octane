import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:uuid/uuid.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/directions_screen.dart';
import 'package:octane/features/stations/station.dart';

Future<void> openTripDestination(
  BuildContext context,
  WidgetRef ref,
  LatLng point,
  String name,
) async {
  final id = const Uuid().v4();
  final repository = ref.read(directionsRepositoryProvider);
  repository.registerTrip(id, point);
  try {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        builder:
            (_) => DirectionsScreen(
              station: FuelStation(
                id: id,
                name: name,
                brand: '',
                latitude: point.latitude,
                longitude: point.longitude,
                distanceMeters: 0,
                verificationStatus: 'TRIP_DESTINATION',
                fuels: const [],
              ),
            ),
      ),
    );
  } finally {
    repository.unregisterTrip(id);
  }
}
