import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/composer_screen.dart';

import 'support/harness.dart';

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
    h.photos.cameraBytes = Uint8List.fromList([1, 2, 3]);
  });

  Future<void> open(WidgetTester tester, {double insets = 0}) async {
    tester.view.physicalSize = const Size(412, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: insets);
    addTearDown(tester.view.reset);
    await h.pump(tester, const ComposerScreen());
  }

  testWidgets('the input is large: at least 5 lines', (tester) async {
    await open(tester);
    final f = tester.widget<TextField>(find.byKey(const Key('composer-field')));
    expect(f.minLines, greaterThanOrEqualTo(5));
  });

  testWidgets('Camera and Gallery are equal width and 56 tall', (tester) async {
    await open(tester);
    final cam = tester.getRect(find.byKey(const Key('composer-camera')));
    final gal = tester.getRect(find.byKey(const Key('composer-gallery')));
    expect(cam.height, 56);
    expect(gal.height, 56);
    expect(cam.width, closeTo(gal.width, 0.5));
    expect(cam.top, closeTo(gal.top, 0.5));
    expect(cam.width, greaterThan(150));
  });

  testWidgets('Analyze is a full-width bar pinned to the bottom', (
    tester,
  ) async {
    await open(tester);
    final r = tester.getRect(find.byKey(const Key('composer-analyze')));
    expect(r.width, greaterThanOrEqualTo(412 - 2 * 20));
    expect(r.bottom, greaterThan(700));
  });

  testWidgets('Analyze rides above the keyboard', (tester) async {
    await open(tester, insets: 300);
    final r = tester.getRect(find.byKey(const Key('composer-analyze')));
    expect(r.bottom, lessThanOrEqualTo(800 - 300));
    expect(r.bottom, greaterThan(800 - 300 - 40));
  });

  testWidgets('photo preview is 16:9 with the remove button inside', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('composer-camera')));
    await tester.pumpAndSettle();
    final p = tester.getRect(find.byKey(const Key('composer-photo')));
    expect(p.width / p.height, closeTo(16 / 9, 0.05));
    expect(p.width, greaterThanOrEqualTo(412 - 2 * 20 - 1));
    final x = tester.getRect(find.byKey(const Key('composer-photo-remove')));
    expect(p.contains(x.center), isTrue);
    expect(x.center.dx, greaterThan(p.center.dx));
    expect(x.center.dy, lessThan(p.center.dy));
  });
}
