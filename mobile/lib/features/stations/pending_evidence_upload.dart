import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:octane/features/auth/auth_controller.dart';

class PendingEvidenceUpload {
  const PendingEvidenceUpload({
    required this.reportId,
    required this.stationId,
    required this.image,
    required this.userId,
    this.id,
    this.createdAt,
    this.lastAttemptAt,
    this.attemptCount = 0,
    this.status = 'PENDING',
    this.error,
  });

  final String reportId;
  final String stationId;
  final XFile image;
  final String userId;
  final String? id;
  final DateTime? createdAt, lastAttemptAt;
  final int attemptCount;
  final String status;
  final String? error;
  bool get retryable => status != 'REJECTED' && status != 'MISSING';

  PendingEvidenceUpload attempt(
    String state, {
    String? message,
    bool increment = false,
  }) => PendingEvidenceUpload(
    id: id,
    reportId: reportId,
    stationId: stationId,
    image: image,
    userId: userId,
    createdAt: createdAt,
    lastAttemptAt: increment ? DateTime.now().toUtc() : lastAttemptAt,
    attemptCount: attemptCount + (increment ? 1 : 0),
    status: state,
    error: message,
  );
}

/// Foreground shortcut for the most recent photo. The complete durable queue is
/// stored in Drift and accessible through Profile, including after restart.
final pendingEvidenceUploadProvider = StateProvider<PendingEvidenceUpload?>((
  ref,
) {
  ref.watch(authControllerProvider.select((state) => state.userId));
  return null;
});
