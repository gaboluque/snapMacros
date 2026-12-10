import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/analyze_screen.dart';
import 'package:snap_macros/screens/composer_screen.dart';
import 'package:snap_macros/screens/confirm_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/services/food_store.dart';

import 'support/fakes.dart';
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
    await t.ensureVisible(find.byKey(const Key('composer-add-from-foods')));
    await t.tap(find.byKey(const Key('composer-add-from-foods')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('food-pick-oats')));
    await t.pumpAndSettle();
  }

  Future<void> tall(WidgetTester t) async {
    t.view.physicalSize = const Size(412, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> primary(WidgetTester t) async {
    await t.tap(find.byKey(const Key('composer-analyze')));
    await t.pumpAndSettle();
  }

  String label(WidgetTester t) => t
      .widget<Text>(
        find.descendant(
          of: find.byKey(const Key('composer-analyze')),
          matching: find.byType(Text),
        ),
      )
      .data!;

  testWidgets('the button shows and opens the foods sheet', (t) async {
    await toComposer(t);
    expect(find.byKey(const Key('composer-add-from-foods')), findsOneWidget);
    await t.tap(find.byKey(const Key('composer-add-from-foods')));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('picked foods accumulate (duplicates too) and can be removed', (
    t,
  ) async {
    await tall(t);
    await toComposer(t);
    await pickOats(t);
    await pickOats(t);
    expect(find.byType(ConfirmScreen), findsNothing);
    expect(find.byKey(const Key('composer-food-0')), findsOneWidget);
    expect(find.byKey(const Key('composer-food-1')), findsOneWidget);
    expect(find.textContaining('300 kcal'), findsNWidgets(2));
    await t.tap(find.byKey(const Key('composer-food-remove-0')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('composer-food-0')), findsOneWidget);
    expect(find.byKey(const Key('composer-food-1')), findsNothing);
  });

  testWidgets('Analyze plus foods: one Confirm list, summed, one request', (
    t,
  ) async {
    await tall(t);
    h.estimator.result = meal(); // Rice 200 + Chicken 165
    await toComposer(t);
    await pickOats(t);
    await t.enterText(find.byKey(const Key('composer-field')), '2 eggs');
    await t.pump();
    expect(label(t), 'Analyze');
    await primary(t);
    expect(find.byType(ConfirmScreen), findsOneWidget);
    expect(h.estimator.calls, 1);
    expect(h.estimator.lastNote, '2 eggs');
    expect(h.estimator.lastItems, isNull, reason: 'foods are not sent');
    // Picked foods first, then Claude's items.
    expect(find.byKey(const Key('item-0')), findsOneWidget);
    expect(find.byKey(const Key('item-2')), findsOneWidget);
    expect(textOf(t, 'item-kcal-0'), '300 kcal');
    expect(textOf(t, 'item-kcal-1'), '200 kcal');
    expect(textOf(t, 'total-kcal'), contains('665'));
    await t.tap(find.byKey(const Key('save-button')));
    await t.pumpAndSettle();
    final saved = h.repo.added.single;
    expect(saved.items.map((i) => i.food), ['oats', 'Rice', 'Chicken']);
    expect(saved.kcal, 665);
  });

  testWidgets('foods only: Review goes to Confirm with no Claude call', (
    t,
  ) async {
    await tall(t);
    await toComposer(t);
    expect(
      t
          .widget<FilledButton>(find.byKey(const Key('composer-analyze')))
          .onPressed,
      isNull,
    );
    await pickOats(t);
    expect(label(t), 'Review');
    await primary(t);
    expect(find.byType(ConfirmScreen), findsOneWidget);
    expect(find.byType(AnalyzeScreen), findsNothing);
    expect(h.estimator.calls, 0);
    expect(textOf(t, 'total-kcal'), contains('300'));
    await t.tap(find.byKey(const Key('save-button')));
    await t.pumpAndSettle();
    expect(h.repo.added.single.items.single.food, 'oats');
    expect(h.foods.upserted.single, hasLength(1));
  });

  testWidgets('foods only works without an API key', (t) async {
    await tall(t);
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
    await primary(t);
    expect(result!.draft.items.single.food, 'oats');
    expect(h.estimator.calls, 0);
  });

  testWidgets('Re-analyze keeps the foods and replaces only Claude items', (
    t,
  ) async {
    await tall(t);
    h.estimator.result = meal();
    await toComposer(t);
    await pickOats(t);
    await t.enterText(find.byKey(const Key('composer-field')), '2 eggs');
    await t.pump();
    await primary(t);
    h.estimator.result = meal(items: [chicken()]);
    await t.ensureVisible(find.byKey(const Key('reanalyze-button')));
    await t.tap(find.byKey(const Key('reanalyze-button')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('reanalyze-submit')));
    await t.pumpAndSettle();
    expect(h.estimator.lastItems!.map((i) => i.food), ['Rice', 'Chicken']);
    expect(textOf(t, 'item-kcal-0'), '300 kcal');
    expect(textOf(t, 'item-kcal-1'), '165 kcal');
    expect(find.byKey(const Key('item-2')), findsNothing);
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
      h.foods.entries.add(
        FoodEntry(
          name: 'whole grain oats with almond milk and sliced banana',
          unitLabel: 'bowl',
          gramsPerPortion: 80,
          kcal: 1300,
          proteinG: 10,
          carbsG: 50,
          fatG: 6,
          lastUsed: DateTime(2026, 1, 21),
        ),
      );
      await toComposer(t);
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('composer-add-from-foods')), findsOneWidget);
      await t.tap(find.byKey(const Key('composer-add-from-foods')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.byType(ListTile).first);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('composer-food-0')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
