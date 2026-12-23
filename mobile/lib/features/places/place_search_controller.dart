import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/places/place.dart';

bool needsOnlinePlaces(String query, List<PlaceSuggestion> local) =>
    local.isEmpty ||
    RegExp(
      r'\b(station|railway|road|street|airport|hospital|temple|market|mall|university|sector|plot|address)\b',
    ).hasMatch(placeQuery(query)) ||
    ['स्थानक', 'रेल्वे', 'रस्ता', 'मंदिर'].any(query.contains);

class OnlinePlaces {
  const OnlinePlaces(this.items, this.status, [this.retryAfter = 0]);
  final List<PlaceSuggestion> items;
  final String status;
  final int retryAfter;
}

class PlaceSearchRepository {
  PlaceSearchRepository(this.client);
  final ApiClient client;
  final _cache = <String, ({DateTime time, OnlinePlaces result})>{};
  DateTime _next = DateTime.fromMillisecondsSinceEpoch(0);
  Future<OnlinePlaces> search(String query, CancelToken token) async {
    final key = placeQuery(query), now = DateTime.now();
    final cached = _cache[key];
    if (cached != null &&
        now.difference(cached.time) < const Duration(hours: 1))
      return cached.result;
    if (now.isBefore(_next))
      return OnlinePlaces(
        const [],
        'busy',
        _next.difference(now).inSeconds + 1,
      );
    _next = now.add(const Duration(seconds: 4));
    final response = await client.dio.post<Map<String, dynamic>>(
      'places/search',
      data: {'query': query},
      cancelToken: token,
      options: Options(
        receiveTimeout: const Duration(seconds: 14),
        sendTimeout: const Duration(seconds: 5),
        headers: {'Cache-Control': 'no-store'},
      ),
    );
    final data = response.data;
    if (data == null ||
        data['items'] is! List ||
        (data['items'] as List).length > 8 ||
        data['status'] is! String) {
      throw const FormatException('Invalid search response');
    }
    final retry = data['retry_after_seconds'];
    if (retry != null && (retry is! int || retry < 0 || retry > 3600))
      throw const FormatException('Invalid search retry');
    final result = OnlinePlaces(
      List.unmodifiable(
        (data['items'] as List).map(
          (dynamic v) =>
              PlaceSuggestion.fromJson(Map<String, dynamic>.from(v as Map)),
        ),
      ),
      data['status'] as String,
      (retry as int?) ?? 0,
    );
    if (result.retryAfter > 0)
      _next = now.add(Duration(seconds: result.retryAfter));
    if (result.status == 'ok' || result.status == 'cached') {
      _cache.remove(key);
      _cache[key] = (time: now, result: result);
      while (_cache.length > 32) {
        _cache.remove(_cache.keys.first);
      }
    }
    return result;
  }
}

final placeSearchRepositoryProvider = Provider<PlaceSearchRepository>(
  (ref) => PlaceSearchRepository(ref.watch(apiClientProvider)),
);

class PlaceSearchState {
  const PlaceSearchState({
    this.query = '',
    this.items = const [],
    this.loading = false,
    this.message,
    this.online = false,
  });
  final String query;
  final List<PlaceSuggestion> items;
  final bool loading, online;
  final String? message;
}

final placeSearchProvider =
    StateNotifierProvider.autoDispose<PlaceSearchController, PlaceSearchState>(
      (ref) => PlaceSearchController(
        ref.watch(placeSearchRepositoryProvider),
        ref.watch(offlinePlaceIndexProvider.future),
      ),
    );

class PlaceSearchController extends StateNotifier<PlaceSearchState> {
  PlaceSearchController(
    this.repository,
    this.index, {
    this.delay = const Duration(milliseconds: 900),
  }) : super(const PlaceSearchState());
  final PlaceSearchRepository repository;
  final Future<OfflinePlaceIndex> index;
  final Duration delay;
  Timer? _timer;
  CancelToken? _cancel;
  int _generation = 0;
  void setQuery(String value) {
    _timer?.cancel();
    _cancel?.cancel();
    final generation = ++_generation;
    final q = value.trim();
    state = PlaceSearchState(query: q, loading: q.length >= 2);
    if (q.length >= 2) unawaited(_suggest(generation, q));
  }

  Future<void> _suggest(int generation, String query) async {
    List<PlaceSuggestion> local = const [];
    try {
      local = (await index).search(query);
    } catch (_) {
      /* Online can still be requested. */
    }
    if (!mounted || generation != _generation) return;
    state = PlaceSearchState(query: query, items: local);
    // Common places are answered offline; detailed unmatched text uses Photon.
    if (query.length >= 3 && needsOnlinePlaces(query, local))
      _timer = Timer(delay, () => searchOnline());
  }

  Future<void> searchOnline() async {
    _timer?.cancel();
    if (state.query.length < 3 || state.loading) return;
    final generation = ++_generation,
        query = state.query,
        previous = state.items;
    _cancel?.cancel();
    final token = _cancel = CancelToken();
    state = PlaceSearchState(query: query, items: previous, loading: true);
    try {
      final result = await repository.search(query, token);
      if (!mounted || generation != _generation) return;
      final items = [...result.items];
      for (final p in previous) {
        if (!items.any((v) => v.id == p.id)) items.add(p);
      }
      final limited = [
        'busy',
        'limited',
        'unavailable',
        'local',
      ].contains(result.status);
      state = PlaceSearchState(
        query: query,
        items: List.unmodifiable(items.take(8)),
        online: true,
        message:
            limited
                ? 'Online search is temporarily ${result.status == 'limited' ? 'at its free limit' : 'unavailable'}. Offline places remain available. Try again later.'
                : items.isEmpty
                ? 'No matching places found. Add a city or a more specific landmark.'
                : null,
      );
    } catch (_) {
      if (mounted && generation == _generation && !token.isCancelled)
        state = PlaceSearchState(
          query: query,
          items: previous,
          online: true,
          message:
              'Online search could not connect. Offline places remain available.',
        );
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    _cancel?.cancel();
    super.dispose();
  }
}
