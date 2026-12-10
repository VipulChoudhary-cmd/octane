import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:octane/features/auth/auth_controller.dart';

class PendingEvidenceUpload {
  const PendingEvidenceUpload({
    required this.reportId,
    required this.stationId,
    required this.image,
    required this.userId,
  });

  final String reportId;
  final String stationId;
  final XFile image;
  final String userId;
}

/// Retains a report-first upload retry in memory if the report sheet is dismissed.
final pendingEvidenceUploadProvider = StateProvider<PendingEvidenceUpload?>((
  ref,
) {
  ref.watch(authControllerProvider.select((state) => state.userId));
  return null;
});
