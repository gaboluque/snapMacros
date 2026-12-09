import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/services/image_prep.dart';

void main() {
  test('a 4000x3000 photo is scaled to a 1568 px long edge', () {
    final min = minEdgeFor(4000, 3000, uploadLongEdge);
    // The plugin divides both edges by min(w / min, h / min).
    final scale = 3000 / min;
    expect(4000 / scale, closeTo(1568, 1));
    expect(3000 / scale, closeTo(1176, 1));
  });

  test('orientation does not change the minimum', () {
    expect(
      minEdgeFor(3000, 4000, uploadLongEdge),
      minEdgeFor(4000, 3000, uploadLongEdge),
    );
  });

  test('a photo already within the long edge is not upscaled', () {
    final min = minEdgeFor(800, 600, uploadLongEdge);
    // Plugin scale is max(1, 600 / min); min must not shrink below the short
    // edge, or the plugin would enlarge nothing but also mis-scale.
    expect(600 / min, lessThanOrEqualTo(1));
  });

  test('thumbnails use a much smaller long edge', () {
    expect(
      minEdgeFor(4000, 3000, thumbnailLongEdge),
      lessThan(minEdgeFor(4000, 3000, uploadLongEdge)),
    );
  });
}
