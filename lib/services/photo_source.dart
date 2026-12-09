import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

abstract class PhotoSource {
  /// Null when the user cancels.
  Future<Uint8List?> fromCamera();
  Future<Uint8List?> fromGallery();
}

class ImagePickerPhotoSource implements PhotoSource {
  ImagePickerPhotoSource([ImagePicker? picker])
    : _picker = picker ?? ImagePicker();
  final ImagePicker _picker;

  @override
  Future<Uint8List?> fromCamera() => _pick(ImageSource.camera);
  @override
  Future<Uint8List?> fromGallery() => _pick(ImageSource.gallery);

  Future<Uint8List?> _pick(ImageSource source) async =>
      (await _picker.pickImage(source: source))?.readAsBytes();
}
