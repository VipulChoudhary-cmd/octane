import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/core/storage/pending_photo_store.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';
import 'package:octane/features/stations/station_repository.dart';

final pendingPhotoStoreProvider = Provider<PendingPhotoStore>((ref) {
  final store = DriftPendingPhotoStore.application();
  ref.onDispose(() => unawaited(store.close()));
  return store;
});

final photoQueueProvider = StateNotifierProvider<
  PhotoQueueController,
  AsyncValue<List<PendingEvidenceUpload>>
>((ref) {
  final account = ref.watch(authControllerProvider.select((a) => a.userId));
  return PhotoQueueController(
    account,
    ref.watch(pendingPhotoStoreProvider),
    ref.watch(stationRepositoryProvider),
    () => ref.read(authControllerProvider).userId,
    () {
      ref.read(discoveryRevisionProvider.notifier).state++;
      ref.invalidate(mapControllerProvider);
    },
  );
});

class PhotoQueueController
    extends StateNotifier<AsyncValue<List<PendingEvidenceUpload>>> {
  PhotoQueueController(
    this.account,
    this.store,
    this.repository,
    this.currentAccount,
    this.changed,
  ) : super(const AsyncLoading()) {
    _changes = store.changes.listen((event) {
      if (_active && event.account == account) {
        if (event.refreshContributions) changed();
        unawaited(refresh());
      }
    });
    unawaited(refresh());
  }
  final String? account;
  final PendingPhotoStore store;
  final StationRepository repository;
  final String? Function() currentAccount;
  final void Function() changed;
  late final StreamSubscription<({String account, bool refreshContributions})>
  _changes;
  Set<String> get busy => store.active;
  int _generation = 0;
  bool get _active => mounted && account != null && currentAccount() == account;

  Future<void> refresh() async {
    final generation = ++_generation;
    if (account == null) {
      state = const AsyncData([]);
      return;
    }
    try {
      final items = await store.load(account!);
      if (_active && generation == _generation) state = AsyncData(items);
    } catch (error, stack) {
      if (_active && generation == _generation) {
        state = AsyncError(error, stack);
      }
    }
  }

  Future<PendingEvidenceUpload> enqueue(PendingEvidenceUpload upload) async {
    if (!_active || upload.userId != account) throw const SessionRequired();
    final saved = await store.enqueue(upload);
    store.notify(upload.userId);
    await refresh();
    return saved;
  }

  Future<bool> retry(PendingEvidenceUpload item) async {
    if (!_active ||
        item.userId != account ||
        item.id == null ||
        !item.retryable ||
        busy.contains(item.id)) {
      return false;
    }
    busy.add(item.id!);
    var attempting = item.attempt('UPLOADING', increment: true);
    var uploaded = false;
    if (_active) {
      state = AsyncData([
        for (final pending in state.valueOrNull ?? <PendingEvidenceUpload>[])
          pending.id == item.id ? attempting : pending,
      ]);
    }
    try {
      final current = (await store.load(
        account!,
      )).where((saved) => saved.id == item.id);
      if (current.isEmpty || !current.first.retryable || !_active) return false;
      attempting = current.first.attempt('UPLOADING', increment: true);
      await store.update(attempting);
      if (!_active) return false;
      if (!await store.exists(item)) {
        await store.update(
          attempting.attempt(
            'MISSING',
            message:
                'The saved photo is missing. Discard this upload; your report remains saved.',
          ),
        );
        return false;
      }
      if (!_active) return false;
      await repository.uploadEvidence(
        userId: account!,
        reportId: item.reportId,
        image: item.image,
      );
      // Cleanup belongs to the original account even if it signed out during a
      // successful request. Never expose its result in a different account UI.
      await store.remove(item);
      uploaded = true;
      if (_active) changed();
      return true;
    } catch (error) {
      final code = error is DioException ? error.response?.statusCode : null;
      final permanent = [400, 403, 404, 409, 410, 413, 415, 422].contains(code);
      await store.update(
        attempting.attempt(
          permanent ? 'REJECTED' : 'RETRYABLE',
          message:
              code == 507
                  ? 'Storage is full. Your report is saved. Retry after space is available.'
                  : code == 410
                  ? 'The administrator removed this attachment. Discard this local copy.'
                  : permanent
                  ? 'The server cannot accept this photo (HTTP $code). Discard it; your report is preserved.'
                  : code == 401 || error is SessionRequired
                  ? 'Sign in to the original account and retry.'
                  : 'Upload outcome is uncertain. Retry when connected to recover the existing photo or upload it.',
        ),
      );
      return false;
    } finally {
      busy.remove(item.id);
      store.notify(item.userId, refreshContributions: uploaded && !_active);
      if (_active) await refresh();
    }
  }

  Future<void> discard(PendingEvidenceUpload item) async {
    if (!_active || item.userId != account || busy.contains(item.id)) return;
    await store.remove(item);
    store.notify(item.userId);
    await refresh();
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }
}
