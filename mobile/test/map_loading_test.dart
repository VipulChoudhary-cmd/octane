import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/core/location/location_service.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/station.dart';
import 'package:octane/features/stations/station_repository.dart';

const station = FuelStation(
  id: 'test',
  name: 'Test',
  brand: 'Test',
  latitude: 19.03,
  longitude: 73.02,
  distanceMeters: 0,
  verificationStatus: 'COMMUNITY_ADDED',
  isVerified: false,
  fuels: [],
);
NearbyStations result(int count) => NearbyStations(
  radiusMeters: 0,
  stations: [station],
  coverageTotal: 4000,
  areaCount: count,
  clusters:
      count > 1
          ? [
            StationCluster(
              id: 'group',
              latitude: 19.04,
              longitude: 73.03,
              count: count - 1,
            ),
          ]
          : [],
);

class Repository extends StationRepository {
  Repository() : super(ApiClient());
  final pending = <Completer<NearbyStations>>[];
  final tokens = <CancelToken>[];
  final evSelections = <bool>[];
  @override
  Future<NearbyStations> mapViewport({
    required double south,
    required double west,
    required double north,
    required double east,
    required double zoom,
    required CancelToken token,
    List<String> fuelIds = const [],
    bool hideUnavailable = false,
    bool evOnly = false,
  }) {
    tokens.add(token);
    evSelections.add(evOnly);
    final next = Completer<NearbyStations>();
    pending.add(next);
    return next.future;
  }
}

void main() {
  test(
    'changing EV filter invalidates the loaded window and cancels late all-station results',
    () async {
      final repo = Repository();
      final controller = MapController(LocationService(), repo)
        ..adoptSelection(station, null);
      final all = controller.viewport(19.03, 73.02, 1000);
      final ev = controller.viewport(19.03, 73.02, 1000, evOnly: true);
      expect(repo.tokens.first.isCancelled, isTrue);
      expect(repo.evSelections, [false, true]);
      repo.pending[1].complete(
        const NearbyStations(
          radiusMeters: 0,
          stations: [],
          coverageTotal: 4000,
          areaCount: 70,
          evOnly: true,
        ),
      );
      await ev;
      repo.pending[0].complete(result(500));
      await all;
      expect(controller.state.requireValue.nearby.evOnly, isTrue);
      expect(controller.state.requireValue.nearby.areaCount, 70);
      expect(controller.state.requireValue.totalMapped, 4000);
      controller.dispose();
    },
  );
  test(
    'area count changes without changing coverage total; requests retain existing pins',
    () async {
      final repo = Repository();
      final c = MapController(LocationService(), repo)
        ..adoptSelection(station, null);
      final first = c.viewport(19.03, 73.02, 1000);
      expect(c.state.requireValue.updating, true);
      expect(c.state.requireValue.nearby.stations.single.id, 'test');
      repo.pending[0].complete(result(51));
      await first;
      for (final count in [35, 12]) {
        final request = c.viewport(20 + count / 100, 74, 1000);
        expect(c.state.requireValue.totalMapped, 4000);
        expect(c.state.requireValue.updating, true);
        repo.pending.last.complete(result(count));
        await request;
        expect(c.state.requireValue.totalMapped, 4000);
        expect(c.state.requireValue.nearby.areaCount, count);
        expect(c.state.requireValue.updating, false);
      }
      c.dispose();
    },
  );
  test('late cancelled response cannot replace a newer map window', () async {
    final repo = Repository();
    final c = MapController(LocationService(), repo)
      ..adoptSelection(station, null);
    final old = c.viewport(19, 73, 1000);
    final newer = c.viewport(20, 75, 1000);
    expect(repo.tokens.first.isCancelled, true);
    repo.pending[1].complete(result(35));
    await newer;
    repo.pending[0].complete(result(12));
    await old;
    expect(c.state.requireValue.nearby.areaCount, 35);
    expect(c.state.requireValue.totalMapped, 4000);
    c.dispose();
  });
  test(
    'failed window keeps successful data and can retry the same window',
    () async {
      final repo = Repository();
      final c = MapController(LocationService(), repo)
        ..adoptSelection(station, null);
      final first = c.viewport(19, 73, 1000);
      repo.pending.last.complete(result(51));
      await first;
      final failed = c.viewport(20, 75, 1000);
      repo.pending.last.completeError(Exception('offline'));
      await failed;
      expect(c.state.requireValue.nearby.areaCount, 51);
      expect(c.state.requireValue.totalMapped, 4000);
      expect(c.state.requireValue.updateFailed, true);
      final retry = c.viewport(20, 75, 1000);
      expect(repo.pending, hasLength(3));
      repo.pending.last.complete(result(12));
      await retry;
      expect(c.state.requireValue.updateFailed, false);
      c.dispose();
    },
  );
  test('only completed matching zoom and filter windows are reused', () async {
    final repo = Repository();
    final c = MapController(LocationService(), repo)
      ..adoptSelection(station, null);
    final first = c.viewport(19, 73, 1000, zoom: 10);
    repo.pending.last.complete(result(51));
    await first;
    await c.viewport(19, 73, 900, zoom: 10);
    expect(repo.pending, hasLength(1));
    final zoom = c.viewport(19, 73, 900, zoom: 12);
    repo.pending.last.complete(result(35));
    await zoom;
    final filtered = c.viewport(19, 73, 900, zoom: 12, fuelIds: ['cng']);
    expect(repo.pending, hasLength(3));
    repo.pending.last.complete(result(12));
    await filtered;
    c.dispose();
  });
  test('disposed controller ignores a pending map response', () async {
    final repo = Repository();
    final c = MapController(LocationService(), repo)
      ..adoptSelection(station, null);
    final first = c.viewport(19, 73, 1000);
    c.dispose();
    repo.pending.last.complete(result(51));
    await first;
  });
}
