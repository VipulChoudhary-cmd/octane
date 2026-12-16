import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:octane/core/network/submission_intent.dart';
import 'package:octane/features/admin/admin_screen.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/profile/profile_screen.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/station_location_picker.dart';
import 'package:octane/features/stations/discovery_tools.dart';

final adminProvider = Provider((ref) {
  final profile = ref.watch(currentProfileProvider);
  return !profile.isLoading &&
      !profile.hasError &&
      profile.valueOrNull?['role'] == 'ADMIN';
});
final remoteProvider = StateProvider((ref) {
  final id = ref.watch(authControllerProvider.select((a) => a.userId));
  return id != null && readSetting('remote.$id') != 'off';
});
final overrideProvider = Provider(
  (ref) => ref.watch(adminProvider) && ref.watch(remoteProvider),
);

class OverrideControl extends ConsumerWidget {
  const OverrideControl({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(adminProvider)) return const SizedBox.shrink();
    final on = ref.watch(remoteProvider);
    return SwitchListTile(
      secondary: const Icon(Icons.admin_panel_settings_outlined),
      title: const Text('Administrative override'),
      subtitle: Text(
        on
            ? 'Remote updates · reason required'
            : 'Community rules · GPS required',
      ),
      value: on,
      onChanged: (value) {
        final id = ref.read(authControllerProvider).userId;
        ref.read(remoteProvider.notifier).state = value;
        saveSetting('remote.$id', value ? 'on' : 'off');
      },
    );
  }
}

final _summary = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) async {
      ref.watch(discoveryRevisionProvider);
      return (await ref
          .watch(apiClientProvider)
          .get<Map<String, dynamic>>('/admin/overview', userId: id)).data!;
    });

class Dashboard extends ConsumerWidget {
  const Dashboard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: const Text('Administration'),
      actions: [
        IconButton(
          tooltip: 'Refresh access and totals',
          onPressed: () {
            ref.invalidate(currentProfileProvider);
            ref.invalidate(_summary);
          },
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: AdminGate(
      builder: (account) {
        final summary = ref.watch(_summary(account));
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            const Card(child: OverrideControl()),
            summary.when(
              loading: () => const LinearProgressIndicator(),
              error:
                  (_, __) => TextButton(
                    onPressed: () => ref.invalidate(_summary(account)),
                    child: const Text('Cannot reach dashboard · retry'),
                  ),
              data:
                  (data) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Connected · PostGIS ${data['postgis']}',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      LayoutBuilder(
                        builder:
                            (_, size) => Wrap(
                              runSpacing: 8,
                              spacing: 8,
                              children: [
                                for (final e
                                    in const {
                                      'stations': 'Active stations',
                                      'users': 'Registered profiles',
                                      'reports': 'Reports · 7 days',
                                      'actions': 'Admin actions · 7 days',
                                    }.entries)
                                  SizedBox(
                                    width: (size.maxWidth - 8) / 2,
                                    child: Card.filled(
                                      child: Padding(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              data[e.key].toString(),
                                              style:
                                                  Theme.of(
                                                    context,
                                                  ).textTheme.headlineSmall,
                                            ),
                                            Text(e.value),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                      ),
                    ],
                  ),
            ),
            const SizedBox(height: 12),
            for (final e
                in const {
                  'stations': (
                    'Stations & availability',
                    Icons.local_gas_station_outlined,
                  ),
                  'reports': ('Report management', Icons.fact_check_outlined),
                  'evidence': ('Photographs', Icons.photo_library_outlined),
                  'users': ('User access', Icons.manage_accounts_outlined),
                  'fuel-suggestions': (
                    'Fuel suggestions',
                    Icons.lightbulb_outline,
                  ),
                  'audit': ('Activity history', Icons.history_rounded),
                }.entries)
              ListTile(
                leading: Icon(e.value.$2),
                title: Text(e.value.$1),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push('/admin?section=${e.key}'),
              ),
            OutlinedButton.icon(
              onPressed: () => editStation(context),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Add station'),
            ),
          ],
        );
      },
    ),
  );
}

void editStation(BuildContext context, [Map<String, dynamic>? row]) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder:
          (_) => Scaffold(
            appBar: AppBar(
              title: Text(row == null ? 'Add station' : 'Edit station'),
            ),
            body: AdminGate(builder: (id) => _Editor(row, id)),
          ),
    ),
  );
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor(this.row, this.id);
  final Map<String, dynamic>? row;
  final String id;
  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final fields = <String, String>{};
  final fuels = <String>{};
  final intent = SubmissionIntent();
  late LatLng pin = LatLng(
    widget.row?['latitude'] ?? 19.033,
    widget.row?['longitude'] ?? 73.016,
  );
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    for (final e
        in {
          'name': '',
          'brand': '',
          'address': '',
          'city': 'Navi Mumbai',
          'state': 'Maharashtra',
          'country': 'India',
          'postal_code': '',
        }.entries) {
      fields[e.key] = widget.row?[e.key] ?? e.value;
    }
  }

  Future<void> save() async {
    if (busy) return;
    final reason = await moderationReason(context, 'station changes');
    if (!mounted || reason == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final client = ref.read(apiClientProvider);
      final payload = <String, dynamic>{
        ...fields,
        'latitude': pin.latitude,
        'longitude': pin.longitude,
        'reason': reason,
        if (widget.row == null) 'fuel_type_ids': fuels.toList(),
      };
      if (widget.row == null) {
        await client.post(
          '/admin/stations',
          userId: widget.id,
          data: payload,
          options: Options(
            headers: {'Idempotency-Key': intent.keyFor(payload)},
          ),
        );
      } else {
        await client.patch(
          '/admin/stations/${widget.row!['id']}',
          userId: widget.id,
          data: payload,
        );
      }
      if (!mounted) return;
      ref.read(discoveryRevisionProvider.notifier).state++;
      ref.read(mapControllerProvider.notifier).refreshArea();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Station saved')));
      Navigator.pop(context);
    } on DioException catch (e) {
      if (!mounted) return;
      final body = e.response?.data;
      setState(
        () =>
            error =
                body is Map && body['detail'] is String
                    ? body['detail']
                    : 'Check required fields and Navi Mumbai coordinates. Retry unchanged if disconnected.',
      );
    } catch (_) {
      if (mounted) setState(() => error = 'Check access and retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Text('Tap the map to set the station location in Navi Mumbai.'),
      const SizedBox(height: 12),
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: StationLocationPicker(
          selected: pin,
          showLocation: false,
          onSelected: (p) {
            if (!busy) setState(() => pin = p);
          },
        ),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          const Icon(Icons.location_on_outlined, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              [
                pin.latitude,
                pin.longitude,
              ].map((v) => v.toStringAsFixed(6)).join(', '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
      for (final e in fields.entries)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextFormField(
            initialValue: e.value,
            enabled: !busy,
            decoration: InputDecoration(
              labelText:
                  const {
                    'name': 'Station name',
                    'brand': 'Brand or operator',
                    'address': 'Street address',
                    'city': 'City',
                    'state': 'State',
                    'country': 'Country',
                    'postal_code': 'Postal code',
                  }[e.key],
            ),
            onChanged: (v) => fields[e.key] = v,
          ),
        ),
      if (widget.row == null) ...[
        const SizedBox(height: 16),
        Text('Fuel offerings', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        ref
            .watch(discoveryCatalogProvider)
            .when(
              loading: () => const LinearProgressIndicator(),
              error:
                  (_, __) => TextButton(
                    onPressed: () => ref.invalidate(discoveryCatalogProvider),
                    child: const Text('Retry fuel catalog'),
                  ),
              data:
                  (c) => Wrap(
                    spacing: 8,
                    children: [
                      for (final f in c.fuels)
                        FilterChip(
                          label: Text(f.name),
                          selected: fuels.contains(f.id),
                          onSelected:
                              (on) => setState(() {
                                if (on) {
                                  fuels.add(f.id);
                                } else {
                                  fuels.remove(f.id);
                                }
                              }),
                        ),
                    ],
                  ),
            ),
      ],
      const SizedBox(height: 16),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(busy ? 'Saving…' : 'Review and save'),
      ),
    ],
  );
}
