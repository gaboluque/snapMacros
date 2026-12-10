import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/screens/settings_screen.dart';
import 'package:snap_macros/services/app_config.dart';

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

    testWidgets('Settings goals and Today with goals, 320 dp, text x$scale', (
      tester,
    ) async {
      small(tester, scale);
      await h.config.setMacroGoals(
        const MacroGoals(kcal: 2000, proteinG: 150, carbsG: 250, fatG: 70),
      );
      h.repo.meals.add(meal(id: 'a'));
      await h.pump(tester, const HomeScreen());
      expect(tester.takeException(), isNull);
      await h.pump(tester, const SettingsScreen());
      await tester.ensureVisible(find.byKey(const Key('goal-fat-field')));
      expect(tester.takeException(), isNull);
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

    testWidgets(
      'Confirm open item in grams with a long name, 320 dp, x$scale',
      (tester) async {
        final long = MealItem(
          food: 'Whole grain rice cake with almond butter and sliced banana',
          quantity: 1,
          unitLabel: 'portion',
          grams: 150,
          kcal: 200,
          proteinG: 4,
          carbsG: 44,
          fatG: 0.5,
        );
        await h.pumpConfirm(
          tester,
          meal(confidence: Confidence.low, items: [long, chicken()]),
        );
        small(tester, scale);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('unit-grams')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('item-grams-0')), findsOneWidget);
        expect(find.byKey(const Key('item-macro-f-0')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
