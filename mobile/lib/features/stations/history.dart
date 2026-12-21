import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_facilities.dart';

class StationDetailsData {
  StationDetailsData.fromJson(Map<String, dynamic> json)
    : station = FuelStation.fromJson(json),
      policy = NearbyStations.fromJson({
        ...json,
        'radius_m': 0,
        'stations': [],
      }),
      reportCount = json['report_count'] as int,
      evidenceCount = json['evidence_count'] as int,
      facilities =
          (json['facilities'] as List? ?? const [])
              .map(
                (item) =>
                    StationFacility.fromJson(item as Map<String, dynamic>),
              )
              .toList();
  final FuelStation station;
  final NearbyStations policy;
  final int reportCount, evidenceCount;
  final List<StationFacility> facilities;
}

final stationDetailsProvider = FutureProvider.autoDispose
    .family<StationDetailsData, String>((ref, id) {
      ref.watch(discoveryRevisionProvider);
      return ref.watch(stationRepositoryProvider).getDetails(id);
    });

class HistoryPage {
  const HistoryPage({required this.items, required this.hasMore});
  final List<Map<String, dynamic>> items;
  final bool hasMore;
  factory HistoryPage.fromJson(Map<String, dynamic> json) => HistoryPage(
    items: (json['items'] as List).cast<Map<String, dynamic>>(),
    hasMore: json['has_more'] as bool,
  );
}

typedef HistoryQuery =
    ({String path, String? userId, String? fuelId, int limit});

class HistoryState {
  const HistoryState({
    this.items = const [],
    this.loading = false,
    this.hasMore = false,
    this.error,
  });
  final List<Map<String, dynamic>> items;
  final bool loading, hasMore;
  final Object? error;
}

final historyProvider = StateNotifierProvider.autoDispose
    .family<HistoryController, HistoryState, HistoryQuery>((ref, query) {
      ref.watch(discoveryRevisionProvider);
      final repository = ref.watch(stationRepositoryProvider);
      return HistoryController(
        (offset) => repository.getHistory(
          query.path,
          userId: query.userId,
          fuelId: query.fuelId,
          limit: query.limit,
          offset: offset,
        ),
      );
    });

class HistoryController extends StateNotifier<HistoryState> {
  HistoryController(this.fetch) : super(const HistoryState()) {
    refresh();
  }
  final Future<HistoryPage> Function(int offset) fetch;
  int _generation = 0;
  int _offset = 0;
  Future<void> refresh() => _load(reset: true);
  Future<void> more() async {
    if (state.loading || !state.hasMore) return;
    await _load(reset: false);
  }

  Future<void> _load({required bool reset}) async {
    final generation = ++_generation;
    final previous = reset ? <Map<String, dynamic>>[] : state.items;
    state = HistoryState(
      items: previous,
      loading: true,
      hasMore: state.hasMore,
    );
    try {
      final offset = reset ? 0 : _offset;
      final page = await fetch(offset);
      if (!mounted || generation != _generation) return;
      _offset = offset + page.items.length;
      final seen = previous.map((i) => i['id']).toSet();
      state = HistoryState(
        items: [...previous, ...page.items.where((i) => seen.add(i['id']))],
        hasMore: page.hasMore,
      );
    } catch (error) {
      if (mounted && generation == _generation) {
        state = HistoryState(
          items: previous,
          hasMore: state.hasMore,
          error: error,
        );
      }
    }
  }
}

String historyDate(Object? date) {
  final parsed = DateTime.tryParse(date?.toString() ?? '');
  return parsed == null
      ? 'Time unavailable'
      : parsed.toLocal().toString().substring(0, 16);
}

String reportSummary(Map<String, dynamic> item) => (item['items'] as List? ??
        [])
    .map(
      (f) =>
          '${f['fuel_name']}: ${f['availability_status']}${f['matches_filter'] == true ? ' (matching fuel)' : ''}',
    )
    .join(' · ');
