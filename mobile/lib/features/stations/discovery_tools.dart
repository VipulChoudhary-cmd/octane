import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/stations/fuel_status.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/directions/directions_screen.dart';

SharedPreferences? _store;
String? readSetting(String key) => _store?.getString(key);
Future<void> saveSetting(String key, String value) async {
  await _store?.setString(key, value);
}

Future<void> loadPreferences() async {
  try {
    _store = await SharedPreferences.getInstance();
  } catch (_) {
    debugPrint('Preferences unavailable');
  }
}

final _account = Provider(
  (ref) => ref.watch(authControllerProvider.select((s) => s.userId ?? 'guest')),
);
List<String> _read(String key) {
  try {
    return _store?.getStringList(key)?.toSet().toList() ?? [];
  } catch (_) {
    return [];
  }
}

final initialFuelsProvider = Provider((ref) {
  final key = ref.watch(_account);
  return _read('auto.$key').isEmpty ? <String>[] : _read('fuels.$key');
});
final _favorites = StateProvider(
  (ref) =>
      _read('stars.${ref.watch(_account)}')
          .where((id) => !excludedDirectoryStationIds.contains(id))
          .take(500)
          .toList(),
);
final favouriteStationIdsProvider = _favorites;
final _savingFavourite = StateProvider((ref) => false);
final _hide = StateProvider(
  (ref) => readSetting('hide.${ref.watch(_account)}') == 'on',
);
final mapHideUnavailableProvider = _hide;
void _setHide(WidgetRef ref, bool value) {
  ref.read(_hide.notifier).state = value;
  unawaited(saveSetting('hide.${ref.read(_account)}', value ? 'on' : 'off'));
}

enum Order { recommended, nearest, latest }

final _order = StateProvider((ref) {
  final value = readSetting('order.${ref.watch(_account)}');
  return Order.values.firstWhere(
    (item) => item.name == value,
    orElse: () => Order.recommended,
  );
});
void _setOrder(WidgetRef ref, Order value) {
  ref.read(_order.notifier).state = value;
  unawaited(saveSetting('order.${ref.read(_account)}', value.name));
}

List<FuelStation> visibleStations(
  NearbyStations? source,
  List<String> ids,
  bool hide,
  Order order,
) {
  if (source == null) return [];
  final now = DateTime.now().toUtc();
  final ranks = <String, int>{};
  final times = <String, int>{};
  final result = <FuelStation>[];
  for (final s in source.stations) {
    if (excludedDirectoryStationIds.contains(s.id)) continue;
    final fuels = s.fuels.where((f) => ids.isEmpty || ids.contains(f.id));
    if (ids.isNotEmpty && fuels.isEmpty) continue;
    var rank = fuels.isEmpty ? 1 : 2;
    for (final f in fuels) {
      final t = f.reportedAt;
      if (t != null &&
          !t.isAfter(now) &&
          t.millisecondsSinceEpoch > (times[s.id] ?? 0)) {
        times[s.id] = t.millisecondsSinceEpoch;
      }
      final stale =
          t == null ||
          t.isAfter(now) ||
          f.freshness == 'STALE' ||
          f.freshness == 'UNKNOWN' ||
          now.difference(t) > Duration(hours: source.staleHours);
      final r =
          stale
              ? 1
              : switch (f.availability) {
                FuelAvailability.available => 0,
                FuelAvailability.unavailable => 2,
                _ => 1,
              };
      if (r < rank) rank = r;
    }
    if (hide && rank == 2) continue;
    ranks[s.id] = rank;
    result.add(s);
  }
  double distance(FuelStation s) =>
      s.hasDistance ? s.distanceMeters : double.infinity;
  return result..sort((a, b) {
    final first = switch (order) {
      Order.recommended => ranks[a.id]!.compareTo(ranks[b.id]!),
      Order.latest => (times[b.id] ?? 0).compareTo(times[a.id] ?? 0),
      _ => 0,
    };
    if (first != 0) return first;
    final d = distance(a).compareTo(distance(b));
    return d != 0 ? d : a.id.compareTo(b.id);
  });
}

final visibleStationsProvider = Provider((ref) {
  final evOnly = ref.watch(
    nearbyControllerProvider.select((s) => s.filters.evOnly),
  );
  final ids = ref.watch(
    nearbyControllerProvider.select((s) => s.filters.fuelIds),
  );
  final hide = ref.watch(_hide);
  final order = ref.watch(_order);
  return (NearbyStations? data) =>
      visibleStations(
        data,
        ids,
        hide,
        order,
      ).where((s) => !evOnly || s.isEv).toList();
});

class DiscoveryTools extends ConsumerWidget {
  const DiscoveryTools({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'Filters and favourites',
    icon: const Icon(Icons.tune_rounded),
    onPressed: () {
      final key = ref.read(_account);
      final fuels = _read('fuels.$key');
      bool auto = _read('auto.$key').isNotEmpty;
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder:
            (sheet) => StatefulBuilder(
              builder:
                  (context, update) => Consumer(
                    builder: (context, ref, _) {
                      if (key != ref.watch(_account)) {
                        return const Text('Account changed');
                      }
                      final catalog = ref.watch(discoveryCatalogProvider);
                      final controller = ref.read(
                        nearbyControllerProvider.notifier,
                      );
                      final filters =
                          ref.watch(nearbyControllerProvider).filters;
                      return SafeArea(
                        child: ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(20),
                          children: [
                            ListTile(
                              leading: const Icon(Icons.star_rounded),
                              title: const Text('Favourites'),
                              onTap: () {
                                final nav = Navigator.of(context);
                                nav.pop();
                                nav.push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const FavouritesScreen(),
                                  ),
                                );
                              },
                            ),
                            SwitchListTile(
                              title: const Text('Hide unavailable'),
                              value: ref.watch(_hide),
                              onChanged: (v) => _setHide(ref, v),
                            ),
                            DropdownButton<Order>(
                              value: ref.watch(_order),
                              isExpanded: true,
                              items: const [
                                DropdownMenuItem(
                                  value: Order.recommended,
                                  child: Text('Nearby · Recommended'),
                                ),
                                DropdownMenuItem(
                                  value: Order.nearest,
                                  child: Text('Nearby · Nearest'),
                                ),
                                DropdownMenuItem(
                                  value: Order.latest,
                                  child: Text('Nearby · Latest report'),
                                ),
                              ],
                              onChanged: (v) => _setOrder(ref, v!),
                            ),
                            Text(
                              'Preferred fuels',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            catalog.when(
                              loading: () => const LinearProgressIndicator(),
                              error:
                                  (_, __) =>
                                      const Text('Fuel catalog unavailable'),
                              data:
                                  (c) => Wrap(
                                    spacing: 8,
                                    children: [
                                      for (final f in c.fuels)
                                        FilterChip(
                                          label: Text(f.name),
                                          selected: fuels.contains(f.id),
                                          onSelected:
                                              (v) => update(() {
                                                if (v) {
                                                  fuels.add(f.id);
                                                } else {
                                                  fuels.remove(f.id);
                                                }
                                              }),
                                        ),
                                    ],
                                  ),
                            ),
                            SwitchListTile(
                              title: const Text('Apply on launch'),
                              value: auto,
                              onChanged: (v) => update(() => auto = v),
                            ),
                            Wrap(
                              children: [
                                TextButton(
                                  onPressed:
                                      () => update(() {
                                        fuels.clear();
                                        auto = false;
                                      }),
                                  child: const Text('Reset'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    controller.setFilters(
                                      filters.copyWith(fuelIds: []),
                                    );
                                    Navigator.pop(context);
                                  },
                                  child: const Text('Show all fuels'),
                                ),
                                FilledButton(
                                  onPressed: () async {
                                    final saved =
                                        await _store?.setStringList(
                                              'fuels.$key',
                                              fuels,
                                            ) ==
                                            true &&
                                        await _store?.setStringList(
                                              'auto.$key',
                                              auto ? ['1'] : [],
                                            ) ==
                                            true;
                                    if (!context.mounted ||
                                        key != ref.read(_account)) {
                                      return;
                                    }
                                    if (!saved) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Preferences could not be saved',
                                          ),
                                        ),
                                      );
                                    }
                                    controller.setFilters(
                                      filters.copyWith(fuelIds: [...fuels]),
                                    );
                                    Navigator.pop(context);
                                  },
                                  child: const Text('Save and apply'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            ),
      );
    },
  );
}

class StationActions extends ConsumerWidget {
  const StationActions(this.station, {super.key});
  final FuelStation station;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    children: [
      FavouriteButton(station.id, station: station),
      TextButton.icon(
        onPressed: () => directions(context, station),
        icon: const Icon(Icons.directions_rounded),
        label: const Text('Get directions'),
      ),
    ],
  );
}

class FavouriteButton extends ConsumerWidget {
  const FavouriteButton(this.id, {this.station, super.key});
  final String id;
  final FuelStation? station;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(_favorites);
    final saved = ids.contains(id);
    return IconButton(
      tooltip: saved ? 'Remove favourite' : 'Add favourite',
      isSelected: saved,
      icon: Icon(
        saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      ),
      onPressed:
          ref.watch(_savingFavourite) ||
                  excludedDirectoryStationIds.contains(id)
              ? null
              : () async {
                if (ref.read(_savingFavourite)) return;
                if (!saved && ids.length >= 500) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Remove a favourite before saving another (500 maximum).',
                      ),
                    ),
                  );
                  return;
                }
                final account = ref.read(_account);
                final idsController = ref.read(_favorites.notifier);
                final busyController = ref.read(_savingFavourite.notifier);
                final next = saved ? ([...ids]..remove(id)) : [...ids, id];
                ref.read(_savingFavourite.notifier).state = true;
                ref.read(_favorites.notifier).state = next;
                bool success = false;
                try {
                  success =
                      await _store?.setStringList('stars.$account', next) ==
                      true;
                  if (success && !saved && station != null) {
                    await _store?.setString(
                      'star-info.$account.$id',
                      jsonEncode({
                        'name': station!.name,
                        'address': station!.address,
                      }),
                    );
                  } else if (success && saved) {
                    await _store?.remove('star-info.$account.$id');
                  }
                } catch (_) {
                  // The id-list write determines whether the favourite was saved.
                } finally {
                  if (idsController.mounted && !success) {
                    idsController.state = ids;
                  }
                  if (busyController.mounted) busyController.state = false;
                }
                if (!success && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Could not save favourites')),
                  );
                }
              },
    );
  }
}

class FavouritesScreen extends ConsumerWidget {
  const FavouritesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(_favorites);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Favourites'),
        actions: [
          IconButton(
            onPressed:
                () => ref.read(discoveryRevisionProvider.notifier).state++,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body:
          ids.isEmpty
              ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Tap the heart on a station to save it here. Favourites stay on this device for your current account.',
                  ),
                ),
              )
              : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                itemCount: ids.length,
                itemBuilder:
                    (_, i) => Consumer(
                      builder: (context, ref, _) {
                        final id = ids[i];
                        return ref
                            .watch(stationDetailsProvider(id))
                            .when(
                              loading:
                                  () => const SizedBox(
                                    height: 140,
                                    child: Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                  ),
                              error:
                                  (_, __) => ListTile(
                                    title: Text(_savedName(ref, id)),
                                    subtitle: const Text(
                                      'Station could not be refreshed. Connect and retry.',
                                    ),
                                    trailing: FavouriteButton(id),
                                  ),
                              data: (data) {
                                final s = data.station;
                                return Card(
                                  child: Column(
                                    children: [
                                      ListTile(
                                        title: Text(s.name),
                                        trailing: const Icon(
                                          Icons.chevron_right,
                                        ),
                                        onTap:
                                            () => context.push(
                                              '/stations/$id',
                                              extra: s,
                                            ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                        ),
                                        child: Column(
                                          children: [
                                            if (s.fuels.isEmpty)
                                              const Text('No listed fuels'),
                                            for (final fuel in s.fuels)
                                              FuelStatus(
                                                fuel,
                                                compact: true,
                                                policy: data.policy,
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (s.cachedAt != null)
                                        CacheMessage(
                                          s.cacheNotice,
                                          () => ref.invalidate(
                                            stationDetailsProvider(id),
                                          ),
                                        ),
                                      StationActions(s),
                                    ],
                                  ),
                                );
                              },
                            );
                      },
                    ),
              ),
    );
  }
}

String _savedName(WidgetRef ref, String id) {
  try {
    return (jsonDecode(
                  readSetting('star-info.${ref.read(_account)}.$id') ?? '{}',
                )
                as Map)['name']
            as String? ??
        'Saved station';
  } catch (_) {
    return 'Saved station';
  }
}

Future<void> directions(BuildContext context, FuelStation station) async {
  if (!station.latitude.isFinite ||
      !station.longitude.isFinite ||
      station.latitude.abs() > 90 ||
      station.longitude.abs() > 180) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Invalid station coordinates')),
    );
    return;
  }
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(builder: (_) => DirectionsScreen(station: station)),
  );
}

/// Retry only the currently visible public read, never a contribution.
class CacheMessage extends StatefulWidget {
  const CacheMessage(this.text, this.retry, {super.key});
  final String text;
  final VoidCallback retry;
  @override
  State<CacheMessage> createState() => _CacheMessageState();
}

class _CacheMessageState extends State<CacheMessage> {
  late final Timer timer;
  late final AppLifecycleListener lifecycle;
  void refresh() {
    if (mounted &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      widget.retry();
    }
  }

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onResume: refresh);
    timer = Timer.periodic(const Duration(seconds: 45), (_) => refresh());
  }

  @override
  void dispose() {
    timer.cancel();
    lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Row(
      children: [
        const SizedBox(width: 16),
        const Icon(Icons.cloud_off_outlined, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            widget.text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSecondaryContainer,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Retry connection',
          onPressed: widget.retry,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
  );
}

class DiscoveryStrip extends ConsumerWidget {
  const DiscoveryStrip(
    this.count, {
    required this.partial,
    this.mappedTotal,
    this.areaCount,
    this.clusterCount = 0,
    super.key,
  });
  final int count;
  final bool partial;
  final int? mappedTotal, areaCount;
  final int clusterCount;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = ref.watch(nearbyControllerProvider).filters;
    final catalog = ref.watch(discoveryCatalogProvider).valueOrNull;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                mappedTotal == null
                    ? '$count stations loaded${partial ? ' · partial' : ''}'
                    : '$mappedTotal mapped in Maharashtra',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Hide unavailable',
              isSelected: ref.watch(_hide),
              selectedIcon: const Icon(Icons.filter_alt_rounded),
              onPressed: () => _setHide(ref, !ref.read(_hide)),
              icon: const Icon(Icons.filter_alt_outlined),
            ),
            PopupMenuButton<Order>(
              tooltip: 'Sort stations',
              initialValue: ref.watch(_order),
              icon: const Icon(Icons.sort_rounded),
              onSelected: (v) => _setOrder(ref, v),
              itemBuilder:
                  (_) => const [
                    PopupMenuItem(
                      value: Order.recommended,
                      child: Text('Recommended'),
                    ),
                    PopupMenuItem(value: Order.nearest, child: Text('Nearest')),
                    PopupMenuItem(
                      value: Order.latest,
                      child: Text('Latest report'),
                    ),
                  ],
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            areaCount == null
                ? 'Nearby results · move the map to explore'
                : '$areaCount matching stations in loaded area${clusterCount > 0 ? ' · $clusterCount groups' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (catalog != null)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final f in catalog.fuels)
                  FilterChip(
                    label: Text(f.name),
                    selected: filters.fuelIds.contains(f.id),
                    onSelected:
                        (on) => ref
                            .read(nearbyControllerProvider.notifier)
                            .setFilters(
                              filters.copyWith(
                                fuelIds: [
                                  ...filters.fuelIds.where((id) => id != f.id),
                                  if (on) f.id,
                                ],
                              ),
                            ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

final appearanceProvider = StateProvider(
  (ref) => ThemeMode.values.firstWhere(
    (mode) => mode.name == readSetting('appearance'),
    orElse: () => ThemeMode.system,
  ),
);

class PreferencePanel extends ConsumerWidget {
  const PreferencePanel({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Preferences', style: Theme.of(context).textTheme.titleLarge),
      const ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('Preferred fuels & filters'),
        trailing: DiscoveryTools(),
      ),
      DropdownButtonFormField<ThemeMode>(
        initialValue: ref.watch(appearanceProvider),
        decoration: const InputDecoration(labelText: 'Appearance'),
        items: const [
          DropdownMenuItem(
            value: ThemeMode.system,
            child: Text('Device theme'),
          ),
          DropdownMenuItem(value: ThemeMode.light, child: Text('Light')),
          DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark')),
        ],
        onChanged: (value) {
          if (value != null) {
            ref.read(appearanceProvider.notifier).state = value;
            saveSetting('appearance', value.name);
          }
        },
      ),
      const SizedBox(height: 16),
      Text('Application', style: Theme.of(context).textTheme.titleLarge),
      ListTile(
        leading: const Icon(Icons.directions_car_outlined),
        title: const Text('My Vehicle'),
        subtitle: const Text('Saved vehicles · fuel & charging trip planner'),
        onTap: () => context.push('/vehicles'),
      ),
      ListTile(
        leading: const Icon(Icons.star_outline_rounded),
        title: const Text('Favourites'),
        onTap:
            () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const FavouritesScreen()),
            ),
      ),
      const ListTile(
        leading: Icon(Icons.offline_pin_outlined),
        title: Text('Offline storage'),
        subtitle: Text(
          'Up to 500 cached stations. Reports require a connection.',
        ),
      ),
      const ListTile(
        leading: Icon(Icons.info_outline_rounded),
        title: Text('About Octane · 0.1.0'),
        subtitle: Text(
          'Directions send your starting point and destination to the routing service. Favourites stay on this device.',
        ),
      ),
    ],
  );
}
