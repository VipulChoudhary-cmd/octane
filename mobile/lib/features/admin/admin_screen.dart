import 'package:octane/features/admin/operations.dart';
import 'package:octane/core/theme/components.dart';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/profile/profile_screen.dart';
import 'package:octane/features/stations/add_station_screen.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/nearby_controller.dart';

final evidenceState = StateProvider.autoDispose<String>((ref) => 'All');
final evidenceOrder = StateProvider.autoDispose<String>((ref) => 'latest');
final storageProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, account) async {
      ref.watch(discoveryRevisionProvider);
      return (await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>('/admin/storage', userId: account)).data!;
    });

typedef AdminQuery =
    ({String kind, String userId, bool unverified, String search});
final adminListProvider = StateNotifierProvider.autoDispose
    .family<HistoryController, HistoryState, AdminQuery>((ref, query) {
      ref.watch(discoveryRevisionProvider);
      final state = query.kind == 'evidence' ? ref.watch(evidenceState) : 'All';
      final sort =
          query.kind == 'evidence' ? ref.watch(evidenceOrder) : 'latest';
      return HistoryController((offset) async {
        try {
          final response = await ref
              .read(apiClientProvider)
              .get<Map<String, dynamic>>(
                '/admin/${query.kind}',
                userId: query.userId,
                queryParameters: {
                  if (query.search.isNotEmpty) 'q': query.search,
                  if (query.kind == 'evidence') 'sort': sort,
                  if (state != 'All') 'state': state,
                  'limit': 20,
                  'offset': offset,
                  if (query.kind == 'stations' && query.unverified)
                    'verified': false,
                },
              );
          return HistoryPage.fromJson(response.data!);
        } on DioException catch (error) {
          if (error.response?.statusCode == 403) {
            ref.invalidate(currentProfileProvider);
          }
          rethrow;
        }
      });
    });

final adminFuelsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, ({String stationId, String userId})>((
      ref,
      query,
    ) async {
      ref.watch(discoveryRevisionProvider);
      final response = await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>(
            '/admin/stations/${query.stationId}/fuels',
            userId: query.userId,
          );
      return (response.data!['items'] as List).cast<Map<String, dynamic>>();
    });

class AdminGate extends ConsumerWidget {
  const AdminGate({required this.builder, super.key});
  final Widget Function(String account) builder;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(authControllerProvider.select((a) => a.userId));
    final profile = ref.watch(currentProfileProvider);
    if (account == null) {
      return const Center(
        child: Text('Log in with an authorized administrator account.'),
      );
    }
    return profile.when(
      skipLoadingOnReload: false,
      skipLoadingOnRefresh: false,
      loading: () => const Center(child: CircularProgressIndicator()),
      error:
          (_, __) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Administrator access could not be checked.'),
                TextButton(
                  onPressed: () => ref.invalidate(currentProfileProvider),
                  child: const Text('Retry access'),
                ),
              ],
            ),
          ),
      data:
          (data) =>
              data?['role'] == 'ADMIN'
                  ? KeyedSubtree(
                    key: ValueKey(account),
                    child: builder(account),
                  )
                  : const Center(child: Text('Administrator access required.')),
    );
  }
}

Future<String?> moderationReason(BuildContext context, String action) =>
    showDialog<String>(
      context: context,
      builder: (_) => _ReasonDialog(action: action),
    );

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.action});
  final String action;
  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final controller = TextEditingController();
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('Confirm ${widget.action}'),
    content: Form(
      key: form,
      child: TextFormField(
        controller: controller,
        maxLength: 1000,
        maxLines: 3,
        decoration: const InputDecoration(labelText: 'Moderation reason'),
        validator:
            (value) =>
                (value?.trim().length ?? 0) < 5
                    ? 'Enter at least 5 characters.'
                    : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, controller.text.trim());
          }
        },
        child: const Text('Confirm'),
      ),
    ],
  );
}

Future<bool> performModeration(
  BuildContext context,
  WidgetRef ref,
  String account,
  String path,
  String action, {
  Map<String, dynamic> data = const {},
  bool patch = false,
}) async {
  final epoch = ref.read(authControllerProvider.notifier).generation;
  final reason = await moderationReason(context, action);
  if (reason == null ||
      !context.mounted ||
      ref.read(authControllerProvider).userId != account ||
      ref.read(authControllerProvider.notifier).generation != epoch) {
    return false;
  }
  try {
    final client = ref.read(apiClientProvider);
    if (patch) {
      await client.patch(
        path,
        userId: account,
        data: {...data, 'reason': reason},
      );
    } else {
      final result = await client.post(
        path,
        userId: account,
        data: {...data, 'reason': reason},
      );
      if (path.endsWith('/delete') && result.data?['state'] != 'DELETED') {
        throw StateError('Pending deletion');
      }
    }
    if (context.mounted &&
        ref.read(authControllerProvider).userId == account &&
        ref.read(authControllerProvider.notifier).generation == epoch) {
      final status = RegExp(
        r'^/admin/stations/([^/]+)/status$',
      ).firstMatch(path);
      if (status != null && data['active'] == false) {
        await ref
            .read(stationRepositoryProvider)
            .forgetStation(status.group(1)!);
        if (!context.mounted) return true;
      }
      ref.read(discoveryRevisionProvider.notifier).state++;
      ref.read(mapControllerProvider.notifier).refreshArea();
      ref.invalidate(currentProfileProvider);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Review saved.')));
    }
    return true;
  } catch (error) {
    if (context.mounted && ref.read(authControllerProvider).userId == account) {
      if (error is DioException && error.response?.statusCode == 403) {
        ref.invalidate(currentProfileProvider);
      }
      final message =
          error is DioException && error.response?.statusCode == 403
              ? 'Administrator privileges are no longer available.'
              : error is DioException && error.response?.statusCode == 409
              ? 'This item changed or was already reviewed. Refresh and inspect it.'
              : 'The action could not be confirmed. Refresh before trying again.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
    return false;
  }
}

class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key, this.section = 'stations'});
  final String section;
  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen> {
  late String kind =
      const [
            'stations',
            'reports',
            'users',
            'audit',
            'fuel-suggestions',
            'evidence',
          ].contains(widget.section)
          ? widget.section
          : 'stations';
  String search = '';
  bool unverified = false, busy = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Manage'),
      actions: [
        if (ref.watch(adminProvider)) ...[
          if (kind == 'stations')
            IconButton(
              tooltip: 'Add station',
              icon: const Icon(Icons.add_location_alt_outlined),
              onPressed: () => editStation(context),
            ),
          if (['stations', 'reports', 'users', 'audit'].contains(kind))
            IconButton(
              tooltip: 'Search records',
              icon: Icon(search.isEmpty ? Icons.search : Icons.close),
              onPressed: () async {
                if (search.isNotEmpty) {
                  setState(() => search = '');
                  return;
                }
                final value = await showDialog<String>(
                  context: context,
                  builder:
                      (ctx) => AlertDialog(
                        title: Text('Search $kind'),
                        content: TextFormField(
                          autofocus: true,
                          textInputAction: TextInputAction.search,
                          decoration: const InputDecoration(
                            hintText: 'Type and press Search',
                          ),
                          onFieldSubmitted: (v) => Navigator.pop(ctx, v.trim()),
                        ),
                      ),
                );
                if (mounted && value != null) setState(() => search = value);
              },
            ),
        ],
      ],
    ),
    body: AdminGate(
      builder:
          (account) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DropdownButton<String>(
                  isExpanded: true,
                  itemHeight: null,
                  value: kind,
                  items: const [
                    DropdownMenuItem(
                      value: 'stations',
                      child: Text('Stations'),
                    ),
                    DropdownMenuItem(
                      value: 'fuel-suggestions',
                      child: Text('Fuel suggestions'),
                    ),
                    DropdownMenuItem(
                      value: 'reports',
                      child: Text('Availability reports'),
                    ),
                    DropdownMenuItem(
                      value: 'evidence',
                      child: Text('Photographic evidence'),
                    ),
                    DropdownMenuItem(
                      value: 'users',
                      child: Text('User access'),
                    ),
                    DropdownMenuItem(
                      value: 'audit',
                      child: Text('Audit history'),
                    ),
                  ],
                  onChanged:
                      busy
                          ? null
                          : (value) => setState(() {
                            kind = value!;
                            search = '';
                          }),
                ),
              ),
              if (kind == 'stations')
                SwitchListTile(
                  title: const Text('Unverified stations only'),
                  value: unverified,
                  onChanged: (v) => setState(() => unverified = v),
                ),
              Expanded(
                child: Consumer(
                  builder: (context, ref, _) {
                    final query = (
                      kind: kind,
                      userId: account,
                      unverified: unverified,
                      search: search,
                    );
                    final state = ref.watch(adminListProvider(query));
                    final controller = ref.read(
                      adminListProvider(query).notifier,
                    );
                    return RefreshIndicator(
                      onRefresh: () async {
                        ref.invalidate(currentProfileProvider);
                        await controller.refresh();
                      },
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (kind == 'evidence') _StoragePanel(account),
                          for (final item in state.items)
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${item['station_name'] ?? item['name'] ?? (item['action'] == null ? kind : _label(item['action']))}',
                                      style:
                                          Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 6),
                                    SelectableText(_description(item)),
                                    if (kind == 'audit')
                                      ExpansionTile(
                                        tilePadding: EdgeInsets.zero,
                                        title: const Text('Change details'),
                                        children: [
                                          for (final entry
                                              in {
                                                'Administrator':
                                                    item['administrator_id'] ??
                                                    item['source'],
                                                'Record': item['target_id'],
                                                'Before':
                                                    item['previous_state'],
                                                'After': item['new_state'],
                                              }.entries)
                                            if (entry.value != null &&
                                                !(entry.value is Map &&
                                                    (entry.value as Map)
                                                        .isEmpty))
                                              ListTile(
                                                contentPadding: EdgeInsets.zero,
                                                title: Text(entry.key),
                                                subtitle: SelectableText(
                                                  _value(entry.value),
                                                ),
                                              ),
                                        ],
                                      ),
                                    if (kind == 'stations' &&
                                        (item['created_by'] != null ||
                                            (item['provenance'] as List?)
                                                    ?.isNotEmpty ==
                                                true))
                                      ExpansionTile(
                                        tilePadding: EdgeInsets.zero,
                                        title: const Text('Source details'),
                                        children: [
                                          if (item['created_by'] != null)
                                            SelectableText(
                                              item['created_by'].toString(),
                                            ),
                                          for (final source
                                              in item['provenance'] as List? ??
                                                  [])
                                            SelectableText(_value(source)),
                                        ],
                                      ),
                                    if (kind == 'users' &&
                                        item['role'] != 'ADMIN')
                                      _action(
                                        account,
                                        '/admin/users/${item['id']}/status',
                                        item['suspended'] == true
                                            ? 'Reactivate account'
                                            : 'Suspend account',
                                        data: {
                                          'active': item['suspended'] == true,
                                        },
                                      ),
                                    if (kind == 'stations') ...[
                                      if (item['active'] != false)
                                        TextButton(
                                          onPressed:
                                              () => context.push(
                                                '/stations/${item['id']}',
                                              ),
                                          child: const Text(
                                            'View station details',
                                          ),
                                        ),
                                      TextButton(
                                        onPressed:
                                            busy
                                                ? null
                                                : () => context.push(
                                                  '/admin/stations/${item['id']}',
                                                ),
                                        child: const Text(
                                          'Manage fuel offerings',
                                        ),
                                      ),
                                      _action(
                                        account,
                                        '/admin/stations/${item['id']}/verification/${item['is_verified'] == true ? 'unverify' : 'verify'}',
                                        item['is_verified'] == true
                                            ? 'Revoke verification'
                                            : 'Verify station',
                                      ),
                                      if (item['latitude'] != null)
                                        Wrap(
                                          children: [
                                            TextButton(
                                              onPressed:
                                                  () => editStation(
                                                    context,
                                                    item,
                                                  ),
                                              child: const Text('Edit station'),
                                            ),
                                            _action(
                                              account,
                                              '/admin/stations/${item['id']}/status',
                                              item['active'] == true
                                                  ? 'Deactivate'
                                                  : 'Reactivate',
                                              data: {
                                                'active':
                                                    item['active'] != true,
                                              },
                                            ),
                                          ],
                                        ),
                                    ],
                                    if (kind == 'fuel-suggestions')
                                      Wrap(
                                        children: [
                                          _action(
                                            account,
                                            '/admin/fuel-suggestions/${item['id']}/approve',
                                            'Approve suggestion',
                                          ),
                                          _action(
                                            account,
                                            '/admin/fuel-suggestions/${item['id']}/reject',
                                            'Reject suggestion',
                                          ),
                                        ],
                                      ),
                                    if (kind == 'reports')
                                      for (final imageId
                                          in item['evidence_ids'] as List? ??
                                              [])
                                        TextButton(
                                          onPressed:
                                              () => Navigator.push(
                                                context,
                                                MaterialPageRoute<void>(
                                                  builder:
                                                      (_) => AdminPhotoScreen(
                                                        id: imageId as String,
                                                        account: account,
                                                      ),
                                                ),
                                              ),
                                          child: const Text(
                                            'Inspect report photograph',
                                          ),
                                        ),
                                    if (kind == 'reports' ||
                                        kind == 'evidence') ...[
                                      if (kind == 'evidence')
                                        TextButton(
                                          onPressed:
                                              busy
                                                  ? null
                                                  : () =>
                                                      _delete(account, item),
                                          child: Text(
                                            item['deletion_pending'] == true
                                                ? 'Deletion pending · Retry deletion'
                                                : 'Permanently delete',
                                          ),
                                        ),
                                      if (kind == 'evidence' &&
                                          item['deletion_pending'] != true)
                                        TextButton(
                                          onPressed:
                                              () => Navigator.push(
                                                context,
                                                MaterialPageRoute<void>(
                                                  builder:
                                                      (_) => AdminPhotoScreen(
                                                        id:
                                                            item['id']
                                                                as String,
                                                        account: account,
                                                      ),
                                                ),
                                              ),
                                          child: const Text(
                                            'Inspect photograph',
                                          ),
                                        ),
                                      if (item['deletion_pending'] != true)
                                        _action(
                                          account,
                                          '/admin/$kind/${item['id']}/${item['moderation_state'] == 'HIDDEN' ? 'restore' : 'hide'}',
                                          item['moderation_state'] == 'HIDDEN'
                                              ? 'Restore'
                                              : 'Hide',
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          if (state.loading)
                            const Center(child: CircularProgressIndicator()),
                          if (!state.loading &&
                              state.items.isEmpty &&
                              state.error == null)
                            const Text('No items awaiting review.'),
                          if (state.error != null) ...[
                            const Text(
                              'Review list could not be loaded. Check your access and connection.',
                            ),
                            TextButton(
                              onPressed: controller.refresh,
                              child: const Text('Retry review'),
                            ),
                          ],
                          if (!state.loading && state.hasMore)
                            TextButton(
                              onPressed: controller.more,
                              child: const Text('Load more'),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
    ),
  );

  Future<void> _delete(String account, Map<String, dynamic> item) async {
    final epoch = ref.read(authControllerProvider.notifier).generation;
    setState(() => busy = true);
    try {
      final confirm = await showDialog<bool>(
        context: context,
        builder:
            (dialog) => AlertDialog(
              scrollable: true,
              title: const Text('Permanently delete photograph?'),
              content: SingleChildScrollView(
                child: Text(
                  '${item['station_name']} · ${item['id']} · ${item['file_size_bytes']} bytes. This removes the photo from active storage. The report remains. Octane cannot restore this photo. Backups and downloaded copies may remain. A reason is required.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Delete permanently'),
                ),
              ],
            ),
      );
      if (!mounted ||
          confirm != true ||
          ref.read(authControllerProvider.notifier).generation != epoch) {
        return;
      }
      await performModeration(
        context,
        ref,
        account,
        '/admin/evidence/${item['id']}/delete',
        'permanent deletion',
        data: {'confirm_id': item['id']},
      );
      if (mounted) ref.read(discoveryRevisionProvider.notifier).state++;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _label(Object? input) {
    final text = (input ?? '').toString().replaceAll('_', ' ').toLowerCase();
    return text.isEmpty ? 'Unknown' : text[0].toUpperCase() + text.substring(1);
  }

  String _value(Object? value) {
    if (value is Map) {
      return value.entries
          .map((e) => '${_label(e.key)} · ${_value(e.value)}')
          .join('\n');
    }
    if (value is List) return value.map(_value).join(', ');
    if (value is bool) return value ? 'Yes' : 'No';
    return value?.toString() ?? 'None';
  }

  String _description(Map<String, dynamic> i) => switch (kind) {
    'users' =>
      '${i['role']} · ${i['suspended'] == true ? 'Suspended' : 'Active'}\n${i['id']}',
    'stations' => [
      if (i['active'] == false) 'Inactive',
      [
        i['brand'],
        i['address'],
      ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' · '),
      [
        i['source'] == 'OSM' ? 'OpenStreetMap' : i['source'],
        i['is_verified'] == true ? 'Verified' : 'Unverified',
      ].join(' · '),
    ].where((s) => s.isNotEmpty).join('\n'),
    'fuel-suggestions' =>
      '${i['fuel_name']} · ${i['state']}\nSubmitted ${historyDate(i['created_at'])}',
    'reports' =>
      '${i['distance_m'] == null ? '' : 'Distance ${i['distance_m']} m · Accuracy ${i['accuracy_m']} m\n'}${reportSummary(i)}\n${historyDate(i['reported_at'])} · ${i['verification_status'] == 'ADMIN' ? 'Origin' : 'Location'}: ${i['verification_status']}\n${[i['moderation_state'], i['moderation_reason']].whereType<String>().where((v) => v.isNotEmpty).join(' · ')}',
    'evidence' =>
      '${i['file_size_bytes']} bytes · Contributor ${i['contributor_id']}\nUploaded ${historyDate(i['uploaded_at'])}\nReport ${i['report_id']} · Parent: ${i['report_moderation_state']}\n${[i['moderation_state'], i['moderation_reason']].whereType<String>().where((v) => v.isNotEmpty).join(' · ')}',
    _ =>
      '${_label(i['target_type'])} · ${_label(i['outcome'])} · ${historyDate(i['created_at'])}\n${i['reason'] ?? ''}',
  };
  Widget _action(
    String account,
    String path,
    String label, {
    Map<String, dynamic> data = const {},
  }) => TextButton(
    onPressed:
        busy
            ? null
            : () async {
              setState(() => busy = true);
              try {
                await performModeration(
                  context,
                  ref,
                  account,
                  path,
                  label,
                  data: data,
                );
              } finally {
                if (mounted) setState(() => busy = false);
              }
            },
    child: Text(label),
  );
}

class _StoragePanel extends ConsumerWidget {
  const _StoragePanel(this.account);
  final String account;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storage = ref.watch(storageProvider(account));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Tracked evidence storage')),
            IconButton(
              tooltip: 'Refresh usage',
              onPressed: () => ref.invalidate(storageProvider(account)),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        storage.when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => const Text('Usage unavailable'),
          data:
              (s) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "${s['bytes']} / ${s['capacity']} bytes (${(s['percent'] as num).toStringAsFixed(1)}%)\n${s['remaining']} remaining · ${s['margin']} reserved\nActive ${s['active']} · Hidden ${s['hidden']} · Pending ${s['pending']}\nAverage ${s['average']} bytes\nDatabase estimate at ${historyDate(s['checked_at'])}. Bucket and project totals may differ.",
                  ),
                  if (s['level'] != 'normal')
                    Text(
                      s['level'] == 'critical'
                          ? 'Critical · Limited space. Review and remove unnecessary photos.'
                          : 'Warning · Review large or outdated photos.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                ],
              ),
        ),
        Wrap(
          spacing: 20,
          children: [
            for (final pair in [
              (evidenceState, ['All', 'ACTIVE', 'HIDDEN', 'PENDING']),
              (evidenceOrder, ['latest', 'oldest', 'largest']),
            ])
              DropdownButton<String>(
                value: ref.watch(pair.$1),
                items: [
                  for (final v in pair.$2)
                    DropdownMenuItem(value: v, child: Text(v)),
                ],
                onChanged: (value) => ref.read(pair.$1.notifier).state = value!,
              ),
          ],
        ),
      ],
    );
  }
}

class AdminStationScreen extends ConsumerStatefulWidget {
  const AdminStationScreen({required this.id, super.key});
  final String id;
  @override
  ConsumerState<AdminStationScreen> createState() => _AdminStationScreenState();
}

class _AdminStationScreenState extends ConsumerState<AdminStationScreen> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Station fuel offerings')),
    body: AdminGate(
      builder: (account) {
        final offerings = ref.watch(
          adminFuelsProvider((stationId: widget.id, userId: account)),
        );
        final catalog = ref.watch(fuelCatalogProvider);
        return offerings.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error:
              (_, __) => Center(
                child: TextButton(
                  onPressed: () {
                    ref.invalidate(adminFuelsProvider);
                    ref.invalidate(currentProfileProvider);
                  },
                  child: const Text('Retry fuel offerings'),
                ),
              ),
          data:
              (items) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Notice(
                    'Established offerings do not establish current fuel availability.',
                  ),
                  for (final item in items)
                    ListTile(
                      title: Text('${item['name']}'),
                      subtitle: Text(
                        item['active'] == true
                            ? 'Active offering'
                            : 'Disabled; history preserved',
                      ),
                      trailing: TextButton(
                        onPressed:
                            busy
                                ? null
                                : () => _change(
                                  account,
                                  '/admin/stations/${widget.id}/fuels/${item['id']}',
                                  item['active'] == true
                                      ? 'Disable fuel'
                                      : 'Reactivate fuel',
                                  {'active': item['active'] != true},
                                  true,
                                ),
                        child: Text(
                          item['active'] == true ? 'Disable' : 'Reactivate',
                        ),
                      ),
                    ),
                  catalog.when(
                    loading: () => const LinearProgressIndicator(),
                    error:
                        (_, __) => TextButton(
                          onPressed: () => ref.invalidate(fuelCatalogProvider),
                          child: const Text('Retry catalog'),
                        ),
                    data:
                        (data) => Column(
                          children: [
                            for (final fuel in data.fuels.where(
                              (f) => !items.any((i) => i['id'] == f.id),
                            ))
                              ListTile(
                                title: Text(fuel.name),
                                trailing: TextButton(
                                  onPressed:
                                      busy
                                          ? null
                                          : () => _change(
                                            account,
                                            '/admin/stations/${widget.id}/fuels',
                                            'Add fuel offering',
                                            {'fuel_type_id': fuel.id},
                                            false,
                                          ),
                                  child: const Text('Add offering'),
                                ),
                              ),
                          ],
                        ),
                  ),
                ],
              ),
        );
      },
    ),
  );
  Future<void> _change(
    String account,
    String path,
    String action,
    Map<String, dynamic> data,
    bool patch,
  ) async {
    setState(() => busy = true);
    try {
      await performModeration(
        context,
        ref,
        account,
        path,
        action,
        data: data,
        patch: patch,
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

final adminPhotoProvider = FutureProvider.autoDispose
    .family<Uint8List, ({String id, String account})>((ref, query) async {
      final response = await ref
          .read(apiClientProvider)
          .get<List<int>>(
            '/admin/evidence/${query.id}/image',
            userId: query.account,
            options: Options(responseType: ResponseType.bytes),
          );
      return Uint8List.fromList(response.data!);
    });

class AdminPhotoScreen extends ConsumerWidget {
  const AdminPhotoScreen({required this.id, required this.account, super.key});
  final String id, account;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Review photograph')),
    body: AdminGate(
      builder:
          (current) =>
              current != account
                  ? const Text('Account changed. Reopen review.')
                  : ref
                      .watch(adminPhotoProvider((id: id, account: account)))
                      .when(
                        loading:
                            () => const Center(
                              child: CircularProgressIndicator(),
                            ),
                        error:
                            (_, __) => Center(
                              child: TextButton(
                                onPressed: () {
                                  ref.invalidate(adminPhotoProvider);
                                  ref.invalidate(currentProfileProvider);
                                },
                                child: const Text('Retry photograph'),
                              ),
                            ),
                        data:
                            (bytes) => Center(
                              child: InteractiveViewer(
                                child: Image.memory(bytes),
                              ),
                            ),
                      ),
    ),
  );
}
