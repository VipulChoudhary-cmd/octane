import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

class PendingEvidenceUpload {
  const PendingEvidenceUpload({
    required this.reportId,
    required this.stationId,
    required this.image,
  });

  final String reportId;
  final String stationId;
  final XFile image;
}

/// Retains a report-first upload retry in memory if the report sheet is dismissed.
final pendingEvidenceUploadProvider = StateProvider<PendingEvidenceUpload?>(
  (ref) => null,
);
