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
        loading: () => const Center(child: CircularProgressIndicator()),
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
                Text(
                  station.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (station.brand.isNotEmpty) Text(station.brand),
                if (station.address.isNotEmpty || station.locality.isNotEmpty)
                  Text(
                    [
                      station.address,
                      station.locality,
                    ].where((v) => v.isNotEmpty).join('\n'),
                  ),
                StationVerificationLabel(station: station),
                Text('Source: ${station.sourceLabel}'),
                if (distance?.id == station.id && distance!.hasDistance)
                  Text(
                    '${formatDistance(distance.distanceMeters)} away · straight-line distance',
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('View on map'),
                  onPressed: () {
                    ref.read(selectedMapStationProvider.notifier).state =
                        station;
                    context.go('/map');
                  },
                ),
                const Divider(),
                Text(
                  'Fuel availability',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Text(
                  'Last reported state; availability may have changed.',
                ),
                if (station.fuels.isEmpty)
                  const Text(
                    'Fuel offerings have not yet been established. Availability reporting requires a known supported fuel.',
                  ),
                ...station.fuels.map(
                  (fuel) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(fuel.name),
                    subtitle: Text(
                      '${formatFreshness(fuel, now: data.policy.evaluatedAt, policy: data.policy)}'
                      '${fuel.freshness == null ? '' : '\nFreshness: ${fuel.freshness}'}',
                    ),
                    trailing: Text(availabilityLabel(fuel.availability)),
                  ),
                ),
                FuelSuggestionPanel(station: station),
                FilledButton.icon(
                  key: const Key('report-availability'),
                  icon: const Icon(Icons.edit_location_alt),
                  label: const Text('Report availability'),
                  onPressed:
                      station.fuels.isEmpty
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
                              builder:
                                  (_) =>
                                      ReportAvailabilitySheet(station: station),
                            );
                          },
                ),
                const SizedBox(height: 24),
                Text(
                  'Historical reports (${data.reportCount})',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Text(
                  'Report verification describes geographic proximity, separate from station verification.',
                ),
                DropdownButtonFormField<String>(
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
                        '${historyDate(r['reported_at'])} · Report location: ${r['verification_status']}\n${r['evidence_count']} photographs',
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
                  'Photographic evidence (${data.evidenceCount})',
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
