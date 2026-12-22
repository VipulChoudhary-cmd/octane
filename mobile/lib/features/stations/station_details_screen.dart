import 'package:octane/features/admin/operations.dart';
import 'package:octane/features/admin/admin_screen.dart';

import 'package:octane/features/map/map_controller.dart';
import 'package:uuid/uuid.dart';
import 'package:octane/features/stations/discovery_tools.dart';
import 'package:octane/features/stations/fuel_status.dart';
import 'package:octane/core/theme/components.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/profile/contribution_history_screen.dart';
import 'package:octane/features/stations/discovery_format.dart';
import 'package:octane/features/stations/evidence_gallery.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/report_availability_sheet.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_verification_label.dart';
import 'package:octane/features/stations/fuel_suggestion.dart';
import 'package:octane/features/stations/station_facilities.dart';
import 'package:octane/features/stations/ev_charging.dart';
import 'package:octane/features/stations/crowd_level.dart';

class StationDetailsScreen extends ConsumerStatefulWidget {
  const StationDetailsScreen({
    required this.stationId,
    this.preview,
    super.key,
  });
  final String stationId;
  final FuelStation? preview;
  @override
  ConsumerState<StationDetailsScreen> createState() =>
      _StationDetailsScreenState();
}

class _StationDetailsScreenState extends ConsumerState<StationDetailsScreen> {
  String? _fuelId;
  @override
  void didUpdateWidget(covariant StationDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stationId != widget.stationId) _fuelId = null;
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(stationDetailsProvider(widget.stationId));
    final reportQuery = (
      path: '/stations/${widget.stationId}/reports',
      userId: null,
      fuelId: _fuelId,
      limit: 5,
    );
    final evidenceQuery = (
      path: '/stations/${widget.stationId}/evidence',
      userId: null,
      fuelId: null,
      limit: 3,
    );
    final reports = ref.watch(historyProvider(reportQuery));
    final evidence = ref.watch(historyProvider(evidenceQuery));
    final history = ref.read(historyProvider(reportQuery).notifier);
    final gallery = ref.read(historyProvider(evidenceQuery).notifier);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Station details'),
        actions: [
          IconButton(
            tooltip: 'Refresh station',
            icon: const Icon(Icons.refresh),
            onPressed:
                () => ref.read(discoveryRevisionProvider.notifier).state++,
          ),
        ],
      ),
      body: detail.when(
        skipLoadingOnRefresh: false,
        loading:
            () => Semantics(
              label: 'Loading station',
              child: ExcludeSemantics(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    const LinearProgressIndicator(),
                    const SizedBox(height: 16),
                    for (final height in [132.0, 72.0, 72.0, 72.0])
                      Card.filled(child: SizedBox(height: height)),
                  ],
                ),
              ),
            ),
        error:
            (error, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error is DioException && error.response?.statusCode == 404
                        ? 'Station not found.'
                        : 'Station could not be loaded. Check your connection.',
                  ),
                  TextButton(
                    onPressed:
                        () => ref.invalidate(
                          stationDetailsProvider(widget.stationId),
                        ),
                    child: const Text('Retry station'),
                  ),
                ],
              ),
            ),
        data: (data) {
          final station = data.station;
          final distance = widget.preview;
          return RefreshIndicator(
            onRefresh: () async {
              ref.read(discoveryRevisionProvider.notifier).state++;
              try {
                await ref.read(stationDetailsProvider(widget.stationId).future);
              } catch (_) {
                // The provider renders the station error and retry action.
              }
            },
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          station.name,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        if (station.brand.isNotEmpty) Text(station.brand),
                        if (station.address.isNotEmpty ||
                            station.locality.isNotEmpty)
                          Text(
                            [
                              station.address,
                              station.locality,
                            ].where((v) => v.isNotEmpty).join('\n'),
                          ),
                        StationVerificationLabel(station: station),
                        if (station.cachedAt != null)
                          CacheMessage(
                            station.cacheNotice,
                            () => ref.invalidate(
                              stationDetailsProvider(station.id),
                            ),
                          ),

                        Text('Source: ${station.sourceLabel}'),
                        if (distance?.id == station.id && distance!.hasDistance)
                          Text(
                            '${formatDistance(distance.distanceMeters)} away · straight-line distance',
                          ),
                        TextButton.icon(
                          icon: const Icon(Icons.map_outlined),
                          label: const Text('View on map'),
                          onPressed: () {
                            ref
                                .read(selectedMapStationProvider.notifier)
                                .state = station;
                            context.go('/map');
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                EvChargingDetails(station: station),
                CrowdLevelPanel(station: station),
                StationFacilities(facilities: data.facilities),
                const SizedBox(height: 16),
                Text(
                  'Fuel availability',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Notice(
                  'Last reported state; availability may have changed.',
                ),
                if (station.fuels.isEmpty)
                  const Text(
                    'Fuel offerings have not yet been established. Availability reporting requires a known supported fuel.',
                  ),
                ...station.fuels.map(
                  (fuel) =>
                      FuelStatus(fuel, policy: data.policy, detailed: true),
                ),
                if (station.cachedAt == null &&
                    ref.watch(authControllerProvider).userId != null)
                  _Confirmations(station),
                StationActions(station),
                if (ref.watch(adminProvider)) ...[
                  const OverrideControl(),
                  Wrap(
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.tune_rounded),
                        label: const Text('Manage fuels'),
                        onPressed:
                            () => context.push('/admin/stations/${station.id}'),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.dashboard_outlined),
                        label: const Text('Dashboard'),
                        onPressed: () => context.push('/dashboard'),
                      ),
                    ],
                  ),
                ],
                FilledButton.icon(
                  key: const Key('report-availability'),
                  icon: const Icon(Icons.edit_location_alt),
                  label: Text(
                    station.cachedAt != null
                        ? 'Offline · refresh to report'
                        : ref.watch(overrideProvider)
                        ? 'Administrative update'
                        : ref.watch(authControllerProvider).userId != null &&
                            station.fuels.any((f) => f.reportedAt != null)
                        ? 'Report change'
                        : 'Report availability',
                  ),
                  onPressed:
                      station.cachedAt != null || station.fuels.isEmpty
                          ? null
                          : () async {
                            if (ref.read(authControllerProvider).userId ==
                                null) {
                              final login = await context.push<bool>('/login');
                              if (login != true ||
                                  !context.mounted ||
                                  ref.read(authControllerProvider).userId ==
                                      null) {
                                return;
                              }
                            }
                            await showModalBottomSheet<FuelStation>(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder:
                                  (_) =>
                                      ReportAvailabilitySheet(station: station),
                            );
                          },
                ),
                FuelSuggestionPanel(station: station),
                const SizedBox(height: 24),
                Text(
                  station.cachedAt != null
                      ? 'History requires a connection'
                      : 'Historical reports (${data.reportCount})',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Text(
                  'Report verification describes geographic proximity, separate from station verification.',
                ),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  isDense: false,
                  itemHeight: null,
                  initialValue: _fuelId,
                  decoration: const InputDecoration(labelText: 'History fuel'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All fuels'),
                    ),
                    ...station.fuels.map(
                      (f) => DropdownMenuItem(value: f.id, child: Text(f.name)),
                    ),
                  ],
                  onChanged: (value) => setState(() => _fuelId = value),
                ),
                ...reports.items.map(
                  (r) => Card(
                    child: ListTile(
                      title: Text(reportSummary(r)),
                      subtitle: Text(
                        '${historyDate(r['reported_at'])} · Verification: ${r['verification_status']}\n${r['evidence_count']} photographs',
                      ),
                      onTap:
                          (r['evidence_count'] as int) > 0
                              ? () => context.push(
                                '/stations/${station.id}/gallery',
                              )
                              : null,
                    ),
                  ),
                ),
                HistoryFooter(
                  state: reports,
                  onRetry:
                      reports.items.isEmpty ? history.refresh : history.more,
                  onMore: history.more,
                  empty: 'No public availability reports for this fuel.',
                ),
                Text(
                  station.cachedAt != null
                      ? 'Photographs require a connection'
                      : 'Photographic evidence (${data.evidenceCount})',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                ...evidence.items.map((item) => EvidenceTile(evidence: item)),
                HistoryFooter(
                  state: HistoryState(
                    items: evidence.items,
                    loading: evidence.loading,
                    error: evidence.error,
                  ),
                  onRetry: gallery.refresh,
                  onMore: () {},
                  empty:
                      'No photographic evidence yet. Photos can accompany an accurate report.',
                ),
                TextButton(
                  onPressed:
                      () => context.push('/stations/${station.id}/gallery'),
                  child: const Text('Open complete gallery'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class StationGalleryScreen extends StatelessWidget {
  const StationGalleryScreen({required this.stationId, super.key});
  final String stationId;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Station photographs')),
    body: HistoryList(
      query: (
        path: '/stations/$stationId/evidence',
        userId: null,
        fuelId: null,
        limit: 20,
      ),
      evidence: true,
    ),
  );
}

final _eligibility = FutureProvider.autoDispose.family<List<dynamic>, String>((
  ref,
  id,
) async {
  ref.watch(discoveryRevisionProvider);
  final user = ref.watch(authControllerProvider).userId;
  if (user == null) return [];
  return ref.watch(stationRepositoryProvider).confirmations(id, user);
});

class _Confirmations extends ConsumerStatefulWidget {
  const _Confirmations(this.station);
  final FuelStation station;
  @override
  ConsumerState<_Confirmations> createState() => _ConfirmationsState();
}

class _ConfirmationsState extends ConsumerState<_Confirmations> {
  bool busy = false;
  Future<void> confirm(dynamic item) async {
    if (busy) return;
    final owner = ref.read(authControllerProvider).userId;
    if (owner == null) return;
    setState(() => busy = true);
    String message = 'Unable to confirm. Check location and connection.';
    try {
      if (ref.read(overrideProvider)) {
        final reason = await moderationReason(
          context,
          'availability without GPS',
        );
        if (!mounted || reason == null) {
          message = 'Confirmation cancelled';
          return;
        }
        if (ref.read(authControllerProvider).userId != owner ||
            !ref.read(overrideProvider)) {
          return;
        }
        await ref
            .read(apiClientProvider)
            .post(
              '/admin/confirmations',
              userId: owner,
              options: Options(headers: {'Idempotency-Key': const Uuid().v4()}),
              data: {
                'station_id': widget.station.id,
                'fuel_type_id': item['fuel_type_id'],
                'report_id': item['report_id'],
                'reason': reason,
              },
            );
        message = 'Administrative confirmation recorded separately.';
        return;
      }
      final gps = await ref.read(locationServiceProvider).getCurrentLocation();
      if (!mounted || ref.read(authControllerProvider).userId != owner) return;
      await ref.read(stationRepositoryProvider).visit('confirmations', owner, {
        'station_id': widget.station.id,
        'report_id': item['report_id'],
        'fuel_type_id': item['fuel_type_id'],
        'latitude': gps.latitude,
        'longitude': gps.longitude,
        'gps_accuracy_meters': gps.accuracyMeters,
      }, const Uuid().v4());
      message = 'Community confirmation recorded.';
    } on DioException catch (e) {
      final body = e.response?.data;
      message =
          body is Map && body['detail'] is String
              ? body['detail'] as String
              : 'Check your connection and refresh to verify the outcome.';
    } catch (_) {
      message = 'Check location permissions and retry.';
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (ref.read(authControllerProvider).userId == owner) {
          ref.invalidate(_eligibility(widget.station.id));
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = ref.watch(_eligibility(widget.station.id));
    return rows.when(
      loading: () => const LinearProgressIndicator(),
      error:
          (_, __) => TextButton(
            onPressed: () => ref.invalidate(_eligibility(widget.station.id)),
            child: const Text('Retry community confirmations'),
          ),
      data:
          (items) => Column(
            children: [
              if (busy) const LinearProgressIndicator(),
              for (final f in widget.station.fuels)
                for (final item in items)
                  if (item['fuel_type_id'] == f.id &&
                      item['fuel_status'] ==
                          f.availability.name.toUpperCase() &&
                      DateTime.tryParse(
                            item['reported_at'] as String,
                          )?.isAtSameMomentAs(f.reportedAt ?? DateTime(0)) ==
                          true)
                    Card.filled(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${f.name} · ${availabilityLabel(f.availability)}',
                            ),
                            Text(
                              '${item['total']} community confirmations · no photo',
                            ),
                            if (ref.watch(overrideProvider) &&
                                item['admin_confirmed'] == true)
                              const Text('Confirmed administratively by you')
                            else if (ref.watch(overrideProvider) ||
                                item['eligible'] == true)
                              TextButton(
                                onPressed: busy ? null : () => confirm(item),
                                child: Text(
                                  ref.watch(overrideProvider)
                                      ? 'Admin confirm'
                                      : 'Confirm',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
            ],
          ),
    );
  }
}
