import 'dart:io';
import 'dart:async';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';

/// Explicit SQL through Drift keeps this small schema free of generated code.
class PhotoQueueDatabase extends GeneratedDatabase {
  PhotoQueueDatabase(super.executor);
  @override
  int get schemaVersion => 2;
  Future<void> _cache() => customStatement(
    'CREATE TABLE IF NOT EXISTS public_cache (id TEXT PRIMARY KEY, synced INTEGER NOT NULL, payload TEXT NOT NULL)',
  );
  @override
  Iterable<TableInfo> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (_, from, to) async {
      if (from < 2) await _cache();
    },
    onCreate: (_) async {
      await _cache();
      await customStatement('''CREATE TABLE pending_photos (
      id TEXT PRIMARY KEY, account_id TEXT NOT NULL, report_id TEXT NOT NULL,
      station_id TEXT NOT NULL, image_path TEXT NOT NULL, created_at TEXT NOT NULL,
      last_attempt_at TEXT, attempt_count INTEGER NOT NULL DEFAULT 0,
      state TEXT NOT NULL CHECK(state IN ('PENDING','UPLOADING','RETRYABLE','REJECTED','MISSING')),
      safe_error TEXT, UNIQUE(account_id, report_id))''');
      await customStatement(
        'CREATE INDEX pending_photos_account ON pending_photos(account_id, created_at)',
      );
    },
  );
}

abstract class PendingPhotoStore {
  final active = <String>{};
  final _changes =
      StreamController<
        ({String account, bool refreshContributions})
      >.broadcast();
  Stream<({String account, bool refreshContributions})> get changes =>
      _changes.stream;
  void notify(String account, {bool refreshContributions = false}) {
    if (!_changes.isClosed) {
      _changes.add((
        account: account,
        refreshContributions: refreshContributions,
      ));
    }
  }

  Future<void> close() => _changes.close();
  Future<List<PendingEvidenceUpload>> load(String account);
  Future<PendingEvidenceUpload> enqueue(PendingEvidenceUpload upload);
  Future<void> update(PendingEvidenceUpload upload);
  Future<void> remove(PendingEvidenceUpload upload);
  Future<bool> exists(PendingEvidenceUpload upload);
}

class DriftPendingPhotoStore extends PendingPhotoStore {
  DriftPendingPhotoStore(this.db, this.directory);
  factory DriftPendingPhotoStore.application() => DriftPendingPhotoStore(
    PhotoQueueDatabase(driftDatabase(name: 'octane_local')),
    () async => Directory(
      '${(await getApplicationSupportDirectory()).path}/pending_photos',
    ),
  );
  final PhotoQueueDatabase db;
  final Future<Directory> Function() directory;
  @override
  Future<void> close() async {
    await super.close();
    await db.close();
  }
  // Shared by account-scoped controllers. Prevent duplicate foreground retries.

  @override
  Future<List<PendingEvidenceUpload>> load(String account) async {
    final rows =
        await db
            .customSelect(
              'SELECT * FROM pending_photos WHERE account_id = ? ORDER BY created_at, id',
              variables: [Variable(account)],
            )
            .get();
    return rows
        .map(
          (r) => PendingEvidenceUpload(
            id: r.read<String>('id'),
            userId: r.read<String>('account_id'),
            reportId: r.read<String>('report_id'),
            stationId: r.read<String>('station_id'),
            image: XFile(r.read<String>('image_path')),
            createdAt: DateTime.parse(r.read<String>('created_at')),
            lastAttemptAt: DateTime.tryParse(
              r.readNullable<String>('last_attempt_at') ?? '',
            ),
            attemptCount: r.read<int>('attempt_count'),
            // A previous process may have died mid-upload. Retrying recovers server ID.
            status:
                r.read<String>('state') == 'UPLOADING' &&
                        !active.contains(r.read<String>('id'))
                    ? 'RETRYABLE'
                    : r.read<String>('state'),
            error: r.readNullable<String>('safe_error'),
          ),
        )
        .toList();
  }

  @override
  Future<PendingEvidenceUpload> enqueue(PendingEvidenceUpload upload) async {
    final existing = (await load(
      upload.userId,
    )).where((i) => i.reportId == upload.reportId);
    if (existing.isNotEmpty) return existing.first;
    final folder = await directory();
    await folder.create(recursive: true);
    final id = const Uuid().v4();
    final destination = File('${folder.path}/$id.photo');
    final temporary = File('${destination.path}.tmp');
    try {
      await File(upload.image.path).copy(temporary.path);
      await temporary.rename(destination.path);
      final item = PendingEvidenceUpload(
        id: id,
        userId: upload.userId,
        reportId: upload.reportId,
        stationId: upload.stationId,
        image: XFile(destination.path),
        createdAt: DateTime.now().toUtc(),
      );
      await db.customStatement(
        '''INSERT INTO pending_photos
        (id, account_id, report_id, station_id, image_path, created_at, state) VALUES (?, ?, ?, ?, ?, ?, ?)''',
        [
          id,
          item.userId,
          item.reportId,
          item.stationId,
          destination.path,
          item.createdAt!.toIso8601String(),
          'PENDING',
        ],
      );
      return item;
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      rethrow;
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  @override
  Future<void> update(PendingEvidenceUpload item) => db.customStatement(
    '''UPDATE pending_photos
    SET state=?, last_attempt_at=?, attempt_count=?, safe_error=? WHERE account_id=? AND id=?''',
    [
      item.status,
      item.lastAttemptAt?.toIso8601String(),
      item.attemptCount,
      item.error,
      item.userId,
      item.id,
    ],
  );

  @override
  Future<void> remove(PendingEvidenceUpload item) async {
    // Delete only our generated path; keep the row if file cleanup fails so the
    // user can retry discard. The backend report/evidence are never deleted.
    final folder = await directory();
    final file = File('${folder.path}/${item.id}.photo');
    if (await file.exists()) await file.delete();
    await db.customStatement(
      'DELETE FROM pending_photos WHERE account_id=? AND id=?',
      [item.userId, item.id],
    );
  }

  @override
  Future<bool> exists(PendingEvidenceUpload item) =>
      File(item.image.path).exists();
}
