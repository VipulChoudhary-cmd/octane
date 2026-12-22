import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/navigation_controller.dart';
import 'package:octane/features/directions/trip_station.dart';
import 'package:octane/features/stations/osm_attribution.dart';

const tripMapMarkerLimit = 60;

List<TripStation> upcomingTripStations(
  DrivingRoute route,
  NavigationState navigation,
) {
  if (!route.routeStations.available ||
      navigation.phase == NavigationPhase.arrived)
    return const [];
  final fraction =
      navigation.route == route ? navigation.progressFraction : 0.0;
  return route.routeStations.items
      .where((s) => s.routeFraction > fraction)
      .toList(growable: false);
}

List<TripStation> upcomingTripMapStations(
  DrivingRoute route,
  NavigationState state,
) =>
    _updating(state)
        ? const []
        : upcomingTripStations(
          route,
          state,
        ).take(tripMapMarkerLimit).toList(growable: false);

double tripStationDistance(
  TripStation station,
  DrivingRoute route,
  NavigationState navigation,
) => math.max(
  0.0,
  (station.routeFraction -
          (navigation.route == route ? navigation.progressFraction : 0)) *
      route.distanceMeters,
);

bool _updating(NavigationState state) =>
    state.phase == NavigationPhase.starting || state.rerouting;
String _distanceLabel(
  TripStation station,
  DrivingRoute route,
  NavigationState state,
) =>
    '${routeDistance(tripStationDistance(station, route, state))} ${state.phase == NavigationPhase.idle
        ? "from start"
        : state.guidanceHeld
        ? "from last route position"
        : "ahead"}';

IconData _icon(TripStation station) =>
    station.isEv ? Icons.ev_station : Icons.local_gas_station;
Color _color(TripStation station) =>
    station.isFuel && station.isEv
        ? const Color(0xFF00796B)
        : station.isEv
        ? const Color(0xFF7B1FA2)
        : const Color(0xFFE65100);

class TripStopsPanel extends ConsumerWidget {
  const TripStopsPanel({required this.route, super.key});
  final DrivingRoute route;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(navigationProvider(route.stationId));
    final items = upcomingTripStations(route, nav);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              nav.phase == NavigationPhase.idle
                  ? 'Fuel & EV along this trip'
                  : 'Coming up · Fuel & EV',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_updating(nav))
              const Text('Updating stations for your route…')
            else if (!route.routeStations.available)
              const Text(
                'Route stations could not be loaded. Navigation can continue; refresh the route when stopped to retry.',
              )
            else if (nav.phase == NavigationPhase.arrived)
              const Text('Trip complete. The destination is shown below.')
            else ...[
              if (nav.guidanceHeld)
                const Text(
                  'Progress paused. Stops reflect the last route position.',
                ),
              if (items.isEmpty)
                const Text(
                  'No more mapped fuel or EV stops near the remaining route.',
                )
              else ...[
                for (final station in items.take(2))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(_icon(station), color: _color(station)),
                    title: Text(
                      station.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${station.kind} · ${_distanceLabel(station, route, nav)}',
                    ),
                    onTap:
                        () => showTripStationInfo(context, ref, route, station),
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.list_alt),
                  label: Text('See upcoming stops (${items.length})'),
                  onPressed:
                      () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder:
                            (_) => FractionallySizedBox(
                              heightFactor: .85,
                              child: TripStopsList(preview: route),
                            ),
                      ),
                ),
              ],
              if (route.routeStations.truncated)
                Text(
                  'Showing the first ${route.routeStations.items.length} of ${route.routeStations.totalCount} mapped stops. Refresh the route further into the trip for later stops.',
                ),
              if (items.length > tripMapMarkerLimit)
                const Text(
                  'Map shows the next 60 points; the list includes later stops.',
                ),
              const Text(
                'Within 1 km of the route. Access may require a detour.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class TripStopsList extends ConsumerStatefulWidget {
  const TripStopsList({required this.preview, super.key});
  final DrivingRoute preview;
  @override
  ConsumerState<TripStopsList> createState() => _TripStopsListState();
}

class _TripStopsListState extends ConsumerState<TripStopsList> {
  String _filter = 'All';
  @override
  Widget build(BuildContext context) {
    final nav = ref.watch(navigationProvider(widget.preview.stationId));
    final route = nav.route ?? widget.preview;
    final items = upcomingTripStations(route, nav)
        .where(
          (s) => _filter == 'All' || (_filter == 'Fuel' ? s.isFuel : s.isEv),
        )
        .toList(growable: false);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fuel & EV along trip'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Close stops',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final filter in ['All', 'Fuel', 'EV charging'])
                        ChoiceChip(
                          label: Text(filter),
                          selected: _filter == filter,
                          onSelected: (_) => setState(() => _filter = filter),
                        ),
                    ],
                  ),
                  const Text(
                    'Mapped points within 1 km of the route. Road access and availability may differ.',
                  ),
                  if (nav.guidanceHeld && !_updating(nav))
                    const Text('Distances use the last known route position.'),
                  if (route.routeStations.truncated)
                    const Text(
                      'This long trip has more mapped stops. Refresh the route further along to load later points.',
                    ),
                ],
              ),
            ),
          ),
          if (_updating(nav) || !route.routeStations.available || items.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _updating(nav)
                      ? 'Updating stations for your route…'
                      : !route.routeStations.available
                      ? 'Route stations are currently unavailable.'
                      : 'No upcoming mapped stops match this filter.',
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
                final station = items[index];
                return ListTile(
                  leading: Icon(_icon(station), color: _color(station)),
                  title: Text(station.name),
                  subtitle: Text(
                    '${station.kind}\n${_distanceLabel(station, route, nav)} · ${routeDistance(station.offsetMeters)} from route',
                  ),
                  isThreeLine: true,
                  onTap:
                      () => showTripStationInfo(
                        context,
                        ref,
                        route,
                        station,
                        closeList: true,
                      ),
                );
              }, childCount: items.length),
            ),
          const SliverToBoxAdapter(child: OsmAttribution()),
        ],
      ),
    );
  }
}

Future<void> showTripStationInfo(
  BuildContext context,
  WidgetRef ref,
  DrivingRoute route,
  TripStation station, {
  bool closeList = false,
}) async {
  final parentContext = context;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder:
        (sheet) => Consumer(
          builder: (context, infoRef, _) {
            final nav = infoRef.watch(navigationProvider(route.stationId));
            final active = nav.running || nav.phase == NavigationPhase.starting;
            final currentRoute = nav.route ?? route;
            TripStation? currentStation = station;
            if (currentRoute != route) {
              currentStation = null;
              for (final candidate in currentRoute.routeStations.items) {
                if (candidate.id == station.id) {
                  currentStation = candidate;
                  break;
                }
              }
            }
            final shown = currentStation ?? station;
            return Padding(
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shown.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(shown.kind),
                    if (shown.brand.isNotEmpty) Text(shown.brand),
                    if (shown.address.isNotEmpty) Text(shown.address),
                    if (_updating(nav))
                      const Text('Updating this stop for the new route…')
                    else if (!currentRoute.routeStations.available)
                      const Text(
                        'Stops for the updated route are unavailable. This point is from the previous route.',
                      )
                    else if (currentStation == null)
                      const Text(
                        'This station is not listed along your updated route.',
                      )
                    else if (currentStation.routeFraction <=
                            nav.progressFraction &&
                        nav.route == currentRoute)
                      const Text(
                        'This station has been passed on the shown route.',
                      )
                    else
                      Text(
                        '${_distanceLabel(currentStation, currentRoute, nav)} · ${routeDistance(currentStation.offsetMeters)} from route',
                      ),
                    const Text(
                      'This point is near the route. It may need a detour or a different road entrance. Availability is not live.',
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.info_outline),
                      label: Text(
                        active
                            ? 'Pause navigation & view station details'
                            : 'View station details',
                      ),
                      onPressed: () {
                        final router = GoRouter.of(parentContext);
                        final navigator = Navigator.of(parentContext);
                        if (active)
                          infoRef
                              .read(
                                navigationProvider(route.stationId).notifier,
                              )
                              .pause(
                                'Navigation paused for station details. Return and resume when ready.',
                              );
                        Navigator.pop(sheet);
                        if (closeList) navigator.pop();
                        // The active destination is kept; opening a stop never reroutes silently.
                        router.push(
                          '/stations/${Uri.encodeComponent(station.id)}',
                        );
                      },
                    ),
                    const OsmAttribution(),
                  ],
                ),
              ),
            );
          },
        ),
  );
}
