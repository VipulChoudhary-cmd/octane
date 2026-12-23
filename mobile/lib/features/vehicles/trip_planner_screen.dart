import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:octane/features/directions/directions_controller.dart';
import 'package:octane/features/directions/directions_screen.dart';
import 'package:octane/features/directions/navigation_controller.dart';
import 'package:octane/features/directions/trip_station.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_location_picker.dart';
import 'package:octane/features/stations/osm_attribution.dart';
import 'package:octane/features/vehicles/garage_controller.dart';
import 'package:octane/features/vehicles/trip_energy.dart';
import 'package:octane/features/vehicles/trip_energy_controller.dart';
import 'package:octane/features/vehicles/vehicle.dart';
import 'package:octane/features/places/place_search_screen.dart';
import 'package:octane/features/directions/trip_destination.dart';
import 'package:octane/features/vehicles/trip_cost.dart';
import 'package:octane/features/vehicles/trip_cost_widgets.dart';

final tripDestinationMapBuilderProvider = Provider<StationLocationMapBuilder>(
  (ref) =>
      (selected, onSelected) => StationLocationPicker(
        selected: selected,
        onSelected: onSelected,
        showLocation: false,
        initialZoom: 7,
        height: 380,
      ),
);

class TripDestinationScreen extends ConsumerStatefulWidget {
  const TripDestinationScreen({super.key});
  @override
  ConsumerState<TripDestinationScreen> createState() =>
      _TripDestinationScreenState();
}

class _TripDestinationScreenState extends ConsumerState<TripDestinationScreen> {
  LatLng _point = const LatLng(
    EnvConfig.initialLatitude,
    EnvConfig.initialLongitude,
  );
  bool _chosen = false;
  String _name = 'Trip destination';
  bool _opening = false;
  static const _cities = {
    'Mumbai': LatLng(19.076, 72.8777),
    'Navi Mumbai': LatLng(19.033, 73.0297),
    'Pune': LatLng(18.5204, 73.8567),
    'Nashik': LatLng(19.9975, 73.7898),
    'Nagpur': LatLng(21.1458, 79.0882),
    'Chhatrapati Sambhajinagar': LatLng(19.8762, 75.3433),
    'Kolhapur': LatLng(16.705, 74.2433),
    'Solapur': LatLng(17.6599, 75.9064),
  };
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Choose trip destination')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const LocationSearchBar(),
        const Text(
          'Tap your exact destination on the map, or choose a city and refine the pin. The trip starts from your current GPS location.',
        ),
        const SizedBox(height: 12),
        ref.watch(tripDestinationMapBuilderProvider)(
          _point,
          (p) => setState(() {
            _point = p;
            _chosen = true;
            _name = 'Pinned trip destination';
          }),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final city in _cities.entries)
              ActionChip(
                label: Text(city.key),
                onPressed:
                    () => setState(() {
                      _point = city.value;
                      _name = city.key;
                      _chosen = true;
                    }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          _chosen
              ? '$_name · ${_point.latitude.toStringAsFixed(4)}, ${_point.longitude.toStringAsFixed(4)}'
              : 'Select a destination to continue',
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed:
              !_chosen || _opening
                  ? null
                  : () async {
                    if (_point.latitude < 15.6 ||
                        _point.latitude > 22.1 ||
                        _point.longitude < 72.6 ||
                        _point.longitude > 80.95) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Choose a destination within Maharashtra coverage.',
                          ),
                        ),
                      );
                      return;
                    }
                    setState(() => _opening = true);
                    try {
                      await openTripDestination(context, ref, _point, _name);
                    } finally {
                      if (mounted) setState(() => _opening = false);
                    }
                  },
          icon: const Icon(Icons.route),
          label: const Text('Get route & plan stops'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Routes use the free driving profile, without live traffic. For two-wheelers, check road restrictions and avoid car-only roads. GPS coordinates are sent to the existing routing service; vehicle profiles stay on this device.',
        ),
        const OsmAttribution(),
      ],
    ),
  );
}

class TripEnergyPanel extends ConsumerWidget {
  const TripEnergyPanel({required this.route, super.key});
  final DrivingRoute route;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final garage = ref.watch(garageProvider).valueOrNull;
    final specs = ref.watch(vehicleCatalogueProvider).valueOrNull;
    final vehicle = garage?.selected;
    final spec =
        specs == null || vehicle == null
            ? null
            : findVehicleSpec(specs, vehicle.specId);
    final session = ref.watch(tripEnergyProvider(route.stationId));
    final same =
        session != null &&
        vehicle != null &&
        session.vehicle.id == vehicle.id &&
        session.vehicle.specId == vehicle.specId &&
        session.vehicle.rangeKm == vehicle.rangeKm &&
        session.vehicle.efficiency == vehicle.efficiency;
    final nav = ref.watch(navigationProvider(route.stationId));
    return Card.filled(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Vehicle trip planner',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (vehicle == null || spec == null) ...[
              const Text(
                'Save your vehicle to estimate range and find mapped fuel / charging stops for this route.',
              ),
              TextButton.icon(
                onPressed: () => context.push('/vehicles'),
                icon: const Icon(Icons.directions_car),
                label: const Text('Open My Vehicle'),
              ),
            ] else ...[
              Text('${spec.title} · ${spec.variant}'),
              if (same && !session.needsLevel)
                Text(
                  'Estimated range remaining: ${session.remainingKm.round()} km · ${session.reservePercent.round()}% reserve',
                )
              else
                const Text(
                  'Enter your current fuel / battery level to calculate the plan.',
                ),
              if (same && session.needsLevel)
                const Text(
                  'Navigation was paused or a stop was visited. Update your current level before relying on the plan.',
                ),
              if (nav.phase == NavigationPhase.arrived)
                const Text(
                  'Trip complete. Update your fuel / battery level before the next journey.',
                )
              else
                TextButton.icon(
                  onPressed:
                      () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => TripEnergyScreen(preview: route),
                        ),
                      ),
                  icon: const Icon(Icons.route),
                  label: Text(
                    same && !session.needsLevel
                        ? 'View plan / update level'
                        : 'Plan fuel & charging stops',
                  ),
                ),
              TextButton(
                onPressed: () => context.push('/vehicles'),
                child: const Text('Change vehicle'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class TripEnergyScreen extends ConsumerStatefulWidget {
  const TripEnergyScreen({required this.preview, super.key});
  final DrivingRoute preview;
  @override
  ConsumerState<TripEnergyScreen> createState() => _TripEnergyScreenState();
}

class _TripEnergyScreenState extends ConsumerState<TripEnergyScreen> {
  double _level = 50, _reserve = 15, _target = 100;
  final _price = TextEditingController();
  String? _loadedProfile;
  String? _error;
  bool _applied = false;
  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vehicle = ref.watch(garageProvider).valueOrNull?.selected;
    final specs = ref.watch(vehicleCatalogueProvider).valueOrNull;
    final spec =
        vehicle == null || specs == null
            ? null
            : findVehicleSpec(specs, vehicle.specId);
    if (vehicle == null || spec == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Trip fuel & charging')),
        body: Center(
          child: TextButton(
            onPressed: () => context.push('/vehicles'),
            child: const Text('Select a saved vehicle'),
          ),
        ),
      );
    }
    final nav = ref.watch(navigationProvider(widget.preview.stationId));
    final route = nav.route ?? widget.preview;
    final session = ref.watch(tripEnergyProvider(route.stationId));
    final signature =
        '${vehicle.id}/${vehicle.specId}/${vehicle.rangeKm}/${vehicle.efficiency}';
    if (_loadedProfile != signature) {
      _loadedProfile = signature;
      _target = spec.electric ? 80 : 100;
      _applied = false;
      _error = null;
      _price.clear();
      if (session != null &&
          session.vehicle.id == vehicle.id &&
          session.vehicle.specId == vehicle.specId &&
          !session.needsLevel) {
        _level =
            (session.remainingKm / vehicle.rangeKm * 100)
                .clamp(0, 100)
                .toDouble();
        _reserve = session.reservePercent;
        _target = session.targetPercent;
        _price.text = session.price?.toString() ?? '';
        _applied = true;
      }
    }
    final validSession =
        _applied &&
        session != null &&
        !session.needsLevel &&
        session.vehicle.id == vehicle.id &&
        session.vehicle.specId == vehicle.specId &&
        session.vehicle.rangeKm == vehicle.rangeKm &&
        session.vehicle.efficiency == vehicle.efficiency;
    final fraction = nav.route == route ? nav.progressFraction : 0.0;
    final plan =
        validSession
            ? planTripEnergy(
              spec: spec,
              vehicle: vehicle,
              remainingRangeKm: session.remainingKm,
              routeKm: route.distanceMeters / 1000,
              stations: route.routeStations.items,
              progressFraction: fraction,
              reservePercent: session.reservePercent,
              targetPercent: session.targetPercent,
            )
            : null;
    final prices =
        ref.watch(energyPriceBookProvider).valueOrNull ??
        EnergyPriceBook(const []);
    final cost =
        plan == null
            ? null
            : estimateTripCost(
              plan: plan,
              vehicle: vehicle,
              spec: spec,
              origin: nav.position ?? route.origin,
              book: prices,
              override: session!.price,
            );
    return Scaffold(
      appBar: AppBar(title: const Text('Trip fuel & charging')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(spec.title, style: Theme.of(context).textTheme.titleLarge),
          Text(spec.variant),
          Text(
            '${vehicle.rangeKm.round()} km full-range estimate · ${vehicle.efficiency.toStringAsFixed(1)} km/${energyUnit(spec.energy)}',
          ),
          const SizedBox(height: 16),
          Text(
            'Current ${spec.electric ? 'battery' : 'fuel'} level: ${_level.round()}%',
          ),
          Slider(
            key: const Key('trip-level'),
            value: _level,
            min: 0,
            max: 100,
            divisions: 100,
            label: '${_level.round()}%',
            onChanged:
                (v) => setState(() {
                  _level = v;
                  _applied = false;
                }),
          ),
          Text('Keep a reserve: ${_reserve.round()}%'),
          Slider(
            value: _reserve,
            min: 5,
            max: 40,
            divisions: 7,
            label: '${_reserve.round()}%',
            onChanged:
                (v) => setState(() {
                  _reserve = v;
                  _applied = false;
                }),
          ),
          Text('After each stop, plan up to: ${_target.round()}%'),
          Slider(
            value: _target,
            min: 50,
            max: 100,
            divisions: 10,
            label: '${_target.round()}%',
            onChanged:
                (v) => setState(() {
                  _target = v;
                  _applied = false;
                }),
          ),
          EnergyRateView(
            rate: prices.forPoint(spec.energy, nav.position ?? route.origin),
            unit: energyUnit(spec.energy),
          ),
          if (['unavailable', 'partial'].contains(prices.status))
            const Text(
              'Some price sources could not refresh. Dated references and estimated rates remain available.',
            ),
          TextButton.icon(
            onPressed: () => ref.invalidate(energyPriceBookProvider),
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh reference rates'),
          ),
          ExpansionTile(
            title: const Text('Edit price (optional)'),
            subtitle: const Text('Leave blank to use automatic rates'),
            children: [
              TextField(
                key: const Key('trip-price-override'),
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() => _applied = false),
                decoration: InputDecoration(
                  labelText: 'Your price override (optional)',
                  prefixText: '₹ ',
                  suffixText: '/${energyUnit(spec.energy)}',
                  helperText:
                      'Applied to all trip energy. Clear to return to automatic rates.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed:
                nav.rerouting || nav.phase == NavigationPhase.starting
                    ? null
                    : () {
                      final price =
                          _price.text.trim().isEmpty
                              ? null
                              : double.tryParse(_price.text.trim());
                      if (_price.text.trim().isNotEmpty &&
                          (price == null ||
                              !price.isFinite ||
                              price <= 0 ||
                              price > 10000)) {
                        setState(
                          () =>
                              _error =
                                  'Enter a price above 0 and up to ₹10,000, or leave it blank.',
                        );
                        return;
                      }
                      ref
                          .read(tripEnergyProvider(route.stationId).notifier)
                          .configure(
                            vehicle: vehicle,
                            spec: spec,
                            levelPercent: _level,
                            reservePercent: _reserve,
                            targetPercent: _target,
                            price: price,
                            navigation: nav,
                          );
                      setState(() {
                        _applied = true;
                        _error = null;
                      });
                    },
            icon: const Icon(Icons.calculate_outlined),
            label: const Text('Calculate stop plan'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_applied && session?.needsLevel == true)
            const Text(
              'Update your current level after the navigation pause or charging / fuel stop.',
            ),
          if (nav.rerouting || nav.phase == NavigationPhase.starting)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Updating route…'),
            )
          else if (plan != null) ...[
            const SizedBox(height: 20),
            Text(
              plan.complete
                  ? (plan.stops.isEmpty
                      ? 'Estimated range covers this trip'
                      : '${plan.stops.length} suggested stop${plan.stops.length == 1 ? '' : 's'}')
                  : 'A complete stop plan could not be found',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              '${plan.routeKm.toStringAsFixed(1)} km remaining on route · ${session!.remainingKm.round()} km estimated range',
            ),
            if (plan.complete)
              Text(
                'Estimated arrival reserve: ${(plan.arrivalRangeKm / vehicle.rangeKm * 100).round()}%',
              )
            else
              Text(
                'Mapped compatible coverage runs out near ${(plan.gapAfterKm ?? 0).round()} km from your current route position. Refuel / charge earlier or choose another route.',
              ),
            if (!route.routeStations.available)
              const Text(
                'Station data could not be loaded. Refresh directions to check compatible stops.',
              ),
            if (route.routeStations.truncated)
              const Text(
                'The station list is incomplete for this long route. Later stops may be missing.',
              ),
            Text(
              '${plan.compatibleCount} mapped compatible points ahead · ${plan.unlistedCount} points without enough compatibility detail',
            ),
            if (spec.electric && spec.connectors.isEmpty)
              const Text(
                'This vehicle uses proprietary charging. No mapped public connector is automatically treated as compatible. Check the manufacturer network.',
              ),
            const SizedBox(height: 12),
            Text(
              'Estimated trip energy: ${plan.consumptionUnits.toStringAsFixed(1)} ${energyUnit(spec.energy)}',
            ),
            if (cost != null)
              TripCostView(
                cost: cost,
                unit: energyUnit(spec.energy),
                electric: spec.electric,
                complete: plan.complete,
              ),
            const Text(
              'Energy cost excludes tolls, parking and operator session fees. Charging time is not estimated without a verified charging curve and charger power.',
            ),
            for (var i = 0; i < plan.stops.length; i++)
              _StopCard(
                stop: plan.stops[i],
                number: i + 1,
                spec: spec,
                vehicle: vehicle,
                route: route,
                cost: cost?.stops[i],
              ),
            const SizedBox(height: 16),
            const Text(
              'Estimates use your selected range and level, plus a 5 km access contingency and twice each stop’s mapped distance from the route. These are planning allowances, not measured road detours. Matching uses fuel category or connector only; verify fuel grade in your handbook. Road access, operating hours, stock and charger availability must be checked. No vehicle telemetry, live traffic or live charger status is used.',
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Fuel / battery level is entered by you. Range decreases with tracked route progress; update the level after refuelling, charging, or driving while navigation was paused. Plan or edit only when safely stopped.',
          ),
          const OsmAttribution(),
        ],
      ),
    );
  }
}

class _StopCard extends ConsumerWidget {
  const _StopCard({
    required this.stop,
    required this.number,
    required this.spec,
    required this.vehicle,
    required this.route,
    this.cost,
  });
  final EnergyStop stop;
  final int number;
  final VehicleSpec spec;
  final SavedVehicle vehicle;
  final DrivingRoute route;
  final StopCost? cost;
  Future<void> navigate(
    BuildContext context,
    WidgetRef ref,
    TripStation station,
  ) async {
    ref
        .read(navigationProvider(route.stationId).notifier)
        .pause(
          'Navigation paused for a planned stop. Return to resume the original destination.',
        );
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder:
            (_) => DirectionsScreen(
              station: FuelStation(
                id: station.id,
                name: station.name,
                brand: station.brand,
                latitude: station.point.latitude,
                longitude: station.point.longitude,
                distanceMeters: 0,
                verificationStatus: 'UNVERIFIED',
                fuels: const [],
                isEv: station.isEv,
              ),
            ),
      ),
    );
    if (context.mounted) {
      ref.read(tripEnergyProvider(route.stationId).notifier).requireLevel();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$number. ${stop.station.name}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '${stop.distanceKm.toStringAsFixed(1)} km ahead on route · ${(stop.station.offsetMeters / 1000).toStringAsFixed(1)} km from route',
          ),
          Text('Estimated range at stop: ${stop.arrivalRangeKm.round()} km'),
          Text(
            'Add approximately ${stop.addRangeKm.round()} km of range (${(stop.addRangeKm / vehicle.efficiency).toStringAsFixed(1)} ${energyUnit(spec.energy)} by your mileage estimate).',
          ),
          const Text(
            'Check actual tank / battery capacity before topping up. Road access is checked when you request directions.',
          ),
          if (cost != null) ...[
            Text(
              'Estimated top-up cost: ${costRange(cost!.amount, cost!.low, cost!.high)}',
            ),
            Text(
              '${cost!.units.toStringAsFixed(1)} ${energyUnit(spec.energy)} ${spec.electric ? 'including charging allowance' : 'to buy'}',
            ),
            EnergyRateView(rate: cost!.rate, unit: energyUnit(spec.energy)),
          ],
          TextButton.icon(
            onPressed: () => navigate(context, ref, stop.station),
            icon: const Icon(Icons.directions),
            label: const Text('Check road route / navigate to stop'),
          ),
          if (stop.backup != null) ...[
            Text('Alternative: ${stop.backup!.name}'),
            TextButton(
              onPressed: () => navigate(context, ref, stop.backup!),
              child: const Text('Directions to alternative'),
            ),
          ] else
            const Text(
              'No other mapped compatible point within this leg’s range was found.',
            ),
        ],
      ),
    ),
  );
}
