import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/analyze_screen.dart';
import 'package:snap_macros/screens/composer_screen.dart';
import 'package:snap_macros/screens/confirm_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/services/food_store.dart';

import 'support/harness.dart';

FoodEntry oats() => FoodEntry(
  name: 'oats',
  unitLabel: 'bowl',
  gramsPerPortion: 80,
  kcal: 300,
  proteinG: 10,
  carbsG: 50,
  fatG: 6,
  lastUsed: DateTime(2026, 1, 20),
);

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
    h.foods.entries.add(oats());
  });

  Future<void> toComposer(WidgetTester t) async {
    await h.pump(t, const HomeScreen());
    await t.tap(find.byKey(const Key('log-meal')));
    await t.pumpAndSettle();
  }

  Future<void> pickOats(WidgetTester t) async {
    await t.tap(find.byKey(const Key('composer-add-from-foods')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('food-pick-oats')));
    await t.pumpAndSettle();
  }

  testWidgets('the button shows and opens the foods sheet', (t) async {
    await toComposer(t);
    expect(find.byKey(const Key('composer-add-from-foods')), findsOneWidget);
    await t.tap(find.byKey(const Key('composer-add-from-foods')));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byKey(const Key('food-pick-oats')), findsOneWidget);
  });

  testWidgets('picking goes straight to Confirm with that one item', (t) async {
    await toComposer(t);
    await pickOats(t);
    expect(find.byType(ConfirmScreen), findsOneWidget);
    expect(find.byType(AnalyzeScreen), findsNothing);
    expect(find.byKey(const Key('item-0')), findsOneWidget);
    expect(find.byKey(const Key('item-1')), findsNothing);
    expect(textOf(t, 'item-kcal-0'), '300 kcal');
    expect(textOf(t, 'total-kcal'), contains('300'));
    expect(textOf(t, 'total-protein'), contains('10'));
    expect(h.estimator.calls, 0);
  });

  testWidgets('a note and photo already in the Composer are ignored', (
    t,
  ) async {
    await toComposer(t);
    await t.enterText(find.byKey(const Key('composer-field')), 'pizza');
    await pickOats(t);
    expect(find.byKey(const Key('item-1')), findsNothing);
    expect(h.estimator.calls, 0);
  });

  testWidgets('the draft can grow and saves through the normal path', (
    t,
  ) async {
    t.view.physicalSize = const Size(412, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await toComposer(t);
    await pickOats(t);
    await t.ensureVisible(find.byKey(const Key('add-from-foods')));
    await t.tap(find.byKey(const Key('add-from-foods')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('food-pick-oats')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save-button')));
    await t.pumpAndSettle();
    final saved = h.repo.added.single;
    expect(saved.items, hasLength(2));
    expect(saved.kcal, 600);
    expect(saved.name, 'oats');
    expect(h.foods.upserted.single, hasLength(2));
    expect(h.estimator.calls, 0);
  });

  testWidgets('works without an API key', (t) async {
    h.secure.values.clear();
    AnalysisResult? result;
    await h.pump(
      t,
      Builder(
        builder: (context) => TextButton(
          key: const Key('host'),
          onPressed: () async =>
              result = await Navigator.of(context).push<AnalysisResult>(
                MaterialPageRoute(builder: (_) => const ComposerScreen()),
              ),
          child: const Text('go'),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('host')));
    await t.pumpAndSettle();
    await pickOats(t);
    expect(result, isNotNull);
    expect(result!.draft.items.single.food, 'oats');
    expect(result!.photo, isNull);
    expect(h.estimator.calls, 0);
  });

  for (final scale in [1.0, 1.5]) {
    testWidgets('Composer with the button, 320 dp x$scale, no overflow', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await toComposer(t);
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('composer-add-from-foods')), findsOneWidget);
      await t.tap(find.byKey(const Key('composer-add-from-foods')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
