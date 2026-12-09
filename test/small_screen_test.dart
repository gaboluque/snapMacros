import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/screens/home_screen.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

/// Small phones (320 dp) and large text must not overflow.
void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
  });

  void small(WidgetTester tester, double scale) {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  for (final scale in [1.0, 1.5]) {
    testWidgets('Today with a not synced meal, 320 dp, text x$scale', (
      tester,
    ) async {
      small(tester, scale);
      h.repo.meals.add(meal(id: 'a', synced: false));
      await h.pump(tester, const HomeScreen());
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('retry-a')), findsOneWidget);
    });

    testWidgets('Confirm with an open item, 320 dp, text x$scale', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal(confidence: Confidence.low));
      small(tester, scale);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('item-save-0')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
