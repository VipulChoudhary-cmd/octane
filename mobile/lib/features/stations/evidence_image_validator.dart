import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

const int maxEvidenceImageBytes = 8 * 1024 * 1024;

class EvidenceImageValidator {
  Future<String?> validate(XFile image) async {
    final file = File(image.path);
    if (await file.length() > maxEvidenceImageBytes) {
      return 'Choose a photo that is 8 MB or smaller.';
    }
    final header = await file
        .openRead(0, 12)
        .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));
    if (_detectImageMimeType(header) == null) {
      return 'Choose a valid JPEG, PNG, or WebP photo.';
    }
    return null;
  }

  String? _detectImageMimeType(List<int> header) {
    if (header.length >= 3 &&
        header[0] == 0xff &&
        header[1] == 0xd8 &&
        header[2] == 0xff) {
      return 'image/jpeg';
    }
    const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
    if (header.length >= pngSignature.length) {
      var matchesPng = true;
      for (var index = 0; index < pngSignature.length; index++) {
        if (header[index] != pngSignature[index]) matchesPng = false;
      }
      if (matchesPng) return 'image/png';
    }
    if (header.length >= 12 &&
        String.fromCharCodes(header.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(header.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }
}

final evidenceImageValidatorProvider = Provider<EvidenceImageValidator>(
  (ref) => EvidenceImageValidator(),
);
