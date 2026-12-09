import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Long edge of the photo sent to Claude.
const uploadLongEdge = 1568;
const uploadQuality = 80;

/// Long edge of the thumbnail kept with each meal.
const thumbnailLongEdge = 256;
const thumbnailQuality = 70;

/// Value for flutter_image_compress `minWidth` and `minHeight` that makes the
/// long edge [longEdge] px (the plugin scales by min(w / minWidth, h /
/// minHeight), so a square minimum of short * longEdge / long does it and
/// stays correct when the plugin swaps width and height for EXIF rotation).
/// Images already within [longEdge] are not upscaled by the plugin.
int minEdgeFor(int width, int height, int longEdge) {
  final long = width > height ? width : height;
  final short = width > height ? height : width;
  final min = (longEdge * short / long).round();
  return min < 1 ? 1 : min;
}

/// Photo preparation, behind an interface so widgets can be tested without
/// the native plugin.
abstract class ImagePrep {
  /// JPEG at about 80% quality with the long edge at 1568 px (the estimator
  /// base64-encodes it); typically well under 500 KB.
  Future<Uint8List> forUpload(Uint8List photo);

  /// Small JPEG kept in history; the full photo is dropped.
  Future<Uint8List> thumbnail(Uint8List photo);
}

class CompressImagePrep implements ImagePrep {
  const CompressImagePrep();

  @override
  Future<Uint8List> forUpload(Uint8List photo) =>
      _resize(photo, uploadLongEdge, uploadQuality);

  @override
  Future<Uint8List> thumbnail(Uint8List photo) =>
      _resize(photo, thumbnailLongEdge, thumbnailQuality);

  Future<Uint8List> _resize(Uint8List photo, int longEdge, int quality) async {
    final codec = await ui.instantiateImageCodec(photo);
    final frame = await codec.getNextFrame();
    final min = minEdgeFor(frame.image.width, frame.image.height, longEdge);
    frame.image.dispose();
    codec.dispose();
    return FlutterImageCompress.compressWithList(
      photo,
      minWidth: min,
      minHeight: min,
      quality: quality,
      format: CompressFormat.jpeg,
    );
  }
}
