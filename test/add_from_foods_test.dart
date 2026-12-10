import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/services/food_store.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

FoodEntry food(String name, {double kcal = 300, int daysAgo = 0}) => FoodEntry(
  name: name,
  unitLabel: 'bowl',
  gramsPerPortion: 80,
  kcal: kcal,
  proteinG: 10,
  carbsG: 50,
  fatG: 6,
  lastUsed: DateTime(2026, 1, 20).subtract(Duration(days: daysAgo)),
);

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
  });

  Future<void> openSheet(WidgetTester t, {double height = 1100}) async {
    await h.pumpConfirm(t, meal(), height: height);
    await t.ensureVisible(find.byKey(const Key('add-from-foods')));
    await t.tap(find.byKey(const Key('add-from-foods')));
    await t.pumpAndSettle();
  }

  testWidgets('the sheet lists remembered foods, most recent first', (t) async {
    h.foods.entries.addAll([
      food('oats', daysAgo: 5),
      food('yogurt', daysAgo: 0),
      food('banana', daysAgo: 2),
    ]);
    await openSheet(t);
    expect(find.byType(BottomSheet), findsOneWidget);
    final y = t.getTopLeft(find.byKey(const Key('food-pick-yogurt'))).dy;
    final b = t.getTopLeft(find.byKey(const Key('food-pick-banana'))).dy;
    final o = t.getTopLeft(find.byKey(const Key('food-pick-oats'))).dy;
    expect(y, lessThan(b));
    expect(b, lessThan(o));
  });

  testWidgets('search filters by name, ignoring case', (t) async {
    h.foods.entries.addAll([food('Oats'), food('yogurt')]);
    await openSheet(t);
    await t.enterText(find.byKey(const Key('food-picker-search')), 'OAT');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('food-pick-Oats')), findsOneWidget);
    expect(find.byKey(const Key('food-pick-yogurt')), findsNothing);
    await t.enterText(find.byKey(const Key('food-picker-search')), 'zzz');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('food-picker-no-match')), findsOneWidget);
  });

  testWidgets('no saved foods shows an empty state', (t) async {
    await openSheet(t);
    expect(find.byKey(const Key('food-picker-empty')), findsOneWidget);
  });

  testWidgets('tapping a food adds one portion and the totals follow', (
    t,
  ) async {
    h.foods.entries.add(food('oats'));
    await openSheet(t);
    await t.tap(find.byKey(const Key('food-pick-oats')));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(textOf(t, 'item-kcal-2'), '300 kcal');
    expect(textOf(t, 'total-kcal'), contains('665'));
    expect(textOf(t, 'total-protein'), contains('45'));
  });

  testWidgets('the added item opens in the editor and scales', (t) async {
    h.foods.entries.add(food('oats'));
    await openSheet(t);
    await t.tap(find.byKey(const Key('food-pick-oats')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('item-2')));
    await t.pumpAndSettle();
    expect(
      t.widget<TextField>(find.byKey(const Key('item-qty-2'))).controller!.text,
      '1',
    );
    await t.tap(find.byKey(const Key('item-inc-2')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('item-save-2')));
    await t.pumpAndSettle();
    expect(textOf(t, 'item-kcal-2'), '450 kcal');
  });

  testWidgets('adding the same food twice adds a second item', (t) async {
    h.foods.entries.add(food('oats'));
    await openSheet(t);
    await t.tap(find.byKey(const Key('food-pick-oats')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('add-from-foods')));
    await t.tap(find.byKey(const Key('add-from-foods')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('food-pick-oats')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('item-3')), findsOneWidget);
    expect(textOf(t, 'total-kcal'), contains('965'));
  });

  testWidgets('the saved meal contains it and food memory still runs', (
    t,
  ) async {
    h.foods.entries.add(food('oats'));
    await openSheet(t);
    await t.tap(find.byKey(const Key('food-pick-oats')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save-button')));
    await t.pumpAndSettle();
    final saved = h.repo.added.single;
    expect(saved.items, hasLength(3));
    expect(saved.items.last.food, 'oats');
    expect(saved.items.last.grams, 80);
    expect(saved.kcal, 665);
    expect(h.foods.upserted.single, hasLength(3));
    expect(h.estimator.calls, 0);
  });

  testWidgets('sheet works at 320 dp x1.5, above the system nav bar', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    h.foods.entries.addAll([
      for (var i = 0; i < 12; i++) food('food number $i with a long name'),
    ]);
    await h.pumpConfirm(t, meal());
    t.view.physicalSize = const Size(320, 640);
    t.view.padding = const FakeViewPadding(bottom: 48);
    t.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(t.view.resetPadding);
    addTearDown(t.view.resetViewPadding);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.byKey(const Key('add-from-foods')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // Bring it clear of the pinned Save bar before tapping.
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -200));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('add-from-foods')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byType(BottomSheet), findsOneWidget);
    // Scroll the list to its end: the last row clears the nav bar.
    await t.drag(find.byType(ListView).last, const Offset(0, -3000));
    await t.pumpAndSettle();
    expect(
      t
          .getRect(
            find.byKey(const Key('food-pick-food number 11 with a long name')),
          )
          .bottom,
      lessThanOrEqualTo(640 - 48),
    );
  });
}
