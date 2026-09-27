import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

abstract interface class EvidenceImagePicker {
  Future<XFile?> takePhoto();

  Future<XFile?> choosePhoto();
}

class DeviceEvidenceImagePicker implements EvidenceImagePicker {
  DeviceEvidenceImagePicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<XFile?> takePhoto() => _picker.pickImage(
    source: ImageSource.camera,
    imageQuality: 88,
    maxWidth: 2200,
    maxHeight: 2200,
  );

  @override
  Future<XFile?> choosePhoto() => _picker.pickImage(
    source: ImageSource.gallery,
    imageQuality: 88,
    maxWidth: 2200,
    maxHeight: 2200,
  );
}

final evidenceImagePickerProvider = Provider<EvidenceImagePicker>(
  (ref) => DeviceEvidenceImagePicker(),
);
