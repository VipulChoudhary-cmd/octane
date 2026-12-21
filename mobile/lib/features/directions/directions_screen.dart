import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/stations/station.dart';

typedef DirectionsMapBuilder = Widget Function(DrivingRoute route);
final directionsMapBuilderProvider = Provider<DirectionsMapBuilder>(
  (ref) => (route) => _RouteMap(route: route),
);

class DirectionsScreen extends ConsumerWidget {
  const DirectionsScreen({required this.station, super.key});
  final FuelStation station;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(directionsProvider(station.id));
    final controller = ref.read(directionsProvider(station.id).notifier);
    final route = state.route;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Directions'),
        actions: [
          IconButton(
            tooltip: 'Copy station coordinates',
            icon: const Icon(Icons.copy),
            onPressed: () => _copyCoordinates(context),
          ),
          IconButton(
            tooltip: 'Refresh from my location',
            icon: const Icon(Icons.my_location),
            onPressed: state.busy || state.waiting ? null : controller.refresh,
          ),
        ],
      ),
      body: LayoutBuilder(
        builder:
            (context, constraints) => SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.busy) const LinearProgressIndicator(),
                  if (route != null)
                    SizedBox(
                      height:
                          (constraints.maxHeight * .56)
                              .clamp(220, 520)
                              .toDouble(),
                      child: ref.watch(directionsMapBuilderProvider)(route),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          station.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        const Text('Driving route preview'),
                        if (state.busy)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              state.findingLocation
                                  ? 'Finding your current location…'
                                  : 'Calculating the road route…',
                            ),
                          ),
                        if (state.error != null) ...[
                          const SizedBox(height: 12),
                          if (route != null)
                            const Text(
                              'Could not refresh. The previous route is shown.',
                            ),
                          Text(state.error!),
                          Wrap(
                            spacing: 12,
                            children: [
                              FilledButton(
                                onPressed:
                                    state.busy || state.waiting
                                        ? null
                                        : controller.refresh,
                                child: Text(
                                  state.waiting
                                      ? 'Please wait before retrying'
                                      : 'Retry directions',
                                ),
                              ),
                              if (state.locationError)
                                const TextButton(
                                  onPressed: Geolocator.openAppSettings,
                                  child: Text('Location permissions'),
                                ),
                            ],
                          ),
                        ],
                        if (route != null) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 28,
                            runSpacing: 12,
                            children: [
                              _Measurement(
                                label: 'Road distance',
                                value: routeDistance(route.distanceMeters),
                              ),
                              _Measurement(
                                label: 'Estimated time',
                                value: routeDuration(route.durationSeconds),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Time estimate without live traffic. This preview does not provide turn-by-turn navigation.',
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Blue: starting point · Red: station. The route ends on the nearest mapped road; check the station entrance on arrival.',
                          ),
                        ],
                        const SizedBox(height: 16),
                        Text(
                          'Routing: FOSSGIS / OSRM · © OpenStreetMap contributors',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Your starting point and station coordinates are sent to the routing service to calculate this route.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        TextButton(
                          onPressed: () => _openMapIssue(context),
                          child: const Text('Report a map issue'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }

  Future<void> _openMapIssue(BuildContext context) async {
    try {
      if (await launchUrl(
        Uri.parse('https://www.openstreetmap.org/fixthemap'),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the map issue page.')),
      );
    }
  }

  Future<void> _copyCoordinates(BuildContext context) async {
    try {
      await Clipboard.setData(
        ClipboardData(text: '${station.latitude},${station.longitude}'),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Station coordinates copied')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not copy station coordinates.')),
        );
      }
    }
  }
}

class _Measurement extends StatelessWidget {
  const _Measurement({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      Text(value, style: Theme.of(context).textTheme.headlineSmall),
    ],
  );
}

class _RouteMap extends StatefulWidget {
  const _RouteMap({required this.route});
  final DrivingRoute route;
  @override
  State<_RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<_RouteMap> {
  MapLibreMapController? _map;
  bool _ready = false, _drawing = false, _pending = false, _failed = false;
  @override
  void didUpdateWidget(covariant _RouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route != widget.route) unawaited(_draw());
  }

  Future<void> _draw() async {
    if (_drawing) {
      _pending = true;
      return;
    }
    if (_map == null || !_ready || !mounted) return;
    _drawing = true;
    try {
      do {
        _pending = false;
        final map = _map!;
        final route = widget.route;
        await map.clearLines();
        if (!mounted || map != _map) return;
        await map.clearCircles();
        await map.addLine(
          LineOptions(
            geometry: route.points,
            lineColor: '#1565C0',
            lineWidth: 5,
            lineOpacity: .9,
            lineJoin: 'round',
          ),
        );
        if (!mounted || map != _map) return;
        await map.addCircle(
          CircleOptions(
            geometry: route.origin,
            circleColor: '#1565C0',
            circleRadius: 7,
            circleStrokeColor: '#FFFFFF',
            circleStrokeWidth: 2,
          ),
        );
        await map.addCircle(
          CircleOptions(
            geometry: route.destination,
            circleColor: '#C62828',
            circleRadius: 8,
            circleStrokeColor: '#FFFFFF',
            circleStrokeWidth: 2,
          ),
        );
        if (!mounted || map != _map) return;
        final points = [...route.points, route.origin, route.destination];
        double minLat = points.first.latitude, maxLat = minLat;
        double minLon = points.first.longitude, maxLon = minLon;
        for (final point in points) {
          minLat = math.min(minLat, point.latitude);
          maxLat = math.max(maxLat, point.latitude);
          minLon = math.min(minLon, point.longitude);
          maxLon = math.max(maxLon, point.longitude);
        }
        if (maxLat - minLat < .0001 && maxLon - minLon < .0001) {
          await map.animateCamera(
            CameraUpdate.newLatLngZoom(route.destination, 16),
          );
        } else {
          await map.animateCamera(
            CameraUpdate.newLatLngBounds(
              LatLngBounds(
                southwest: LatLng(minLat, minLon),
                northeast: LatLng(maxLat, maxLon),
              ),
              left: 36,
              top: 36,
              right: 36,
              bottom: 36,
            ),
          );
        }
      } while (_pending && mounted);
      if (mounted) setState(() => _failed = false);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _drawing = false;
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      MapLibreMap(
        styleString: EnvConfig.mapStyleUrl,
        initialCameraPosition: CameraPosition(
          target: widget.route.destination,
          zoom: 12,
        ),
        onMapCreated: (map) {
          _map = map;
          _ready = false;
        },
        onStyleLoadedCallback: () {
          _ready = true;
          unawaited(_draw());
        },
        compassEnabled: true,
        attributionButtonPosition: AttributionButtonPosition.bottomRight,
      ),
      Positioned(
        top: 8,
        right: 8,
        child: FloatingActionButton.small(
          heroTag: null,
          tooltip: 'Fit route',
          onPressed: _ready ? _draw : null,
          child: const Icon(Icons.fit_screen),
        ),
      ),
      if (_failed)
        Positioned(
          left: 8,
          right: 8,
          bottom: 36,
          child: Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Map could not be drawn. Distance and time remain available.',
              ),
            ),
          ),
        ),
    ],
  );
}
