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
import 'package:octane/features/directions/navigation_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/directions/trip_station.dart';
import 'package:octane/features/directions/trip_stations.dart';
import 'package:octane/features/stations/osm_attribution.dart';
import 'package:octane/features/directions/navigation_map_camera.dart';
import 'package:octane/features/vehicles/trip_planner_screen.dart';

typedef DirectionsMapBuilder = Widget Function(DrivingRoute route);
final directionsMapBuilderProvider = Provider<DirectionsMapBuilder>(
  (ref) => (route) => _RouteMap(route: route),
);

class DirectionsScreen extends ConsumerStatefulWidget {
  const DirectionsScreen({required this.station, super.key});
  final FuelStation station;
  @override
  ConsumerState<DirectionsScreen> createState() => _DirectionsScreenState();
}

class _DirectionsScreenState extends ConsumerState<DirectionsScreen>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  FuelStation get station => widget.station;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      ref.read(navigationProvider(station.id).notifier).pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(directionsProvider(station.id));
    final controller = ref.read(directionsProvider(station.id).notifier);
    final navigation = ref.watch(navigationProvider(station.id));
    final navigating = navigation.phase != NavigationPhase.idle;
    final route = navigation.route ?? state.route;
    ref.listen(navigationProvider(station.id), (previous, next) {
      if (previous?.phase != next.phase && next.phase != NavigationPhase.idle) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients) {
            unawaited(
              _scroll.animateTo(
                0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
              ),
            );
          }
        });
      }
    });
    return Scaffold(
      appBar: AppBar(
        title: Text(
          station.verificationStatus == 'TRIP_DESTINATION'
              ? 'Trip directions'
              : 'Directions',
        ),
        actions: [
          IconButton(
            tooltip: 'Copy station coordinates',
            icon: const Icon(Icons.copy),
            onPressed: () => _copyCoordinates(context),
          ),
          IconButton(
            tooltip: 'Refresh from my location',
            icon: const Icon(Icons.my_location),
            onPressed:
                state.busy || state.waiting || navigating
                    ? null
                    : controller.refresh,
          ),
        ],
      ),
      body: LayoutBuilder(
        builder:
            (context, constraints) => SingleChildScrollView(
              controller: _scroll,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.busy) const LinearProgressIndicator(),
                  if (navigating) _NavigationPanel(stationId: station.id),
                  if (navigating && route != null) TripStopsPanel(route: route),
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
                        if (!navigating && route != null)
                          TripStopsPanel(route: route),
                        if (route != null) TripEnergyPanel(route: route),
                        Text(
                          station.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          navigating
                              ? 'Driving navigation'
                              : 'Driving route preview',
                        ),
                        if (!navigating &&
                            route != null &&
                            route.steps.isNotEmpty)
                          FilledButton.icon(
                            onPressed:
                                state.busy || state.waiting
                                    ? null
                                    : () {
                                      ref
                                          .read(
                                            navigationProvider(
                                              station.id,
                                            ).notifier,
                                          )
                                          .start();
                                    },
                            icon: const Icon(Icons.navigation),
                            label: const Text('Start navigation'),
                          ),
                        if (state.busy)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              state.findingLocation
                                  ? 'Finding your current location…'
                                  : 'Calculating the road route…',
                            ),
                          ),
                        if (!navigating && state.error != null) ...[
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
                        if (route != null && !navigating) ...[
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
                            'Time estimate without live traffic. Start navigation for spoken turns and automatic rerouting while this screen is open.',
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Blue: starting point · Green: current GPS position during navigation · Red: station. The route ends on a mapped road; check the station entrance on arrival.',
                          ),
                        ],
                        const SizedBox(height: 16),
                        Text(
                          'Routing: FOSSGIS / OSRM · © OpenStreetMap contributors',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const OsmAttribution(),
                        const SizedBox(height: 4),
                        Text(
                          'Your starting point and station coordinates are sent to the routing service when calculating or recalculating a route. Live progress stays on your phone.',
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

class _NavigationPanel extends ConsumerWidget {
  const _NavigationPanel({required this.stationId});
  final String stationId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(navigationProvider(stationId));
    final controller = ref.read(navigationProvider(stationId).notifier);
    final next =
        state.route == null ? null : state.route!.steps[state.nextStep];
    final eta = DateTime.now().add(
      Duration(seconds: state.remainingSeconds.ceil()),
    );
    return Material(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (state.phase == NavigationPhase.starting || state.rerouting)
              const LinearProgressIndicator(),
            if (state.running && !state.guidanceHeld && next != null)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_turnIcon(next), size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${routeDistance(state.turnMeters)} · ${next.type == 'arrive' ? 'Approach the end of the route' : next.instruction}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
            if (state.message != null) Text(state.message!),
            if (state.running) ...[
              const SizedBox(height: 8),
              Text(
                '${routeDistance(state.remainingMeters)} remaining · ${routeDuration(state.remainingSeconds)}${state.guidanceHeld ? ' (last route estimate)' : ''}',
              ),
              if (!state.guidanceHeld)
                Text(
                  'Estimated arrival ${TimeOfDay.fromDateTime(eta).format(context)} · No live traffic',
                ),
              if (!state.voiceAvailable)
                const Text(
                  'Voice unavailable. Install an offline English voice in Android text-to-speech settings; visual guidance remains available.',
                ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (state.running) ...[
                  IconButton(
                    tooltip: state.muted ? 'Unmute guidance' : 'Mute guidance',
                    onPressed: controller.toggleMute,
                    icon: Icon(
                      state.muted ? Icons.volume_off : Icons.volume_up,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Repeat instruction',
                    onPressed:
                        state.guidanceHeld ||
                                state.muted ||
                                !state.voiceAvailable
                            ? null
                            : controller.repeatInstruction,
                    icon: const Icon(Icons.replay),
                  ),
                  TextButton(
                    onPressed:
                        () => controller.pause(
                          'Navigation paused. Tap Resume navigation when ready.',
                        ),
                    child: const Text('Pause'),
                  ),
                ],
                if (state.phase == NavigationPhase.paused)
                  FilledButton(
                    onPressed: controller.start,
                    child: const Text('Resume navigation'),
                  ),
                TextButton(
                  onPressed: controller.stop,
                  child: Text(
                    state.phase == NavigationPhase.arrived
                        ? 'Done'
                        : 'Stop navigation',
                  ),
                ),
              ],
            ),
            const Text(
              'Navigation pauses when Octane leaves the foreground. Keep this screen open.',
            ),
          ],
        ),
      ),
    );
  }

  IconData _turnIcon(NavigationStep step) {
    if (step.type == 'arrive') return Icons.flag;
    if (step.modifier == 'uturn') return Icons.u_turn_left;
    if (step.type.contains('roundabout') || step.type.contains('rotary')) {
      return Icons.roundabout_left;
    }
    if (step.modifier.contains('left')) return Icons.turn_left;
    if (step.modifier.contains('right')) return Icons.turn_right;
    return Icons.straight;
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

class _RouteMap extends ConsumerStatefulWidget {
  const _RouteMap({required this.route});
  final DrivingRoute route;
  @override
  ConsumerState<_RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends ConsumerState<_RouteMap> {
  MapLibreMapController? _map;
  Circle? _liveMarker;
  List<Circle> _stopMarkers = [];
  final Map<String, TripStation> _stopByMarker = {};
  DrivingRoute? _markedRoute;
  String _markedIds = '';
  bool _updatingMarker = false, _pendingMarker = false;
  final _camera = NavigationMapCamera();
  bool _ready = false, _drawing = false, _pending = false, _failed = false;
  @override
  void didUpdateWidget(covariant _RouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route != widget.route) unawaited(_draw());
  }

  Future<void> _draw() async {
    if (_drawing || _updatingMarker) {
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
        _liveMarker = null;
        _stopMarkers = [];
        _stopByMarker.clear();
        _markedRoute = null;
        _markedIds = '';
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
        final navigation = ref.read(navigationProvider(route.stationId));
        if (_camera.takeInitialFit(
          navigating: navigation.phase != NavigationPhase.idle,
        )) {
          await _fitRoute();
        }
      } while (_pending && mounted);
      if (mounted) setState(() => _failed = false);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _drawing = false;
      if (mounted) unawaited(_updatePosition());
    }
  }

  Future<void> _fitRoute() async {
    final map = _map;
    if (map == null || !_ready || !mounted) return;
    final route = widget.route;
    try {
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
    } catch (_) {
      // Camera failure must not stop route drawing or guidance.
    }
  }

  void _browseMap() {
    if (_camera.following && mounted) setState(_camera.browse);
  }

  Future<void> _updatePosition() async {
    if (_updatingMarker || _drawing) {
      _pendingMarker = true;
      return;
    }
    if (!mounted || !_ready || _map == null) return;
    _updatingMarker = true;
    try {
      do {
        _pendingMarker = false;
        final state = ref.read(navigationProvider(widget.route.stationId));
        await _updateTripMarkers(state);
        if (!mounted) return;
        final position = state.position;
        if (position == null || !state.running) {
          if (_liveMarker != null) {
            await _map!.removeCircle(_liveMarker!);
            _liveMarker = null;
          }
          break;
        }
        final options = CircleOptions(
          geometry: position,
          circleColor: '#008A38',
          circleRadius: 8,
          circleStrokeWidth: 3,
          circleStrokeColor: '#FFFFFF',
        );
        if (_liveMarker == null) {
          _liveMarker = await _map!.addCircle(options);
        } else {
          await _map!.updateCircle(_liveMarker!, options);
        }
        if (!mounted) return;
        final update = _camera.forPosition(state);
        if (update != null) await _map!.moveCamera(update);
      } while (_pendingMarker && mounted);
    } catch (_) {
      /* Route measurements and guidance remain usable. */
    } finally {
      _updatingMarker = false;
      if (_pending && mounted) unawaited(_draw());
    }
  }

  Future<void> _updateTripMarkers(NavigationState state) async {
    final map = _map;
    if (map == null || !mounted) return;
    final route = widget.route;
    final stations = upcomingTripMapStations(route, state);
    final ids = stations.map((s) => s.id).join('|');
    if (_markedRoute == route && ids == _markedIds) return;
    if (_stopMarkers.isNotEmpty) await map.removeCircles(_stopMarkers);
    _stopMarkers = [];
    _stopByMarker.clear();
    if (!mounted || map != _map) return;
    final markers =
        stations.isEmpty
            ? <Circle>[]
            : await map.addCircles([
              for (final station in stations)
                CircleOptions(
                  geometry: station.point,
                  circleColor: station.markerColor,
                  circleRadius: 6,
                  circleStrokeColor: '#FFFFFF',
                  circleStrokeWidth: 2,
                ),
            ]);
    if (!mounted || widget.route != route || map != _map) {
      _pending = true;
      return;
    }
    _stopMarkers = markers;
    for (var i = 0; i < markers.length; i++) {
      _stopByMarker[markers[i].id] = stations[i];
    }
    _markedRoute = route;
    _markedIds = ids;
  }

  void _onTripStationTapped(Circle circle) {
    final station = _stopByMarker[circle.id];
    if (!mounted || station == null || _markedRoute != widget.route) return;
    unawaited(showTripStationInfo(context, ref, widget.route, station));
  }

  @override
  void dispose() {
    _map?.onCircleTapped.remove(_onTripStationTapped);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final navigation = ref.watch(navigationProvider(widget.route.stationId));
    ref.listen(navigationProvider(widget.route.stationId), (previous, next) {
      if (previous?.running != true && next.running)
        _camera.follow(navigationStarted: true);
      if (previous?.position != next.position ||
          previous?.phase != next.phase ||
          previous?.progressFraction != next.progressFraction ||
          previous?.rerouting != next.rerouting) {
        unawaited(_updatePosition());
      }
    });
    return Stack(
      fit: StackFit.expand,
      children: [
        NavigationMapTouchRegion(
          onBrowse: _browseMap,
          child: MapLibreMap(
            gestureRecognizers: navigationMapGestures(),
            scrollGesturesEnabled: true,
            zoomGesturesEnabled: true,
            rotateGesturesEnabled: true,
            tiltGesturesEnabled: true,
            styleString: EnvConfig.mapStyleUrl,
            initialCameraPosition: CameraPosition(
              target: widget.route.destination,
              zoom: 12,
            ),
            onMapCreated: (map) {
              _map?.onCircleTapped.remove(_onTripStationTapped);
              _map = map;
              map.onCircleTapped.add(_onTripStationTapped);
              _ready = false;
            },
            onStyleLoadedCallback: () {
              _ready = true;
              unawaited(_draw());
            },
            compassEnabled: true,
            attributionButtonPosition: AttributionButtonPosition.bottomRight,
          ),
        ),
        const Positioned(
          left: 8,
          top: 8,
          right: 64,
          child: IgnorePointer(
            child: Material(
              color: Colors.white,
              child: Padding(
                padding: EdgeInsets.all(4),
                child: Wrap(
                  spacing: 8,
                  children: [
                    Text('● Fuel', style: TextStyle(color: Color(0xFFE65100))),
                    Text('● EV', style: TextStyle(color: Color(0xFF7B1FA2))),
                    Text(
                      '● Fuel + EV',
                      style: TextStyle(color: Color(0xFF00796B)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: FloatingActionButton.small(
            heroTag: null,
            tooltip: 'Fit route',
            onPressed:
                _ready
                    ? () {
                      setState(_camera.browse);
                      unawaited(_fitRoute());
                    }
                    : null,
            child: const Icon(Icons.fit_screen),
          ),
        ),
        if (navigation.running)
          Positioned(
            top: 64,
            right: 8,
            child:
                _camera.following
                    ? FloatingActionButton.small(
                      heroTag: null,
                      tooltip: 'Following your position',
                      onPressed: () {
                        setState(() => _camera.follow());
                        unawaited(_updatePosition());
                      },
                      child: const Icon(Icons.gps_fixed),
                    )
                    : FloatingActionButton.extended(
                      heroTag: null,
                      tooltip: 'Recenter and follow my position',
                      onPressed: () {
                        setState(() => _camera.follow());
                        unawaited(_updatePosition());
                      },
                      icon: const Icon(Icons.my_location),
                      label: const Text('Recenter'),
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
}
