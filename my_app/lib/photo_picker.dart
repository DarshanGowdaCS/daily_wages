import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

enum PhotoSource { camera, gallery }

/// Largest picture the app will upload.
const kMaxPhotoBytes = 2 * 1024 * 1024;

class PickedPhoto {
  const PickedPhoto(this.bytes, this.mimeType);

  final Uint8List bytes;
  final String mimeType;
}

/// The user blocked camera or photo access for the app.
class PhotoPermissionDenied implements Exception {
  const PhotoPermissionDenied(this.source);

  final PhotoSource source;
}

/// The chosen file is not a JPEG/PNG or is too large.
class PhotoInvalid implements Exception {
  const PhotoInvalid();
}

/// Reads the real file type from the first bytes, not the file name.
String? detectImageMime(Uint8List b) {
  if (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (b.length > 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47) {
    return 'image/png';
  }
  return null;
}

/// Wraps the platform picker so tests can replace it.
class PhotoPicker {
  /// Returns null when the user closes the picker without choosing.
  Future<PickedPhoto?> pick(PhotoSource source) async {
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(
        source: source == PhotoSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 80,
        requestFullMetadata: false,
      );
    } on PlatformException catch (e) {
      if (e.code == 'camera_access_denied' || e.code == 'photo_access_denied') {
        throw PhotoPermissionDenied(source);
      }
      rethrow;
    }
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final mime = detectImageMime(bytes);
    if (mime == null || bytes.length > kMaxPhotoBytes) {
      throw const PhotoInvalid();
    }
    return PickedPhoto(bytes, mime);
  }
}

PhotoPicker photoPicker = PhotoPicker();
