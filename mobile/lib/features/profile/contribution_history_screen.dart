import 'package:octane/core/theme/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/stations/evidence_gallery.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/nearby_controller.dart';

class ContributionHistoryScreen extends ConsumerWidget {
  const ContributionHistoryScreen({required this.kind, super.key});
  final String kind;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(authControllerProvider.select((s) => s.userId));
    final title = switch (kind) {
      'reports' => 'My availability reports',
      'stations' => 'My contributed stations',
      _ => 'My photographic evidence',
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body:
          id == null
              ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Log in to view your contributions.'),
                    TextButton(
                      onPressed: () => context.push('/login'),
                      child: const Text('Log in'),
                    ),
                  ],
                ),
              )
              : HistoryList(
                key: ValueKey((id, kind)),
                query: (
                  path: '/users/me/$kind',
                  userId: id,
                  fuelId: null,
                  limit: 20,
                ),
                evidence: kind == 'evidence',
                stations: kind == 'stations',
              ),
    );
  }
}

class HistoryList extends ConsumerWidget {
  const HistoryList({
    required this.query,
    this.evidence = false,
    this.stations = false,
    super.key,
  });
  final HistoryQuery query;
  final bool evidence, stations;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(historyProvider(query));
    final controller = ref.read(historyProvider(query).notifier);
    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: state.items.length + 1,
        itemBuilder: (context, index) {
          if (index == state.items.length) {
            return HistoryFooter(
              state: state,
              onRetry:
                  state.items.isEmpty ? controller.refresh : controller.more,
              onMore: controller.more,
              empty:
                  evidence
                      ? 'No photographic evidence yet.'
                      : 'No contributions yet.',
            );
          }
          final item = state.items[index];
          if (evidence) {
            return EvidenceTile(evidence: item, ownerId: query.userId);
          }
          return Card(
            child: ListTile(
              onTap:
                  () => context.push(
                    '/stations/${stations ? item['id'] : item['station_id']}',
                  ),
              title: Text(
                (stations ? item['name'] : item['station_name']) as String,
              ),
              subtitle: Text(
                stations
                    ? '${item['brand']} · ${item['address']}\nContributed ${historyDate(item['created_at'])}\n${FuelStation.fromJson(item).verificationLabel}'
                    : '${reportSummary(item)}\n${historyDate(item['reported_at'])} · Report location: ${item['verification_status']}\n${item['evidence_count']} photographs'
                        '${item['publicly_visible'] == false ? '\nNot publicly visible · ${item['moderation_state']}' : ''}'
                        '${item['moderation_reason'] == null ? '' : '\n${item['moderation_reason']}'}',
              ),
              trailing:
                  stations
                      ? IconButton(
                        tooltip: 'View on map',
                        icon: const Icon(Icons.map_outlined),
                        onPressed: () {
                          ref
                              .read(selectedMapStationProvider.notifier)
                              .state = FuelStation.fromJson(item);
                          context.go('/map');
                        },
                      )
                      : const Icon(Icons.chevron_right),
            ),
          );
        },
      ),
    );
  }
}

class HistoryFooter extends StatelessWidget {
  const HistoryFooter({
    required this.state,
    required this.onRetry,
    required this.onMore,
    required this.empty,
    super.key,
  });
  final HistoryState state;
  final VoidCallback onRetry, onMore;
  final String empty;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      children: [
        if (state.loading)
          const Center(child: CircularProgressIndicator())
        else if (state.error != null) ...[
          const Notice(
            error: true,
            'Could not load history. Check your connection or log in again.',
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry history')),
        ] else if (state.items.isEmpty)
          Notice(empty, icon: Icons.history_rounded),
        if (!state.loading && state.error == null && state.hasMore)
          TextButton(onPressed: onMore, child: const Text('Load more')),
      ],
    ),
  );
}
