import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/stations/fuel_status.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/station.dart';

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
  (ref) => _read('stars.${ref.watch(_account)}'),
);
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
  final ids = ref.watch(
    nearbyControllerProvider.select((s) => s.filters.fuelIds),
  );
  final hide = ref.watch(_hide);
  final order = ref.watch(_order);
  return (NearbyStations? data) => visibleStations(data, ids, hide, order);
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
                                    builder: (_) => const _Favourites(),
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
      _Star(station.id),
      TextButton.icon(
        onPressed: () => directions(context, station),
        icon: const Icon(Icons.directions_rounded),
        label: const Text('Get directions'),
      ),
    ],
  );
}

class _Star extends ConsumerWidget {
  const _Star(this.id);
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(_favorites);
    final saved = ids.contains(id);
    return IconButton(
      tooltip: saved ? 'Remove favourite' : 'Add favourite',
      icon: Icon(saved ? Icons.star_rounded : Icons.star_outline_rounded),
      onPressed: () async {
        final next = saved ? ([...ids]..remove(id)) : [...ids, id];
        ref.read(_favorites.notifier).state = next;
        if (await _store?.setStringList('stars.${ref.read(_account)}', next) !=
                true &&
            context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not save favourites')),
          );
        }
      },
    );
  }
}

class _Favourites extends ConsumerWidget {
  const _Favourites();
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
              ? const Center(child: Text('Star a station to save it here.'))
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
                              loading: () => const LinearProgressIndicator(),
                              error:
                                  (_, __) => ListTile(
                                    title: const Text('Station unavailable'),
                                    trailing: _Star(id),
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

Uri directionsUrl(FuelStation station, String mode) =>
    Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': [station.latitude, station.longitude].join(','),
      'travelmode': mode,
    });
Future<void> directions(BuildContext context, FuelStation s) async {
  void message(String text) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  if (!s.latitude.isFinite ||
      !s.longitude.isFinite ||
      s.latitude.abs() > 90 ||
      s.longitude.abs() > 180) {
    message('Invalid station coordinates');
    return;
  }
  final point = [s.latitude, s.longitude].join(',');
  final geo = Uri.parse('geo:0,0?q=$point');
  bool other = false;
  try {
    other = await canLaunchUrl(geo);
  } catch (_) {}
  if (!context.mounted) return;
  final mode = await showModalBottomSheet<String>(
    context: context,
    builder:
        (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry
                  in {
                    'driving': 'Driving',
                    'two-wheeler': 'Two-wheeler where available',
                    if (other) 'geo': 'Open in maps',
                    'copy': 'Copy coordinates',
                  }.entries)
                ListTile(
                  title: Text(entry.value),
                  onTap: () => Navigator.pop(ctx, entry.key),
                ),
            ],
          ),
        ),
  );
  if (mode == null) return;
  try {
    if (mode == 'copy') {
      await Clipboard.setData(ClipboardData(text: point));
      message('Coordinates copied');
      return;
    }
    final url = mode == 'geo' ? geo : directionsUrl(s, mode);
    if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  message('Could not open maps. Try copying coordinates.');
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
        leading: const Icon(Icons.star_outline_rounded),
        title: const Text('Favourites'),
        onTap:
            () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const _Favourites()),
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
          'Directions share the destination with your maps app. Favourites stay on this device.',
        ),
      ),
    ],
  );
}
