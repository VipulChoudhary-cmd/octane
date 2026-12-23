import 'package:octane/features/stations/discovery_tools.dart';
import 'package:octane/core/theme/components.dart';
import 'package:octane/features/stations/fuel_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/features/map/map_screen.dart';
import 'package:octane/features/stations/discovery_format.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_verification_label.dart';
import 'package:octane/features/stations/ev_charging.dart';
import 'package:octane/features/places/place_search_screen.dart';
import 'package:octane/features/places/place.dart';

class NearbyScreen extends ConsumerStatefulWidget {
  const NearbyScreen({super.key, this.onViewOnMap});
  final ValueChanged<FuelStation>? onViewOnMap;
  @override
  ConsumerState<NearbyScreen> createState() => _NearbyScreenState();
}

class _NearbyScreenState extends ConsumerState<NearbyScreen> {
  final _search = TextEditingController();
  @override
  void initState() {
    super.initState();
    _search.text = ref.read(nearbyControllerProvider).filters.query;
    Future.microtask(() {
      if (!mounted) return;
      final state = ref.read(nearbyControllerProvider);
      if (state.result == null && !state.loading && state.error == null) {
        ref.read(nearbyControllerProvider.notifier).refresh();
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clear() {
    _search.clear();
    ref.read(nearbyControllerProvider.notifier).clear();
  }

  void _viewOnMap(FuelStation station) {
    ref.read(selectedMapPlaceProvider.notifier).state = null;
    ref.read(selectedMapStationProvider.notifier).state = station;
    if (widget.onViewOnMap != null) {
      widget.onViewOnMap!(station);
    } else {
      context.go('/map');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(nearbyControllerProvider);
    ref.listen(nearbyControllerProvider.select((s) => s.filters.query), (
      _,
      query,
    ) {
      if (_search.text != query) _search.text = query;
    });
    final controller = ref.read(nearbyControllerProvider.notifier);
    final catalog = ref.watch(discoveryCatalogProvider);
    final filters = state.filters;
    final visible = ref.watch(visibleStationsProvider)(state.result);
    final maxRadius =
        state.result?.maxRadiusMeters ?? catalog.valueOrNull?.maxRadiusMeters;
    final radii =
        <double>{
            500,
            1000,
            2000,
            5000,
            filters.radiusMeters,
            if (maxRadius != null && maxRadius >= 10000) 10000,
            if (maxRadius != null && maxRadius >= 50000) 50000,
            if (maxRadius != null && maxRadius >= 100000) 100000,
          }.where((r) => maxRadius == null || r <= maxRadius).toList()
          ..sort();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nearby stations'),
        actions: [
          const DiscoveryTools(),
          IconButton(
            tooltip: 'Refresh stations',
            onPressed: state.loading ? null : () => controller.refresh(),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Retry location / recenter',
            onPressed:
                state.loading ? null : () => controller.refresh(recenter: true),
            icon: const Icon(Icons.my_location),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: controller.refresh,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            const LocationSearchBar(),
            if (state.result?.cached == true)
              CacheMessage(
                state.result!.cacheNotice,
                () => controller.refresh(),
              ),
            Text(
              style: Theme.of(context).textTheme.bodySmall,
              '${formatDistance(filters.radiusMeters)} radius · ${state.placeLabel != null
                  ? 'Near ${state.placeLabel}'
                  : state.hasLocation
                  ? 'From your location'
                  : 'Waiting for location'}',
            ),
            if (state.placeLabel != null)
              const Text(
                'Distances are from the searched place. Tap the location button to return to your GPS position.',
              ),
            const SizedBox(height: 8),
            TextField(
              // Station type is selected independently of fuel/connector products.
              controller: _search,
              textInputAction: TextInputAction.search,
              maxLength: 200,
              onChanged: controller.setQuery,
              decoration: InputDecoration(
                hintText: 'Search name, brand or locality',
                prefixIcon: const Icon(Icons.search),
                counterText: '',
                suffixIcon: IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _search.clear();
                    controller.setQuery('');
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            const StationTypeFilter(),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading: const Icon(Icons.tune_rounded),
              title: Text(filters.restricted ? 'Filters active' : 'Filters'),
              subtitle: const Text(
                'Fuel, availability, verification and radius',
              ),
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Offered fuels · match any selection'),
                ),
                catalog.when(
                  loading:
                      () => const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('Loading fuel catalog…'),
                      ),
                  error:
                      (_, __) => Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Fuel catalog could not be loaded. Other filters still work.',
                            ),
                          ),
                          TextButton(
                            onPressed:
                                () => ref.invalidate(discoveryCatalogProvider),
                            child: const Text('Retry fuels'),
                          ),
                        ],
                      ),
                  data:
                      (data) => SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 8,
                          children:
                              data.fuels
                                  .map(
                                    (fuel) => FilterChip(
                                      label: Text(fuel.name),
                                      selected: filters.fuelIds.contains(
                                        fuel.id,
                                      ),
                                      onSelected:
                                          (selected) => controller.setFilters(
                                            filters.copyWith(
                                              fuelIds: [
                                                ...filters.fuelIds.where(
                                                  (id) => id != fuel.id,
                                                ),
                                                if (selected) fuel.id,
                                              ],
                                            ),
                                          ),
                                    ),
                                  )
                                  .toList(),
                        ),
                      ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  isDense: MediaQuery.textScalerOf(context).scale(14) <= 16,
                  itemHeight: null,
                  key: ValueKey('availability-${filters.availability}'),
                  initialValue: filters.availability ?? 'ALL',
                  decoration: const InputDecoration(
                    labelText: 'Reported availability',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'ALL',
                      child: Text('All availability states'),
                    ),
                    DropdownMenuItem(
                      value: 'AVAILABLE',
                      child: Text(
                        'Available (fresh ≤${state.result?.freshMinutes ?? 30} min)',
                      ),
                    ),
                    const DropdownMenuItem(
                      value: 'UNAVAILABLE',
                      child: Text('Unavailable (fresh)'),
                    ),
                    const DropdownMenuItem(
                      value: 'LIMITED',
                      child: Text('Limited (fresh)'),
                    ),
                    const DropdownMenuItem(
                      value: 'UNKNOWN',
                      child: Text('Unknown'),
                    ),
                    const DropdownMenuItem(
                      value: 'STALE',
                      child: Text('Stale reports'),
                    ),
                  ],
                  onChanged:
                      (value) => controller.setFilters(
                        filters.copyWith(
                          availability: value,
                          clearAvailability: value == 'ALL',
                        ),
                      ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  isDense: MediaQuery.textScalerOf(context).scale(14) <= 16,
                  itemHeight: null,
                  key: ValueKey('verification-${filters.verification}'),
                  initialValue: filters.verification,
                  decoration: const InputDecoration(
                    labelText: 'Station verification',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'ALL', child: Text('All stations')),
                    DropdownMenuItem(
                      value: 'VERIFIED',
                      child: Text('Verified stations'),
                    ),
                    DropdownMenuItem(
                      value: 'UNVERIFIED',
                      child: Text('Unverified stations'),
                    ),
                  ],
                  onChanged:
                      (value) => controller.setFilters(
                        filters.copyWith(verification: value),
                      ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<double>(
                  isExpanded: true,
                  isDense: MediaQuery.textScalerOf(context).scale(14) <= 16,
                  itemHeight: null,
                  key: ValueKey('radius-${filters.radiusMeters}'),
                  initialValue: filters.radiusMeters,
                  decoration: const InputDecoration(labelText: 'Search radius'),
                  items:
                      radii
                          .map(
                            (r) => DropdownMenuItem(
                              value: r,
                              child: Text(formatDistance(r)),
                            ),
                          )
                          .toList(),
                  onChanged:
                      (value) => controller.setFilters(
                        filters.copyWith(radiusMeters: value),
                      ),
                ),
                const Notice(
                  'Nearest first · Straight-line distances, not road travel distances',
                  icon: Icons.sort_rounded,
                ),
              ],
            ),
            if (filters.restricted ||
                filters.radiusMeters !=
                    (state.result?.defaultRadiusMeters ?? 5000))
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _clear,
                  child: const Text('Clear all filters'),
                ),
              ),
            if (state.loading) ...[
              const LinearProgressIndicator(),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  state.hasLocation
                      ? 'Loading stations…'
                      : 'Finding your location…',
                ),
              ),
            ],
            if (state.error != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Notice(discoveryError(state.error!), error: true),
                      if (state.result != null)
                        const Text(
                          'Showing previous results; refresh did not complete.',
                        ),
                      TextButton(
                        onPressed:
                            () => controller.refresh(
                              recenter: !state.hasLocation,
                            ),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            if (state.result != null &&
                !state.loading &&
                state.error == null &&
                visible.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Column(
                  children: [
                    const Icon(Icons.local_gas_station_outlined, size: 48),
                    Text(
                      filters.restricted
                          ? 'No stations match your search and filters.'
                          : 'No stations nearby within this radius. Try a larger radius or explore another area on the map.',
                    ),
                    if (filters.restricted)
                      TextButton(
                        onPressed: _clear,
                        child: const Text('Clear filters'),
                      ),
                  ],
                ),
              ),
            if (state.result?.hasMore == true)
              const Text(
                'Showing the nearest 100 matches. Narrow your search or radius for more specific results.',
              ),
            if (state.result != null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Last reported availability may have changed.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),

              if (state.loading)
                const Text('Showing previous results while updating.'),
              ...visible.map((station) => _stationCard(station, state)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stationCard(FuelStation station, NearbyState state) {
    final selected = state.filters.fuelIds;
    final fuels = [...station.fuels]..sort(
      (a, b) => (selected.contains(b.id) ? 1 : 0).compareTo(
        selected.contains(a.id) ? 1 : 0,
      ),
    );
    final shown =
        selected.isEmpty
            ? fuels.take(3)
            : fuels.where((fuel) => selected.contains(fuel.id));

    return Card(
      child: InkWell(
        onTap:
            () => showStationDetails(
              context,
              station,
              onViewOnMap: _viewOnMap,
              policy: state.result,
            ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      station.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatDistance(station.distanceMeters),
                    style: Theme.of(context).textTheme.titleMedium!.copyWith(
                      color: Theme.of(context).colorScheme.secondary,
                    ),
                  ),
                ],
              ),
              if (station.brand.isNotEmpty)
                Text(
                  station.brand,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              if (station.address.isNotEmpty || station.locality.isNotEmpty)
                Text(
                  station.address.isNotEmpty
                      ? station.address
                      : station.locality,
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              StationVerificationLabel(station: station),
              const SizedBox(height: 8),
              ...shown.map(
                (fuel) => FuelStatus(
                  fuel,
                  policy: state.result,
                  compact: true,
                  selected: selected.contains(fuel.id),
                ),
              ),
              if (fuels.isEmpty)
                const Text('Fuel offerings have not yet been established.'),
              if (selected.isEmpty && fuels.length > 3)
                Text('+${fuels.length - 3} more fuels in details'),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed:
                        () => context.push(
                          '/stations/${station.id}',
                          extra: station,
                        ),
                    icon: const Icon(Icons.info_outline),
                    label: const Text('Open station details'),
                  ),
                  FavouriteButton(station.id, station: station),
                  TextButton.icon(
                    onPressed: () => _viewOnMap(station),
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('View on map'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
