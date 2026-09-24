import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:octane/core/theme/app_colors.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/report_availability_sheet.dart';

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  MapLibreMapController? _mapController;
  String? _drawnFor;
  bool _styleReady = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(mapControllerProvider.notifier).load());
  }

  void _onMapCreated(MapLibreMapController controller) {
    _mapController = controller;
    controller.onCircleTapped.add((circle) {
      final stationId = circle.data?['station_id'] as String?;
      final data = ref.read(mapControllerProvider).valueOrNull;
      if (stationId != null && data != null) {
        final matches =
            data.nearby.stations.where((item) => item.id == stationId);
        final station = matches.isEmpty ? null : matches.first;
        if (station != null) _showStation(station);
      }
    });
    _syncMap();
  }

  void _onStyleLoaded() {
    _styleReady = true;
    // MapLibre reloads the style after Android activity recreation; its annotations
    // are cleared even when the map data key itself has not changed.
    _drawnFor = null;
    _syncMap();
  }

  Future<void> _syncMap() async {
    final controller = _mapController;
    final data = ref.read(mapControllerProvider).valueOrNull;
    if (controller == null || !_styleReady || data == null) return;
    final mapKey = '${data.location.latitude},${data.location.longitude}:'
        '${data.nearby.stations.map((station) => station.id).join(',')}';
    if (_drawnFor == mapKey) return;
    _drawnFor = mapKey;
    await controller.animateCamera(CameraUpdate.newLatLngZoom(
      LatLng(data.location.latitude, data.location.longitude),
      EnvConfig.initialZoom,
    ));
    await controller.clearCircles();
    final markerColor =
        '#${AppColors.primary.value.toRadixString(16).padLeft(8, '0').substring(2)}';
    for (final station in data.nearby.stations) {
      await controller.addCircle(
        CircleOptions(
          geometry: LatLng(station.latitude, station.longitude),
          circleRadius: 9,
          circleColor: markerColor,
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2,
        ),
        {'station_id': station.id},
      );
    }
  }

  void _showStation(FuelStation station) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.darkSurface,
      builder: (context) => _StationDetails(station: station),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(mapControllerProvider);
    ref.listen(mapControllerProvider, (_, next) {
      if (next.hasValue) _syncMap();
    });
    final data = state.valueOrNull;
    final cameraTarget = data == null
        ? const LatLng(EnvConfig.initialLatitude, EnvConfig.initialLongitude)
        : LatLng(data.location.latitude, data.location.longitude);

    return Stack(
      children: [
        MapLibreMap(
          styleString: EnvConfig.mapStyleUrl,
          initialCameraPosition:
              CameraPosition(target: cameraTarget, zoom: EnvConfig.initialZoom),
          onMapCreated: _onMapCreated,
          onStyleLoadedCallback: _onStyleLoaded,
          myLocationEnabled: data != null,
          trackCameraPosition: true,
          compassEnabled: true,
          attributionButtonPosition: AttributionButtonPosition.bottomRight,
        ),
        if (state.isLoading)
          const Center(
              child: CircularProgressIndicator(color: AppColors.primary)),
        if (state.hasError)
          _StatusCard(
            icon: Icons.location_off,
            message: _friendlyError(state.error!),
            action: 'Try again',
            onPressed: () => ref.read(mapControllerProvider.notifier).load(),
          ),
        if (data != null && data.nearby.stations.isEmpty)
          _StatusCard(
            icon: Icons.local_gas_station_outlined,
            message: 'No fuel stations found nearby.',
            action: 'Refresh',
            onPressed: () => ref.read(mapControllerProvider.notifier).load(),
          ),
        Positioned(
          top: 12,
          right: 12,
          child: FloatingActionButton.small(
            heroTag: 'refresh-map',
            backgroundColor: AppColors.darkSurface,
            foregroundColor: Colors.white,
            onPressed: () => ref.read(mapControllerProvider.notifier).load(),
            child: const Icon(Icons.refresh),
          ),
        ),
      ],
    );
  }

  String _friendlyError(Object error) {
    final message = error.toString();
    if (message.contains('permanently denied')) {
      return 'Location access is blocked. Enable it in your device settings to find nearby stations.';
    }
    if (message.contains('permissions are denied')) {
      return 'Location permission is needed to find nearby stations.';
    }
    if (message.contains('disabled on device'))
      return 'Turn on device location to find nearby stations.';
    return 'Could not load your location or nearby stations. Check your connection and retry.';
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard(
      {required this.icon,
      required this.message,
      required this.action,
      required this.onPressed});
  final IconData icon;
  final String message;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
        child: Card(
          margin: const EdgeInsets.all(24),
          color: AppColors.darkSurface,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 36, color: AppColors.primary),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: onPressed, child: Text(action)),
            ]),
          ),
        ),
      );
}

class _StationDetails extends StatefulWidget {
  const _StationDetails({required this.station});
  final FuelStation station;

  @override
  State<_StationDetails> createState() => _StationDetailsState();
}

class _StationDetailsState extends State<_StationDetails> {
  late FuelStation _station = widget.station;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_station.name,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                    '${_station.brand}  ·  ${_distance(_station.distanceMeters)} away'),
                const SizedBox(height: 14),
                Text('Fuel availability',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (_station.fuels.isEmpty)
                  const Text('Fuel information is not available.'),
                ..._station.fuels.map((fuel) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.local_gas_station,
                          color: _statusColor(fuel.availability)),
                      title: Text(fuel.name),
                      subtitle: Text(_freshnessText(fuel)),
                      trailing: Text(_statusText(fuel.availability)),
                    )),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final updated = await showModalBottomSheet<FuelStation>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: AppColors.darkSurface,
                        builder: (context) =>
                            ReportAvailabilitySheet(station: _station),
                      );
                      if (updated != null && mounted) {
                        setState(() => _station = updated);
                      }
                    },
                    icon: const Icon(Icons.edit_location_alt),
                    label: const Text('Report availability'),
                  ),
                ),
              ]),
        ),
      );

  static String _distance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';

  static String _statusText(FuelAvailability status) => switch (status) {
        FuelAvailability.available => 'Available',
        FuelAvailability.unavailable => 'Unavailable',
        FuelAvailability.limited => 'Limited',
        FuelAvailability.unknown => 'Unknown',
      };

  static Color _statusColor(FuelAvailability status) => switch (status) {
        FuelAvailability.available => AppColors.statusAvailable,
        FuelAvailability.unavailable => AppColors.statusUnavailable,
        FuelAvailability.limited => AppColors.statusLimited,
        FuelAvailability.unknown => AppColors.statusUnknown,
      };

  static String _freshnessText(StationFuel fuel) {
    if (fuel.freshness == null || fuel.reportedAt == null)
      return 'No recent reports';
    return '${fuel.freshness!.toLowerCase()} · ${fuel.reportedAt!.toLocal().toString().substring(0, 16)}';
  }
}
