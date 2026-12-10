import 'package:octane/core/storage/pending_photo_store.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';

/// Native file/database double for widget tests. Persistence is tested separately
/// with the real Drift database and copied filesystem images.
class MemoryPhotoStore extends PendingPhotoStore {
  final items = <String, PendingEvidenceUpload>{};
  bool fileExists = true;
  @override
  Future<List<PendingEvidenceUpload>> load(String account) async =>
      items.values.where((i) => i.userId == account).toList();
  @override
  Future<PendingEvidenceUpload> enqueue(PendingEvidenceUpload item) async {
    final key = '${item.userId}/${item.reportId}';
    return items.putIfAbsent(
      key,
      () => PendingEvidenceUpload(
        id: key,
        userId: item.userId,
        stationId: item.stationId,
        reportId: item.reportId,
        image: item.image,
        createdAt: DateTime.now().toUtc(),
      ),
    );
  }

  @override
  Future<void> update(PendingEvidenceUpload item) async {
    items[item.id!] = item;
  }

  @override
  Future<void> remove(PendingEvidenceUpload item) async {
    items.remove(item.id);
  }

  @override
  Future<bool> exists(PendingEvidenceUpload item) async => fileExists;
}
