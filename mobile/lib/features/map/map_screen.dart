import 'package:octane/features/admin/operations.dart';
import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'package:octane/features/stations/discovery_tools.dart';
import 'package:octane/core/theme/components.dart';
import 'package:octane/features/stations/fuel_status.dart';
import 'package:octane/features/map/station_marker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/stations/evidence_gallery.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_verification_label.dart';
import 'package:octane/features/stations/report_availability_sheet.dart';
import 'package:octane/features/stations/community_details.dart';
import 'package:octane/features/stations/report_image.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';
import 'package:octane/features/stations/photo_queue_controller.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/discovery_format.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/station_facilities.dart';
import 'package:octane/features/stations/ev_charging.dart';
import 'package:octane/features/stations/crowd_level.dart';
import 'package:octane/features/places/place.dart';
import 'package:octane/features/places/place_search_screen.dart';

Future<void> showStationDetails(
  BuildContext context,
  FuelStation station, {
  ValueChanged<FuelStation>? onViewOnMap,
  NearbyStations? policy,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  isDismissible: false,
  enableDrag: true,
  useSafeArea: true,
  builder:
      (context) => _StationDetails(
        station: station,
        onViewOnMap: onViewOnMap,
        policy: policy,
      ),
);

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  MapLibreMapController? _mapController;
  String? _selected;
  bool _layers = false;
  Timer? _idle;
  bool _foreground = true;
  bool _permission = true;
  Future<void> _resumeMap() async {
    bool allowed = false;
    try {
      final permission = await Geolocator.checkPermission();
      allowed =
          (permission == LocationPermission.always ||
              permission == LocationPermission.whileInUse) &&
          await Geolocator.isLocationServiceEnabled();
    } catch (_) {}
    if (!mounted || !_foreground) return;
    setState(() => _permission = allowed);
    _cameraIdle();
  }

  late final AppLifecycleListener _lifecycle;
  bool _drawing = false, _pending = false;
  int _movement = 0;
  @override
  void dispose() {
    _lifecycle.dispose();
    _idle?.cancel();
    super.dispose();
  }

  void _cameraIdle() {
    _idle?.cancel();
    final generation = ++_movement;
    _idle = Timer(const Duration(milliseconds: 400), () async {
      final map = _mapController;
      final center = map?.cameraPosition?.target;
      if (map == null || center == null || !mounted) return;
      try {
        final bounds = await map.getVisibleRegion();
        if (!mounted || generation != _movement) return;
        double dist(LatLng p) => Geolocator.distanceBetween(
          center.latitude,
          center.longitude,
          p.latitude,
          p.longitude,
        );
        final extent = [dist(bounds.northeast), dist(bounds.southwest)]..sort();
        await ref
            .read(mapControllerProvider.notifier)
            .viewport(
              center.latitude,
              center.longitude,
              extent.last,
              south: bounds.southwest.latitude,
              west: bounds.southwest.longitude,
              north: bounds.northeast.latitude,
              east: bounds.northeast.longitude,
              zoom: map.cameraPosition?.zoom ?? 12,
              fuelIds: ref.read(nearbyControllerProvider).filters.fuelIds,
              hideUnavailable: ref.read(mapHideUnavailableProvider),
              evOnly: ref.read(nearbyControllerProvider).filters.evOnly,
            );
      } catch (_) {
        if (mounted) setState(() => _markerError = true);
      }
    });
  }

  final _registered = <String>{};
  String? _cameraKey;
  String? _drawnFor;
  bool _styleReady = false;
  FuelStation? _focusedStation;
  bool _focusOpened = false;
  bool _centerOnDevice = false;
  bool _showingCoverage = false;
  PlaceSuggestion? _place;
  void _showPlace(PlaceSuggestion place) {
    setState(() {
      _place = place;
      _focusedStation = null;
      _selected = null;
      _centerOnDevice = false;
      _showingCoverage = false;
      _cameraKey = null;
      _drawnFor = null;
    });
    ref
        .read(mapControllerProvider.notifier)
        .browsePlace(place.latitude, place.longitude);
    _syncMap();
  }

  static const _coverage = LatLng(
    EnvConfig.initialLatitude,
    EnvConfig.initialLongitude,
  );

  Future<void> _browseCoverage() async {
    final controller = _mapController;
    if (controller == null || !_styleReady) return;
    if (!_showingCoverage) setState(() => _showingCoverage = true);
    await controller.animateCamera(
      CameraUpdate.newLatLngZoom(_coverage, EnvConfig.coverageZoom),
    );
    if (mounted) _cameraIdle();
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (value) {
        if (!mounted) return;
        setState(() => _foreground = value == AppLifecycleState.resumed);
        if (!_foreground) {
          _permission = false;
          _idle?.cancel();
          _movement++;
        } else {
          _resumeMap();
        }
      },
    );
    Future.microtask(() {
      if (!mounted) return;
      final selected = ref.read(selectedMapStationProvider);
      if (selected != null) {
        ref.read(selectedMapPlaceProvider.notifier).state = null;
        _focusedStation = selected;
        ref
            .read(mapControllerProvider.notifier)
            .adoptSelection(
              selected,
              ref.read(nearbyControllerProvider.notifier).location,
              discovery: ref.read(nearbyControllerProvider).result,
            );
        ref.read(selectedMapStationProvider.notifier).state = null;
        _syncMap();
      } else if (ref.read(selectedMapPlaceProvider) != null) {
        _showPlace(ref.read(selectedMapPlaceProvider)!);
      } else if (ref.read(mapControllerProvider).valueOrNull == null) {
        ref.read(mapControllerProvider.notifier).load();
      }
    });
  }

  void _onMapCreated(MapLibreMapController controller) {
    _mapController = controller;
    _cameraKey = null;
    _styleReady = false;
    controller.onFeatureTapped.add((
      point,
      coordinates,
      id,
      layer,
      annotation,
    ) async {
      if (!mounted || controller != _mapController) return;
      if (layer == 'octane-groups' || layer == 'octane-discs') {
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(
            coordinates,
            ((controller.cameraPosition?.zoom ?? 12) + 2)
                .clamp(0, 20)
                .toDouble(),
          ),
        );
      } else if (layer == 'octane-pumps') {
        final stations =
            ref.read(mapControllerProvider).valueOrNull?.nearby.stations;
        final station = stations?.where((s) => s.id == id).firstOrNull;
        if (station != null) {
          _selected = id;
          _syncMap();
          _showStation(station);
        }
      }
    });
  }

  void _onStyleLoaded() {
    _layers = false;
    _styleReady = true;
    _cameraIdle();
    _registered.clear();
    // MapLibre reloads the style after Android activity recreation; its annotations
    // are cleared even when the map data key itself has not changed.
    _drawnFor = null;
    _syncMap();
  }

  bool _markerError = false;
  Future<void> _syncMap() async {
    if (_drawing) {
      _pending = true;
      return;
    }
    _drawing = true;
    try {
      do {
        _pending = false;
        await _drawMap();
      } while (mounted && _pending);
      if (mounted && _markerError) setState(() => _markerError = false);
    } catch (error) {
      debugPrint('Station marker rendering failed: ${error.runtimeType}');
      _drawnFor = null;
      if (mounted) setState(() => _markerError = true);
    } finally {
      _drawing = false;
    }
  }

  Future<void> _drawMap() async {
    final controller = _mapController;
    final data = ref.read(mapControllerProvider).valueOrNull;
    if (controller == null || !_styleReady || data == null) return;
    final stations = ref.read(visibleStationsProvider)(data.nearby);
    final evOnly = ref.read(nearbyControllerProvider).filters.evOnly;
    final clusters =
        data.nearby.evOnly == evOnly
            ? data.nearby.clusters
            : <StationCluster>[];
    final mapKey =
        '$_selected:${_place?.id}:${_place?.latitude}:${_place?.longitude}:'
        '${data.location.latitude},${data.location.longitude}:${_focusedStation?.id}:'
        '${stations.map((station) => '${station.id}:${station.latitude}:${station.longitude}:${StationMarker.keyFor(station)}').join(',')}:'
        '${clusters.map((c) => '${c.id}:${c.count}:${c.latitude}:${c.longitude}').join(',')}';
    if (_drawnFor == mapKey && _cameraKey != null) return;
    _drawnFor = mapKey;
    final cameraKey = [
      data.location.latitude,
      data.location.longitude,
      _focusedStation?.id,
      _place?.id,
      _place?.latitude,
      _place?.longitude,
    ].join(':');
    if (_cameraKey != cameraKey) {
      _cameraKey = cameraKey;
      // Pan the view only. Keep the actual GPS reading for distances.
      if (_place != null) {
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(_place!.point, _place!.zoom),
        );
      } else if (!_centerOnDevice &&
          _focusedStation == null &&
          data.nearby.stations.every(
            (station) =>
                !station.hasDistance ||
                station.distanceMeters > data.nearby.defaultRadiusMeters,
          ) &&
          Geolocator.distanceBetween(
                data.location.latitude,
                data.location.longitude,
                _coverage.latitude,
                _coverage.longitude,
              ) >
              data.nearby.defaultRadiusMeters) {
        await _browseCoverage();
      } else {
        if (data.location.fix == null &&
            _focusedStation == null &&
            !_showingCoverage) {
          setState(() => _showingCoverage = true);
        }
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(
            LatLng(
              _focusedStation?.latitude ?? data.location.latitude,
              _focusedStation?.longitude ?? data.location.longitude,
            ),
            _focusedStation != null
                ? EnvConfig.initialZoom
                : data.location.fix == null
                ? EnvConfig.coverageZoom
                : 12.0,
          ),
        );
      }
    }
    if (!mounted || _drawnFor != mapKey) return;
    if (!_layers && stations.isEmpty && clusters.isEmpty && _place == null)
      return;
    // Native Android bitmap sizes are physical pixels. Keep the pump
    // symbol close to 38 logical pixels on high-density screens.
    final scale =
        Theme.of(context).platform == TargetPlatform.android
            ? MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.5)
            : 1.0;
    final features = <Map<String, dynamic>>[];
    if (_place != null) {
      features.add({
        'type': 'Feature',
        'id': 'searched-place',
        'geometry': {
          'type': 'Point',
          'coordinates': [_place!.longitude, _place!.latitude],
        },
        'properties': {'place_point': true},
      });
    }
    for (final cluster in clusters) {
      features.add({
        'type': 'Feature',
        'id': 'group:${cluster.id}',
        'geometry': {
          'type': 'Point',
          'coordinates': [cluster.longitude, cluster.latitude],
        },
        'properties': {'point_count': cluster.count},
      });
    }
    for (final station in stations) {
      final key = StationMarker.keyFor(station);
      if (!_registered.contains(key)) {
        final bytes = await StationMarker.image(station);
        if (!mounted || _drawnFor != mapKey) return;
        await controller.addImage(key, bytes);
        _registered.add(key);
      }
      features.add({
        'type': 'Feature',
        'id': station.id,
        'geometry': {
          'type': 'Point',
          'coordinates': [station.longitude, station.latitude],
        },
        'properties': {
          'sprite': key,
          'size':
              station.id == (_selected ?? _focusedStation?.id)
                  ? StationMarker.selected * scale
                  : StationMarker.normal * scale,
        },
      });
    }
    if (!mounted || _drawnFor != mapKey) return;
    final collection = {'type': 'FeatureCollection', 'features': features};
    if (!_layers) {
      // Recover a partially installed style without duplicating layers.
      if (_markerError) {
        final layers = await controller.getLayerIds();
        for (final name in [
          'octane-pumps',
          'octane-groups',
          'octane-discs',
          'octane-search-point',
        ]) {
          if (layers.contains(name)) await controller.removeLayer(name);
        }
        if ((await controller.getSourceIds()).contains('octane-stations')) {
          await controller.removeSource('octane-stations');
        }
      }
      await controller.addSource(
        'octane-stations',
        GeojsonSourceProperties(
          data: collection,
          cluster: false,
          clusterRadius: 48,
          clusterMaxZoom: 13,
        ),
      );
      await controller.addCircleLayer(
        'octane-stations',
        'octane-discs',
        const CircleLayerProperties(
          circleRadius: 18,
          circleColor: '#163F34',
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2,
        ),
        filter: ['has', 'point_count'],
      );
      await controller.addSymbolLayer(
        'octane-stations',
        'octane-groups',
        const SymbolLayerProperties(
          textField: [
            'to-string',
            ['get', 'point_count'],
          ],
          textFont: ['Noto Sans Regular'],
          textColor: '#FFFFFF',
          textAllowOverlap: true,
          textSize: 16,
        ),
        filter: ['has', 'point_count'],
      );
      await controller.addSymbolLayer(
        'octane-stations',
        'octane-pumps',
        const SymbolLayerProperties(
          iconImage: ['get', 'sprite'],
          iconSize: ['get', 'size'],
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
        filter: [
          'all',
          [
            '!',
            ['has', 'point_count'],
          ],
          [
            '!',
            ['has', 'place_point'],
          ],
        ],
      );
      await controller.addCircleLayer(
        'octane-stations',
        'octane-search-point',
        const CircleLayerProperties(
          circleRadius: 8,
          circleColor: '#1565C0',
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 3,
        ),
        filter: ['has', 'place_point'],
      );
      _layers = true;
    } else {
      await controller.setGeoJsonSource('octane-stations', collection);
    }
    if (mounted && _focusedStation != null && !_focusOpened) {
      _focusOpened = true;
      _showStation(_focusedStation!);
    }
  }

  void _showStation(FuelStation station) {
    showStationDetails(
      context,
      station,
      policy: ref.read(mapControllerProvider).valueOrNull?.nearby,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(mapControllerProvider);
    ref.listen(selectedMapPlaceProvider, (_, place) {
      if (place != null) {
        _showPlace(place);
      } else if (_place != null) {
        setState(() {
          _place = null;
          _cameraKey = null;
          _drawnFor = null;
        });
        _syncMap();
      }
    });
    ref.listen(visibleStationsProvider, (_, __) {
      _syncMap();
      _cameraIdle();
    });
    ref.listen(mapControllerProvider, (_, next) {
      if (next.hasValue) {
        if (next.valueOrNull?.location.fix == null &&
            _focusedStation == null &&
            _place == null) {
          _showingCoverage = true;
        }
        // Permission is checked on lifecycle resume, not on every data update.
        // Rechecking here scheduled another camera request after every failed
        // update when GPS permission was denied, creating an automatic loop.
        _syncMap();
      }
    });
    final data = state.valueOrNull;
    final visible = ref.watch(visibleStationsProvider)(data?.nearby);
    final evOnly = ref.watch(nearbyControllerProvider).filters.evOnly;
    final matchingType = data?.nearby.evOnly == evOnly;
    final cameraTarget =
        _place != null
            ? _place!.point
            : data == null
            ? const LatLng(
              EnvConfig.initialLatitude,
              EnvConfig.initialLongitude,
            )
            : LatLng(
              _focusedStation?.latitude ?? data.location.latitude,
              _focusedStation?.longitude ?? data.location.longitude,
            );

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  const Expanded(child: OctaneBrand()),
                  if (ref.watch(adminProvider))
                    IconButton(
                      tooltip: 'Administration',
                      onPressed: () => context.push('/dashboard'),
                      icon: const Icon(Icons.admin_panel_settings_rounded),
                    ),
                  const DiscoveryTools(),
                  IconButton(
                    tooltip: 'My Vehicle & trip planner',
                    icon: const Icon(Icons.directions_car_outlined),
                    onPressed: () => context.push('/vehicles'),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Refresh map and location',
                    onPressed:
                        state.isLoading
                            ? null
                            : () {
                              ref
                                  .read(selectedMapPlaceProvider.notifier)
                                  .state = null;
                              _cameraKey = null;
                              _centerOnDevice = true;
                              _showingCoverage = false;
                              _focusedStation = null;
                              _selected = null;
                              _focusOpened = false;
                              ref.read(mapControllerProvider.notifier).load();
                            },
                    icon: const Icon(Icons.my_location_rounded),
                  ),
                ],
              ),
            ),
          ),
          const LocationSearchBar(),
          if (_place != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Icon(
                    Icons.location_on,
                    color: Color(0xFF1565C0),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Viewing ${_place!.name}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Clear searched place',
                    onPressed:
                        () =>
                            ref.read(selectedMapPlaceProvider.notifier).state =
                                null,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          const StationTypeFilter(),
          if (evOnly && data?.nearby.evCoverageTotal != null)
            Text(
              '${data!.nearby.evCoverageTotal} mapped EV locations across Maharashtra',
            ),
          if (data != null && (data.limited || data.nearby.hasMore))
            const Text('Partial results · zoom in or refresh'),
          if (data?.updating == true)
            const LinearProgressIndicator(semanticsLabel: 'Updating map area'),
          if (data?.updateFailed == true)
            CacheMessage(
              'Could not update the map. Showing the previous area.',
              () => ref.read(mapControllerProvider.notifier).refreshArea(),
            ),
          if (data?.nearby.cached == true)
            CacheMessage(
              data!.nearby.cacheNotice,
              () => ref.read(mapControllerProvider.notifier).refreshArea(),
            ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MapLibreMap(
                  styleString: EnvConfig.mapStyleUrl,
                  initialCameraPosition: CameraPosition(
                    target: cameraTarget,
                    zoom:
                        _focusedStation == null ? 12.0 : EnvConfig.initialZoom,
                  ),
                  onCameraIdle: _cameraIdle,
                  onMapCreated: _onMapCreated,
                  onStyleLoadedCallback: _onStyleLoaded,
                  onCameraMove: (_) {
                    _movement++;
                    _idle?.cancel();
                    ref.read(mapControllerProvider.notifier).cancelMovement();
                  },
                  myLocationEnabled:
                      _foreground &&
                      _permission &&
                      data != null &&
                      data.location.accuracy > 0,
                  trackCameraPosition: true,
                  compassEnabled: true,
                  attributionButtonPosition:
                      AttributionButtonPosition.bottomRight,
                ),
                if (_showingCoverage && data != null)
                  Positioned(
                    top: 8,
                    left: 12,
                    right: 48,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Material(
                        color: Theme.of(context).colorScheme.surface,
                        elevation: 2,
                        borderRadius: BorderRadius.circular(24),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 14),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.map_outlined, size: 18),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  data.location.fix == null
                                      ? 'Maharashtra · GPS unavailable'
                                      : 'Station coverage',
                                ),
                              ),
                              IconButton(
                                tooltip: 'Dismiss coverage notice',
                                onPressed:
                                    () => setState(
                                      () => _showingCoverage = false,
                                    ),
                                icon: const Icon(Icons.close, size: 18),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (state.isLoading)
                  const Center(
                    child: Card(child: BusyLine("Loading nearby stations…")),
                  ),
                if (state.hasError)
                  _StatusCard(
                    icon: Icons.location_off,
                    message: _friendlyError(state.error!),
                    action: 'Try again',
                    onPressed:
                        () => ref.read(mapControllerProvider.notifier).load(),
                  ),
                if (_markerError && data != null)
                  _StatusCard(
                    icon: Icons.map_outlined,
                    message:
                        'Station markers could not be displayed. You can also browse Nearby.',
                    action: 'Retry markers',
                    onPressed: _syncMap,
                  ),
                if (data != null)
                  DraggableScrollableSheet(
                    initialChildSize: .23,
                    minChildSize: .14,
                    maxChildSize: 1.0,
                    snap: true,
                    snapSizes: const [.23, .48],
                    builder:
                        (context, scroll) => Material(
                          elevation: 3,
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(24),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListView.builder(
                            controller: scroll,
                            padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                            itemCount: visible.length + 1,
                            itemBuilder: (context, i) {
                              if (i == 0) {
                                return Column(
                                  children: [
                                    const SheetGrip(),
                                    DiscoveryStrip(
                                      visible.length,
                                      partial:
                                          data.limited || data.nearby.hasMore,
                                      mappedTotal: data.totalMapped,
                                      areaCount:
                                          matchingType
                                              ? data.nearby.areaCount
                                              : null,
                                      clusterCount:
                                          matchingType
                                              ? data.nearby.clusters.length
                                              : 0,
                                    ),
                                    if (visible.isEmpty) ...[
                                      const SizedBox(height: 16),
                                      Text(
                                        !matchingType
                                            ? 'Updating station type…'
                                            : data.nearby.clusters.isNotEmpty
                                            ? 'Zoom into a group to see individual stations.'
                                            : data.nearby.cached
                                            ? 'No saved stations here. Check your connection.'
                                            : data.nearby.stations.isEmpty
                                            ? 'No stations in this area. Zoom out or move the map.'
                                            : 'No matches. Adjust the fuel filters.',
                                      ),
                                      if (data.nearby.stations.isEmpty)
                                        OutlinedButton.icon(
                                          onPressed: _browseCoverage,
                                          icon: const Icon(Icons.map_outlined),
                                          label: const Text(
                                            'Show station coverage',
                                          ),
                                        ),
                                      if (ref.watch(adminProvider))
                                        OutlinedButton.icon(
                                          onPressed:
                                              () => context.push(
                                                '/admin?section=stations',
                                              ),
                                          icon: const Icon(
                                            Icons.admin_panel_settings_outlined,
                                          ),
                                          label: const Text(
                                            'Browse all stations',
                                          ),
                                        ),
                                      TextButton(
                                        onPressed:
                                            () =>
                                                ref
                                                    .read(
                                                      mapControllerProvider
                                                          .notifier,
                                                    )
                                                    .refreshArea(),
                                        child: const Text('Refresh area'),
                                      ),
                                    ] else
                                      const Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        child: Wrap(
                                          spacing: 8,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.local_gas_station_rounded,
                                              size: 17,
                                            ),
                                            Text('Verified'),
                                            Icon(
                                              Icons.local_gas_station_outlined,
                                              size: 17,
                                            ),
                                            Text('Unverified'),
                                          ],
                                        ),
                                      ),
                                  ],
                                );
                              }
                              final s = visible[i - 1];
                              final selectedIds =
                                  ref
                                      .read(nearbyControllerProvider)
                                      .filters
                                      .fuelIds;
                              final fuels = s.fuels.where(
                                (f) =>
                                    selectedIds.isEmpty ||
                                    selectedIds.contains(f.id),
                              );
                              return Card(
                                key: ValueKey(s.id),
                                color:
                                    _selected == s.id
                                        ? Theme.of(
                                          context,
                                        ).colorScheme.secondaryContainer
                                        : null,
                                child: InkWell(
                                  onTap: () {
                                    setState(() => _selected = s.id);
                                    _syncMap();
                                    _mapController?.animateCamera(
                                      CameraUpdate.newLatLngZoom(
                                        LatLng(s.latitude, s.longitude),
                                        15,
                                      ),
                                    );
                                    _showStation(s);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      10,
                                      10,
                                      4,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          s.name,
                                          style:
                                              Theme.of(
                                                context,
                                              ).textTheme.titleMedium,
                                        ),
                                        if (s.hasDistance &&
                                            data.location.accuracy > 0)
                                          Text(
                                            '${formatDistance(s.distanceMeters)} · straight line',
                                          ),
                                        if (fuels.isEmpty)
                                          const Text('No listed fuels'),
                                        for (final f in fuels.take(3))
                                          FuelStatus(
                                            f,
                                            compact: true,
                                            policy: data.nearby,
                                          ),
                                        StationActions(s),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                  ),
              ],
            ),
          ),
        ],
      ),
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
    if (message.contains('disabled on device')) {
      return 'Turn on device location to find nearby stations.';
    }
    return 'Could not load your location or nearby stations. Check your connection and retry.';
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.message,
    required this.action,
    required this.onPressed,
  });
  final IconData icon;
  final String message;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: Card(
        margin: const EdgeInsets.all(24),

        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 36,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: onPressed, child: Text(action)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _StationDetails extends ConsumerStatefulWidget {
  const _StationDetails({required this.station, this.onViewOnMap, this.policy});
  final FuelStation station;
  final ValueChanged<FuelStation>? onViewOnMap;
  final NearbyStations? policy;

  @override
  ConsumerState<_StationDetails> createState() => _StationDetailsState();
}

class _StationDetailsState extends ConsumerState<_StationDetails> {
  late FuelStation _station = widget.station;
  late Future<List<StationImageEvidence>> _evidenceFuture;
  bool _retryingEvidence = false;
  String? _pendingUploadError;

  @override
  void initState() {
    super.initState();
    _evidenceFuture = _loadEvidence();
  }

  Future<List<StationImageEvidence>> _loadEvidence() =>
      ref.read(stationRepositoryProvider).getStationEvidence(_station.id);

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetGrip(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _station.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'Close station',
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (_station.cachedAt != null) Notice(_station.cacheNotice),
            StationActions(_station),
            if (ref.watch(adminProvider)) const OverrideControl(),
            if (_station.brand.isNotEmpty) Text(_station.brand),
            if (_station.hasDistance)
              Text(
                '${formatDistance(_station.distanceMeters)} away · straight line',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            if (_station.address.isNotEmpty || _station.locality.isNotEmpty)
              Text(
                _station.address.isEmpty ? _station.locality : _station.address,
              ),
            StationVerificationLabel(station: _station),
            Text('Source: ${_station.sourceLabel}'),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.info_outline),
                  label: const Text('Open station details'),
                  onPressed: () {
                    final router = GoRouter.of(context);
                    Navigator.of(context).pop();
                    router.push('/stations/${_station.id}', extra: _station);
                  },
                ),
                if (widget.onViewOnMap != null)
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onViewOnMap!(_station);
                    },
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('View on map'),
                  ),
              ],
            ),
            ref
                .watch(stationDetailsProvider(_station.id))
                .maybeWhen(
                  data: (data) => EvChargingDetails(station: data.station),
                  orElse: () => EvChargingDetails(station: _station),
                ),
            CrowdLevelPanel(station: _station),
            ref
                .watch(stationDetailsProvider(_station.id))
                .when(
                  data:
                      (data) => StationFacilities(facilities: data.facilities),
                  loading: () => const StationFacilities(facilities: []),
                  error: (_, _) => const StationFacilities(facilities: []),
                ),
            const SizedBox(height: 12),
            Text(
              'Fuel availability',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (_station.fuels.isEmpty)
              const Text(
                'No established fuel catalogue yet. Add observed fuel or charging details with a photo below.',
              ),
            if (_station.fuels.isNotEmpty)
              const Text('Last reported state; availability may have changed.'),
            ..._station.fuels.map(
              (fuel) => FuelStatus(fuel, policy: widget.policy),
            ),
            _buildEvidenceSection(),
            CommunityDetailsPanel(station: _station),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed:
                    _station.cachedAt != null || _station.fuels.isEmpty
                        ? null
                        : () async {
                          if (ref.read(authControllerProvider).userId == null) {
                            final loggedIn = await context.push<bool>('/login');
                            if (loggedIn != true ||
                                !context.mounted ||
                                ref.read(authControllerProvider).userId ==
                                    null) {
                              return;
                            }
                          }
                          final updated =
                              await showModalBottomSheet<FuelStation>(
                                context: context,
                                isScrollControlled: true,
                                useSafeArea: true,
                                builder:
                                    (context) => ReportAvailabilitySheet(
                                      station: _station,
                                    ),
                              );
                          if (updated != null && mounted) {
                            setState(() {
                              _station = updated;
                              _evidenceFuture = _loadEvidence();
                            });
                          }
                        },
                icon: const Icon(Icons.edit_location_alt),
                label: Text(
                  _station.cachedAt == null
                      ? ref.watch(overrideProvider)
                          ? 'Administrative update'
                          : 'Report availability'
                      : 'Offline · refresh to report',
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildEvidenceSection() {
    final pending = ref.watch(pendingEvidenceUploadProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pending != null &&
            pending.stationId == _station.id &&
            pending.userId == ref.watch(authControllerProvider).userId)
          _buildPendingEvidenceCard(pending),
        _buildEvidenceGallery(),
      ],
    );
  }

  Widget _buildPendingEvidenceCard(PendingEvidenceUpload pending) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This report was submitted; its photo is still waiting to upload.',
          ),
          if (_pendingUploadError != null) ...[
            const SizedBox(height: 4),
            Text(
              _pendingUploadError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed:
                  _retryingEvidence
                      ? null
                      : () => _retryPendingEvidence(pending),
              icon:
                  _retryingEvidence
                      ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : const Icon(Icons.refresh),
              label: Text(
                _retryingEvidence ? 'Uploading…' : 'Retry photo upload',
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _retryPendingEvidence(PendingEvidenceUpload pending) async {
    if (_retryingEvidence ||
        ref.read(authControllerProvider).userId != pending.userId) {
      return;
    }
    final epoch = ref.read(authControllerProvider.notifier).generation;
    setState(() {
      _retryingEvidence = true;
      _pendingUploadError = null;
    });
    try {
      final queue = ref.read(photoQueueProvider.notifier);
      final saved = pending.id == null ? await queue.enqueue(pending) : pending;
      if (!await queue.retry(saved)) throw StateError('Photo remains pending');
      if (!mounted ||
          ref.read(authControllerProvider).userId != pending.userId ||
          ref.read(authControllerProvider.notifier).generation != epoch) {
        return;
      }
      ref.read(discoveryRevisionProvider.notifier).state++;
      if (ref.read(pendingEvidenceUploadProvider)?.reportId ==
          pending.reportId) {
        ref.read(pendingEvidenceUploadProvider.notifier).state = null;
      }
      try {
        await ref.read(mapControllerProvider.notifier).load();
      } catch (_) {
        // Photo upload already succeeded; a location refresh can be retried later.
      }
      if (mounted &&
          ref.read(authControllerProvider).userId == pending.userId &&
          ref.read(authControllerProvider.notifier).generation == epoch) {
        final stations =
            ref.read(mapControllerProvider).valueOrNull?.nearby.stations ??
            const <FuelStation>[];
        final matches = stations.where((station) => station.id == _station.id);
        final refreshed = matches.isEmpty ? null : matches.first;
        setState(() {
          if (refreshed != null) _station = refreshed;
          _evidenceFuture = _loadEvidence();
          _pendingUploadError = null;
        });
      }
    } catch (_) {
      if (mounted &&
          ref.read(authControllerProvider).userId == pending.userId &&
          ref.read(authControllerProvider.notifier).generation == epoch) {
        setState(
          () =>
              _pendingUploadError =
                  'Photo remains pending. Open Profile → Pending uploads for its status, retry or discard. The report is saved.',
        );
      }
    } finally {
      if (mounted) setState(() => _retryingEvidence = false);
    }
  }

  Widget _buildEvidenceGallery() => FutureBuilder<List<StationImageEvidence>>(
    future: _evidenceFuture,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 8),
              Expanded(child: Text('Loading photo evidence…')),
            ],
          ),
        );
      }
      if (snapshot.hasError) {
        return Row(
          children: [
            const Expanded(child: Text('Photo evidence could not be loaded.')),
            IconButton(
              tooltip: 'Retry evidence',
              onPressed:
                  () => setState(() => _evidenceFuture = _loadEvidence()),
              icon: const Icon(Icons.refresh),
            ),
          ],
        );
      }
      final evidence = snapshot.data ?? const <StationImageEvidence>[];
      if (evidence.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 14),
          Text(
            'Photo evidence',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 112 + MediaQuery.textScalerOf(context).scale(12) * 3.5,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: evidence.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final item = evidence[index];
                return InkWell(
                  onTap: () => _showEvidence(item),
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 112,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 112,
                            height: 98,
                            child: EvidenceImage(path: item.imageUrl),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${item.fuelTypeName} · ${item.freshness.toLowerCase()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        Text(
                          item.reportedAt.toLocal().toString().substring(0, 16),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
  );

  Future<void> _showEvidence(StationImageEvidence evidence) => showDialog<void>(
    context: context,
    builder:
        (context) => AlertDialog(
          scrollable: true,
          title: Text('${evidence.fuelTypeName} report photo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 320,
                height: 320,
                child: InteractiveViewer(
                  child: EvidenceImage(
                    path: evidence.imageUrl,
                    fullScreen: true,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${evidence.availabilityStatus.toLowerCase()} · ${evidence.freshness.toLowerCase()} · ${evidence.reportedAt.toLocal().toString().substring(0, 16)}',
              ),
              if (evidence.freshness == 'AGING' ||
                  evidence.freshness == 'STALE')
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'This photo is from an older report and may not show current availability.',
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
  );
}
