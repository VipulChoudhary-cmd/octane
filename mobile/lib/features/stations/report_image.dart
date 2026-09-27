class ImageUploadReceipt {
  const ImageUploadReceipt({
    required this.id,
    required this.reportId,
    required this.stationId,
    required this.mimeType,
    required this.fileSizeBytes,
    required this.uploadedAt,
    required this.imageUrl,
  });

  final String id;
  final String reportId;
  final String stationId;
  final String mimeType;
  final int fileSizeBytes;
  final DateTime uploadedAt;
  final String imageUrl;

  factory ImageUploadReceipt.fromJson(Map<String, dynamic> json) =>
      ImageUploadReceipt(
        id: json['id'] as String,
        reportId: json['report_id'] as String,
        stationId: json['station_id'] as String,
        mimeType: json['mime_type'] as String,
        fileSizeBytes: (json['file_size_bytes'] as num).toInt(),
        uploadedAt: DateTime.parse(json['uploaded_at'] as String),
        imageUrl: json['image_url'] as String,
      );
}

class StationImageEvidence extends ImageUploadReceipt {
  const StationImageEvidence({
    required super.id,
    required super.reportId,
    required super.stationId,
    required super.mimeType,
    required super.fileSizeBytes,
    required super.uploadedAt,
    required super.imageUrl,
    required this.reportedAt,
    required this.fuelTypeName,
    required this.availabilityStatus,
    required this.verificationStatus,
    required this.freshness,
  });

  final DateTime reportedAt;
  final String fuelTypeName;
  final String availabilityStatus;
  final String verificationStatus;
  final String freshness;

  factory StationImageEvidence.fromJson(Map<String, dynamic> json) {
    final receipt = ImageUploadReceipt.fromJson(json);
    return StationImageEvidence(
      id: receipt.id,
      reportId: receipt.reportId,
      stationId: receipt.stationId,
      mimeType: receipt.mimeType,
      fileSizeBytes: receipt.fileSizeBytes,
      uploadedAt: receipt.uploadedAt,
      imageUrl: receipt.imageUrl,
      reportedAt: DateTime.parse(json['reported_at'] as String),
      fuelTypeName: json['fuel_type_name'] as String,
      availabilityStatus: json['availability_status'] as String,
      verificationStatus: json['verification_status'] as String,
      freshness: json['freshness'] as String,
    );
  }
}
