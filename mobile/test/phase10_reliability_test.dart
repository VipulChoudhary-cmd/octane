import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:octane/core/network/api_client.dart';
import 'package:octane/core/network/submission_intent.dart';
import 'package:octane/core/storage/pending_photo_store.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/map/map_controller.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';
import 'package:octane/features/stations/photo_queue_controller.dart';
import 'package:octane/features/stations/report_image.dart';
import 'package:octane/features/stations/station_repository.dart';
import 'helpers/auth_fakes.dart';
import 'helpers/photo_fakes.dart';

PendingEvidenceUpload photo(
  String account,
  String report, {
  String path = 'photo.png',
}) => PendingEvidenceUpload(
  reportId: report,
  stationId: 'station',
  image: XFile(path),
  userId: account,
);

class UploadRepository extends StationRepository {
  UploadRepository() : super(ApiClient());
  int calls = 0;
  Object? error;
  Completer<void>? blocker;
  @override
  Future<ImageUploadReceipt> uploadEvidence({
    required String userId,
    required String reportId,
    required XFile image,
  }) async {
    calls++;
    if (blocker != null) await blocker!.future;
    if (error != null) throw error!;
    return ImageUploadReceipt(
      id: 'image',
      reportId: reportId,
      stationId: 'station',
      mimeType: 'image/png',
      fileSizeBytes: 10,
      uploadedAt: DateTime.now(),
      imageUrl: '/images/image',
    );
  }
}

void main() {
  test(
    'returning to an account during its old upload refreshes the replacement queue on completion',
    () async {
      final store = MemoryPhotoStore();
      final item = await store.enqueue(photo('a', 'r'));
      var account = 'a', revisions = 0;
      final repo = UploadRepository()..blocker = Completer<void>();
      final original = PhotoQueueController(
        'a',
        store,
        repo,
        () => account,
        () => revisions++,
      );
      await original.refresh();
      final sending = original.retry(item);
      await Future<void>.delayed(Duration.zero);
      original.dispose();
      account = 'b';
      final other = PhotoQueueController(
        'b',
        store,
        repo,
        () => account,
        () => revisions++,
      );
      await other.refresh();
      expect(other.state.value, isEmpty);
      other.dispose();
      account = 'a';
      final restored = PhotoQueueController(
        'a',
        store,
        repo,
        () => account,
        () => revisions++,
      );
      await restored.refresh();
      expect(restored.state.value!.single.reportId, 'r');
      expect(restored.busy, contains(item.id));
      repo.blocker!.complete();
      expect(await sending, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(restored.state.value, isEmpty);
      expect(revisions, 1);
      restored.dispose();
      await store.close();
    },
  );

  test(
    'submission intent keeps UUID for equivalent data, rotates for material changes and new intent',
    () {
      final intent = SubmissionIntent();
      final first = intent.keyFor({
        'fuel_type_ids': ['b', 'a'],
        'latitude': 19.0,
      });
      expect(first, matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(
        intent.keyFor({
          'latitude': 19.0,
          'fuel_type_ids': ['a', 'b'],
        }),
        first,
      );
      expect(
        intent.keyFor({
          'latitude': 19.001,
          'fuel_type_ids': ['a', 'b'],
        }),
        isNot(first),
      );
      intent.reset();
      expect(
        intent.keyFor({
          'latitude': 19.0,
          'fuel_type_ids': ['a', 'b'],
        }),
        isNot(first),
      );
    },
  );

  test(
    'Drift queue survives database/store recreation and retains a copied durable image',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'octane-durable-test',
      );
      final source = File('${folder.path}/camera.png');
      final database = File('${folder.path}/queue.sqlite');
      final images = Directory('${folder.path}/images');
      await source.writeAsBytes([137, 80, 78, 71, 1, 2, 3]);
      var db = PhotoQueueDatabase(NativeDatabase(database));
      var store = DriftPendingPhotoStore(db, () async => images);
      try {
        final saved = await store.enqueue(
          photo('account-a', 'report-a', path: source.path),
        );
        expect(saved.image.path, isNot(source.path));
        final duplicate = await store.enqueue(
          photo('account-a', 'report-a', path: source.path),
        );
        expect(duplicate.id, saved.id);
        await store.update(saved.attempt('UPLOADING', increment: true));
        await source.delete();
        await db.close();
        db = PhotoQueueDatabase(NativeDatabase(database));
        store = DriftPendingPhotoStore(db, () async => images);
        final recovered = (await store.load('account-a')).single;
        expect(await recovered.image.readAsBytes(), [137, 80, 78, 71, 1, 2, 3]);
        expect(recovered.status, 'RETRYABLE');
        expect(recovered.attemptCount, 1);
        expect(recovered.lastAttemptAt, isNotNull);
        expect(await store.load('account-b'), isEmpty);
        await store.remove(recovered);
        expect(await store.load('account-a'), isEmpty);
        expect(await File(recovered.image.path).exists(), isFalse);
      } finally {
        await db.close();
        await folder.delete(recursive: true);
      }
    },
  );

  test(
    'copy failure leaves no queue item or incomplete durable file',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'octane-copy-failure',
      );
      final db = PhotoQueueDatabase(NativeDatabase.memory());
      final store = DriftPendingPhotoStore(db, () async => folder);
      try {
        await expectLater(
          store.enqueue(photo('a', 'r', path: '${folder.path}/missing.png')),
          throwsA(isA<FileSystemException>()),
        );
        expect(await store.load('a'), isEmpty);
        expect(await folder.list().toList(), isEmpty);
      } finally {
        await db.close();
        await folder.delete(recursive: true);
      }
    },
  );

  test(
    'successful foreground retry removes queue entry and refreshes contributions',
    () async {
      final store = MemoryPhotoStore();
      final item = await store.enqueue(photo('a', 'r'));
      var revisions = 0;
      final repo = UploadRepository();
      final queue = PhotoQueueController(
        'a',
        store,
        repo,
        () => 'a',
        () => revisions++,
      );
      await queue.refresh();
      expect(await queue.retry(item), isTrue);
      expect(store.items, isEmpty);
      expect(repo.calls, 1);
      expect(revisions, 1);
      queue.dispose();
    },
  );

  for (final code in [null, 401, 403, 404, 409, 410, 413, 415, 422, 503, 507]) {
    test(
      'photo failure HTTP $code preserves safe metadata and retry policy',
      () async {
        final store = MemoryPhotoStore();
        final item = await store.enqueue(photo('a', 'r'));
        final request = RequestOptions(path: '/reports/r/images');
        final repo =
            UploadRepository()
              ..error = DioException(
                requestOptions: request,
                response:
                    code == null
                        ? null
                        : Response(requestOptions: request, statusCode: code),
                type:
                    code == null
                        ? DioExceptionType.connectionError
                        : DioExceptionType.badResponse,
              );
        final queue = PhotoQueueController('a', store, repo, () => 'a', () {});
        await queue.refresh();
        expect(await queue.retry(item), isFalse);
        final failed = (await store.load('a')).single;
        expect(failed.attemptCount, 1);
        expect(failed.error, isNotNull);
        expect(failed.retryable, [null, 401, 503, 507].contains(code));
        if (!failed.retryable) {
          expect(await queue.retry(failed), isFalse);
          expect(await queue.retry(item), isFalse);
          expect(repo.calls, 1);
        }
        queue.dispose();
      },
    );
  }

  test(
    'missing local file is terminal, discard is local and does not upload',
    () async {
      final store = MemoryPhotoStore()..fileExists = false;
      final item = await store.enqueue(photo('a', 'r'));
      final repo = UploadRepository();
      final queue = PhotoQueueController('a', store, repo, () => 'a', () {});
      await queue.refresh();
      expect(await queue.retry(item), isFalse);
      expect((await store.load('a')).single.status, 'MISSING');
      expect(repo.calls, 0);
      await queue.discard(item);
      expect(store.items, isEmpty);
      queue.dispose();
    },
  );

  test(
    'concurrent retry attempts dispatch once and ignore obsolete account responses',
    () async {
      final store = MemoryPhotoStore();
      final item = await store.enqueue(photo('a', 'r'));
      var account = 'a', revisions = 0;
      final repo = UploadRepository()..blocker = Completer<void>();
      final queue = PhotoQueueController(
        'a',
        store,
        repo,
        () => account,
        () => revisions++,
      );
      await queue.refresh();
      final first = queue.retry(item);
      await Future<void>.delayed(Duration.zero);
      expect(await queue.retry(item), isFalse);
      account = 'b';
      repo.blocker!.complete();
      expect(await first, isTrue);
      expect(repo.calls, 1);
      expect(revisions, 0);
      expect(await store.load('a'), isEmpty);
      queue.dispose();
    },
  );

  test(
    'account switching and logout clear visible queue while preserving original account recovery',
    () async {
      final auth = FakeAuthController(session: testSession('a'));
      final store = MemoryPhotoStore();
      await store.enqueue(photo('a', 'ra'));
      await store.enqueue(photo('b', 'rb'));
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((ref) => auth),
          pendingPhotoStoreProvider.overrideWithValue(store),
          stationRepositoryProvider.overrideWithValue(UploadRepository()),
        ],
      );
      final subscription = container.listen(photoQueueProvider, (_, __) {});
      await container.read(photoQueueProvider.notifier).refresh();
      expect(container.read(photoQueueProvider).value!.single.reportId, 'ra');
      auth.setSession(testSession('b'));
      await container.pump();
      await container.read(photoQueueProvider.notifier).refresh();
      expect(container.read(photoQueueProvider).value!.single.reportId, 'rb');
      await auth.logout();
      await container.pump();
      expect(container.read(photoQueueProvider).value, isEmpty);
      auth.setSession(testSession('a'));
      await container.pump();
      await container.read(photoQueueProvider.notifier).refresh();
      expect(container.read(photoQueueProvider).value!.single.reportId, 'ra');
      subscription.close();
      container.dispose();
    },
  );
}
