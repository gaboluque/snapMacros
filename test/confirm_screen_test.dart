import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/screens/confirm_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/services/macro_estimator.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

Slider slider(WidgetTester t) =>
    t.widget<Slider>(find.byKey(const Key('quantity-slider')));

Future<void> expand(WidgetTester t, int i) async {
  await t.tap(find.byKey(Key('item-$i')));
  await t.pumpAndSettle();
}

/// The item editor is a modal bottom sheet: tapping the scrim closes it
/// without saving, like swiping it away.
Future<void> dismissSheet(WidgetTester t) async {
  await t.tapAt(const Offset(10, 10));
  await t.pumpAndSettle();
}

Future<void> saveItem(WidgetTester t, int i) async {
  await t.tap(find.byKey(Key('item-save-$i')));
  await t.pumpAndSettle();
}

/// Delete from the item editor: immediate, with an Undo snackbar.
Future<void> deleteItem(WidgetTester t, int i) async {
  await t.tap(find.byKey(Key('item-delete-$i')));
  await t.pumpAndSettle();
}

/// Discard from the app-bar menu and accept the confirmation.
Future<void> discardViaMenu(WidgetTester t) async {
  await t.tap(find.byKey(const Key('meal-menu')));
  await t.pumpAndSettle();
  await t.tap(find.byKey(const Key('discard-menu-item')));
  await t.pumpAndSettle();
  await t.tap(find.byKey(const Key('delete-confirm')));
  await t.pumpAndSettle();
}

Future<void> unit(WidgetTester t, {required bool grams}) async {
  await t.tap(find.byKey(Key(grams ? 'unit-grams' : 'unit-portions')));
  await t.pumpAndSettle();
}

TextField field(WidgetTester t, String key) =>
    t.widget<TextField>(find.byKey(Key(key)));
double value(WidgetTester t, String key) =>
    double.parse(field(t, key).controller!.text);

const _editorKeys = [
  'item-qty',
  'item-inc',
  'item-dec',
  'item-save',
  'item-delete',
];

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
  });

  testWidgets('shows name, badge, assumptions, items and read-only totals', (
    tester,
  ) async {
    await h.pumpConfirm(tester, meal());

    expect(find.text('Chicken and rice'), findsOneWidget);
    expect(find.byKey(const Key('confidence-badge')), findsOneWidget);
    expect(textOf(tester, 'assumptions'), contains('Assumed 1 tsp oil'));
    expect(find.byKey(const Key('item-0')), findsOneWidget);
    expect(find.byKey(const Key('item-1')), findsOneWidget);
    expect(textOf(tester, 'total-kcal'), contains('365'));
    expect(textOf(tester, 'total-protein'), contains('35'));
    expect(textOf(tester, 'total-carbs'), contains('44'));
    expect(textOf(tester, 'total-fat'), contains('4.1'));
    expect(textOf(tester, 'total-fiber'), contains('1'));
    expect(textOf(tester, 'total-sugar'), contains('0.5'));
    // Totals are not editable.
    expect(
      find.descendant(
        of: find.byKey(const Key('total-kcal')),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );
  });

  testWidgets('nothing is written until Save', (tester) async {
    await h.pumpConfirm(tester, meal());
    expect(h.repo.added, isEmpty);
    expect(h.health.written, isEmpty);
  });

  group('text-only meal (AC1)', () {
    testWidgets('no photo header: plain app bar with the name below', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal(), noPhoto: true);
      expect(find.byType(Image), findsNothing);
      expect(find.text('Confirm meal'), findsOneWidget);
      expect(find.text('Chicken and rice'), findsOneWidget);
      expect(find.byType(FlexibleSpaceBar), findsNothing);
    });

    testWidgets('re-analyze sends no photo, only the note', (tester) async {
      h.estimator.result = meal();
      await h.pumpConfirm(tester, meal(), noPhoto: true);
      await tester.tap(find.byKey(const Key('reanalyze-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('note-field')), 'less oil');
      await tester.tap(find.byKey(const Key('reanalyze-submit')));
      await tester.pumpAndSettle();
      expect(h.estimator.calls, 1);
      expect(h.estimator.lastPhoto, isNull);
      expect(h.estimator.lastNote, 'less oil');
    });

    testWidgets('an empty photo (saved meal without a thumbnail) is no photo', (
      tester,
    ) async {
      h.estimator.result = meal();
      await h.pumpConfirm(tester, meal(), photo: Uint8List(0));
      await tester.tap(find.byKey(const Key('reanalyze-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('note-field')), 'x');
      await tester.tap(find.byKey(const Key('reanalyze-submit')));
      await tester.pumpAndSettle();
      expect(h.estimator.lastPhoto, isNull);
    });
  });

  group('item editing', () {
    testWidgets('slider starts at the estimate with 0.25 steps', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('item-0')));
      await tester.pumpAndSettle();

      final s = slider(tester);
      expect(s.value, 1.0);
      expect((s.max - s.min) / s.divisions!, 0.25);
    });

    testWidgets('slider at 2x doubles that item and the totals follow', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);

      slider(tester).onChanged!(2.0);
      await tester.pumpAndSettle();
      // Still a draft: the header follows it, the totals move only on Save.
      expect(textOf(tester, 'item-kcal-0'), contains('400'));
      expect(textOf(tester, 'total-kcal'), contains('365'));

      await saveItem(tester, 0);
      expect(textOf(tester, 'item-kcal-0'), contains('400'));
      expect(textOf(tester, 'item-kcal-1'), contains('165'));
      expect(textOf(tester, 'total-kcal'), contains('565'));
      expect(textOf(tester, 'total-carbs'), contains('88'));
    });

    testWidgets('unit toggle shows grams using the item grams per portion', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('item-0')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('unit-grams')));
      await tester.pumpAndSettle();
      expect(slider(tester).value, 150);

      slider(tester).onChanged!(300);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('unit-portions')));
      await tester.pumpAndSettle();
      expect(slider(tester).value, 2.0);
      await saveItem(tester, 0);
      expect(textOf(tester, 'item-kcal-0'), contains('400'));
    });

    group('grams slider (AC3)', () {
      Future<void> toGrams(WidgetTester tester, Meal m) async {
        await h.pumpConfirm(tester, m);
        await expand(tester, 0);
        await tester.tap(find.byKey(const Key('unit-grams')));
        await tester.pumpAndSettle();
      }

      testWidgets('ranges 5..500 g in 5 g steps for a small item', (
        tester,
      ) async {
        await toGrams(tester, meal());
        final s = slider(tester);
        expect(s.min, 5);
        expect(s.max, 500);
        expect((s.max - s.min) / s.divisions!, 5);
      });

      testWidgets('max grows to 3x the original grams for a big item', (
        tester,
      ) async {
        await toGrams(tester, meal(items: [rice(quantity: 2.67), chicken()]));
        // 2.67 * 150 = 400.5 g original, so 3x = 1201.5 -> next 5 g step.
        expect(slider(tester).max, 1205);
        expect(slider(tester).min, 5);
      });

      testWidgets('sets grams directly and the quantity field follows', (
        tester,
      ) async {
        await toGrams(tester, meal());
        slider(tester).onChanged!(250);
        await tester.pumpAndSettle();

        expect(value(tester, 'item-grams-0'), 250);
        await unit(tester, grams: false);
        expect(value(tester, 'item-qty-0'), closeTo(1.67, 0.01));
        await unit(tester, grams: true);
        expect(slider(tester).value, 250);
        // Still a draft until the item is saved.
        expect(textOf(tester, 'total-kcal'), contains('365'));
      });

      testWidgets('steppers keep the grams slider in sync', (tester) async {
        await toGrams(tester, meal());
        await tester.tap(find.byKey(const Key('item-inc-0')));
        await tester.pumpAndSettle();
        expect(slider(tester).value, closeTo(155, 0.001));
      });

      testWidgets('portions mode keeps its own range', (tester) async {
        await h.pumpConfirm(tester, meal());
        await expand(tester, 0);
        expect(slider(tester).min, 0.25);
        expect(slider(tester).max, 4);
      });
    });

    testWidgets('deleting an item removes it and updates totals', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 1);
      await deleteItem(tester, 1);

      expect(find.byKey(const Key('item-1')), findsNothing);
      expect(textOf(tester, 'total-kcal'), contains('200'));
    });
  });

  group('confidence', () {
    testWidgets(
      'low confidence highlights the badge and opens the first item',
      (tester) async {
        await h.pumpConfirm(tester, meal(confidence: Confidence.low));
        expect(find.byKey(const Key('confidence-badge-low')), findsOneWidget);
        expect(find.byKey(const Key('quantity-slider')), findsOneWidget);
        expect(find.byKey(const Key('item-save-0')), findsOneWidget);
        expect(find.byKey(const Key('item-save-1')), findsNothing);
      },
    );

    testWidgets('high confidence is not highlighted and nothing is opened', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal(confidence: Confidence.high));
      expect(find.byKey(const Key('confidence-badge-low')), findsNothing);
      expect(find.byKey(const Key('quantity-slider')), findsNothing);
      expect(find.byKey(const Key('item-save-0')), findsNothing);
    });
  });

  group('re-analyze with a note', () {
    testWidgets('sends the edited items and the note and replaces the list', (
      tester,
    ) async {
      h.estimator.result = meal(
        items: [rice().withQuantity(1.5)],
      ).copyWith(name: 'Brown rice bowl');
      await h.pumpConfirm(tester, meal());

      await expand(tester, 1);
      await deleteItem(tester, 1);
      await tester.tap(find.byKey(const Key('reanalyze-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('note-field')), 'brown rice');
      await tester.tap(find.byKey(const Key('reanalyze-submit')));
      await tester.pumpAndSettle();

      expect(h.estimator.lastNote, 'brown rice');
      expect(h.estimator.lastItems!.map((i) => i.food), ['Rice']);
      expect(find.text('Brown rice bowl'), findsOneWidget);
      expect(textOf(tester, 'total-kcal'), contains('300'));
      expect(h.repo.added, isEmpty);
    });

    testWidgets('a failure shows the message and keeps the current items', (
      tester,
    ) async {
      h.estimator.error = const EstimatorException(
        EstimatorError.busy,
        'Busy, try again',
      );
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('reanalyze-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('note-field')), 'x');
      await tester.tap(find.byKey(const Key('reanalyze-submit')));
      await tester.pumpAndSettle();

      expect(find.text('Busy, try again'), findsOneWidget);
      expect(find.byKey(const Key('item-1')), findsOneWidget);
    });
  });

  testWidgets('discard leaves without writing anything', (tester) async {
    await h.pumpConfirm(tester, meal());
    await discardViaMenu(tester);

    expect(find.byType(ConfirmScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(h.repo.added, isEmpty);
    expect(h.health.written, isEmpty);
  });

  group('edit meal polish (AC4)', () {
    Meal bigMeal() => meal(
      items: [
        MealItem(
          food: 'A very long synthetic dish name that needs two whole lines',
          quantity: 1,
          unitLabel: 'bowl',
          grams: 300,
          kcal: 1273.1,
          proteinG: 20,
          carbsG: 30,
          fatG: 10,
        ),
        rice(),
        chicken(),
        rice(),
        chicken(),
      ],
    );

    testWidgets('kcal is a whole number', (tester) async {
      await h.pumpConfirm(tester, bigMeal());
      expect(textOf(tester, 'item-kcal-0'), '1273 kcal');
      expect(textOf(tester, 'total-kcal'), isNot(contains('.')));
    });

    testWidgets('three equal macro tiles and a quiet fiber/sugar line', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      final p = tester.getRect(find.byKey(const Key('macro-tile-protein')));
      final c = tester.getRect(find.byKey(const Key('macro-tile-carbs')));
      final f = tester.getRect(find.byKey(const Key('macro-tile-fat')));
      expect(p.width, closeTo(c.width, 0.5));
      expect(c.width, closeTo(f.width, 0.5));
      expect(p.top, closeTo(f.top, 0.5));
      final fiber = tester.getRect(find.byKey(const Key('total-fiber')));
      final sugar = tester.getRect(find.byKey(const Key('total-sugar')));
      expect(fiber.center.dy, closeTo(sugar.center.dy, 1));
      expect(fiber.top, greaterThanOrEqualTo(p.bottom));
    });

    testWidgets('meal type is one segmented row, time is on its own line', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      expect(find.byType(SegmentedButton<MealType>), findsOneWidget);
      final seg = tester.getRect(find.byType(SegmentedButton<MealType>));
      final tops = [
        for (final t in MealType.values)
          tester.getRect(find.byKey(Key('meal-type-${t.name}'))).top,
      ];
      for (final t in tops) {
        expect(t, closeTo(tops.first, 0.5));
      }
      final time = tester.getRect(find.byKey(const Key('meal-time')));
      expect(time.top, greaterThanOrEqualTo(seg.bottom));

      await tester.tap(find.byKey(const Key('meal-type-dinner')));
      await tester.pumpAndSettle();
      final sb = tester.widget<SegmentedButton<MealType>>(
        find.byType(SegmentedButton<MealType>),
      );
      expect(sb.selected, {MealType.dinner});
    });

    testWidgets('item names wrap to two lines instead of an ellipsis', (
      tester,
    ) async {
      await h.pumpConfirm(tester, bigMeal());
      final t = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('item-0')),
          matching: find.textContaining('A very long synthetic'),
        ),
      );
      expect(t.maxLines, 2);
    });

    testWidgets('header title never overlaps: collapses into the bar', (
      tester,
    ) async {
      await h.pumpConfirm(tester, bigMeal(), height: 600);
      expect(find.text('Edit meal'), findsNothing);
      final before = tester.getRect(find.text('Chicken and rice'));
      expect(before.top, greaterThan(kToolbarHeight));

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await tester.pumpAndSettle();
      final after = tester.getRect(find.text('Chicken and rice'));
      expect(after.bottom, lessThanOrEqualTo(kToolbarHeight));
      // One title only, clear of the back button.
      expect(find.text('Chicken and rice'), findsOneWidget);
      final back = tester.getRect(find.byType(BackButton));
      expect(after.left, greaterThanOrEqualTo(back.right));
    });

    testWidgets('the bottom bar holds Save only; discard is in the menu', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal(), height: 800);
      expect(find.byKey(const Key('discard-button')), findsNothing);
      final save = tester.getRect(find.byKey(const Key('save-button')));
      expect(save.width, greaterThanOrEqualTo(412 - 2 * 16));
    });

    testWidgets('menu discard asks first; Cancel stays, Delete leaves', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('meal-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('discard-menu-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-cancel')));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('meal-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('discard-menu-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-confirm')));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsNothing);
      expect(h.repo.added, isEmpty);
    });
  });

  group('robust save and delete meal', () {
    testWidgets('a food memory failure does not leave Save stuck', (
      tester,
    ) async {
      h.foods.upsertError = const FormatException('corrupt');
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('save-button')));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsNothing);
      expect(h.repo.added, hasLength(1));
    });

    testWidgets('a saved meal has Delete meal in the menu, with confirm', (
      tester,
    ) async {
      h.repo.meals.add(meal());
      await h.pumpConfirm(tester, meal(), editing: true);
      await tester.tap(find.byKey(const Key('meal-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('discard-menu-item')), findsNothing);
      await tester.tap(find.byKey(const Key('delete-meal-menu-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-cancel')));
      await tester.pumpAndSettle();
      expect(h.repo.meals, hasLength(1));

      await tester.tap(find.byKey(const Key('meal-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-meal-menu-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-confirm')));
      await tester.pumpAndSettle();
      expect(h.repo.meals, isEmpty);
      expect(find.byType(ConfirmScreen), findsNothing);
    });

    testWidgets('a failed Health Connect delete keeps the meal and says so', (
      tester,
    ) async {
      h.repo.meals.add(meal());
      h.repo.deleteFails = true;
      await h.pumpConfirm(tester, meal(), editing: true);
      await tester.tap(find.byKey(const Key('meal-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-meal-menu-item')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-confirm')));
      await tester.pumpAndSettle();
      expect(h.repo.meals, hasLength(1));
      expect(find.textContaining('Kept'), findsOneWidget);
      await tester.tap(find.byKey(const Key('remove-local')));
      await tester.pumpAndSettle();
      expect(h.repo.meals, isEmpty);
    });

    testWidgets('a new meal still offers Discard only', (tester) async {
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('meal-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('discard-menu-item')), findsOneWidget);
      expect(find.byKey(const Key('delete-meal-menu-item')), findsNothing);
    });

    testWidgets('header icons sit on a scrim over the photo', (tester) async {
      await h.pumpConfirm(tester, meal());
      expect(find.byKey(const Key('header-icon-scrim')), findsWidgets);
    });
  });

  group('save', () {
    testWidgets('stores the edited meal, snackbars and returns Home', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      slider(tester).onChanged!(2.0);
      await tester.pumpAndSettle();
      await saveItem(tester, 0);

      await tester.tap(find.byKey(const Key('save-button')));
      await tester.pumpAndSettle();

      expect(h.repo.added.single.id, 'meal-1');
      expect(h.repo.added.single.kcal, 565);
      expect(find.text('Logged to Health Connect'), findsOneWidget);
      expect(find.byType(ConfirmScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('a failed Health Connect write does not claim it logged', (
      tester,
    ) async {
      h.repo.nextAddSynced = false;
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('save-button')));
      await tester.pumpAndSettle();

      expect(h.repo.added, hasLength(1));
      expect(find.text('Logged to Health Connect'), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  });
  group('collapsed card (AC1)', () {
    testWidgets('shows only name, grams and kcal', (tester) async {
      await h.pumpConfirm(tester, meal());

      for (final i in [0, 1]) {
        expect(find.byKey(Key('item-$i')), findsOneWidget);
        expect(find.byKey(Key('item-kcal-$i')), findsOneWidget);
        for (final k in _editorKeys) {
          expect(find.byKey(Key('$k-$i')), findsNothing, reason: '$k-$i');
        }
      }
      expect(find.text('Rice'), findsOneWidget);
      expect(find.textContaining('150 g'), findsOneWidget);
      expect(textOf(tester, 'item-kcal-0'), contains('200'));
      expect(find.byKey(const Key('quantity-slider')), findsNothing);
    });

    testWidgets('tapping the card opens the editor in a bottom sheet', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      expect(find.byType(BottomSheet), findsNothing);
      await expand(tester, 0);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byKey(const Key('item-save-0')),
        ),
        findsOneWidget,
      );
      expect(textOf(tester, 'sheet-title-0'), 'Rice');

      for (final k in _editorKeys) {
        expect(find.byKey(Key('$k-0')), findsOneWidget, reason: k);
      }
      expect(find.byKey(const Key('unit-switch')), findsOneWidget);
      for (final k in _editorKeys) {
        expect(find.byKey(Key('$k-1')), findsNothing, reason: '$k-1');
      }
    });
  });

  group('expanded card (AC2)', () {
    testWidgets('shows the grams and quantity of the item', (tester) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      expect(value(tester, 'item-qty-0'), 1);
      await unit(tester, grams: true);
      expect(value(tester, 'item-grams-0'), 150);
    });

    testWidgets('tapping outside the sheet closes it', (tester) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      await dismissSheet(tester);
      expect(find.byKey(const Key('item-save-0')), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('only one editor is open at a time', (tester) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      await dismissSheet(tester);
      await expand(tester, 1);

      expect(find.byKey(const Key('item-save-0')), findsNothing);
      expect(find.byKey(const Key('item-save-1')), findsOneWidget);
    });

    testWidgets('editing grams is a draft until Save', (tester) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      await unit(tester, grams: true);
      await tester.enterText(find.byKey(const Key('item-grams-0')), '300');
      await tester.pumpAndSettle();

      await unit(tester, grams: false);
      expect(value(tester, 'item-qty-0'), 2);
      expect(textOf(tester, 'item-kcal-0'), contains('400'));
      expect(textOf(tester, 'total-kcal'), contains('365'));

      await saveItem(tester, 0);
      expect(find.byKey(const Key('item-save-0')), findsNothing);
      expect(textOf(tester, 'item-kcal-0'), contains('400'));
      expect(textOf(tester, 'item-kcal-1'), contains('165'));
      expect(textOf(tester, 'total-kcal'), contains('565'));
      expect(textOf(tester, 'total-carbs'), contains('88'));
      expect(find.textContaining('300 g'), findsOneWidget);
    });

    testWidgets(
      'editing quantity updates grams in the draft, then Save applies',
      (tester) async {
        await h.pumpConfirm(tester, meal());
        await expand(tester, 0);
        await tester.enterText(find.byKey(const Key('item-qty-0')), '1.5');
        await tester.pumpAndSettle();
        await unit(tester, grams: true);
        expect(value(tester, 'item-grams-0'), 225);
        expect(textOf(tester, 'total-kcal'), contains('365'));

        await saveItem(tester, 0);
        expect(textOf(tester, 'item-kcal-0'), contains('300'));
        expect(textOf(tester, 'total-kcal'), contains('465'));
      },
    );

    testWidgets('the steppers move half a portion in the draft', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      await tester.tap(find.byKey(const Key('item-inc-0')));
      await tester.pumpAndSettle();
      expect(value(tester, 'item-qty-0'), 1.5);
      await unit(tester, grams: true);
      expect(value(tester, 'item-grams-0'), closeTo(225, 1));
      await unit(tester, grams: false);
      expect(textOf(tester, 'item-kcal-0'), contains('300'));

      await tester.tap(find.byKey(const Key('item-dec-0')));
      await tester.tap(find.byKey(const Key('item-dec-0')));
      await tester.pumpAndSettle();
      expect(value(tester, 'item-qty-0'), 0.5);

      await saveItem(tester, 0);
      expect(textOf(tester, 'item-kcal-0'), contains('100'));
      expect(textOf(tester, 'total-kcal'), contains('265'));
    });

    testWidgets('- stops at the minimum step instead of reaching zero', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal(items: [rice(quantity: 0.25)]));
      await expand(tester, 0);
      await tester.tap(find.byKey(const Key('item-dec-0')));
      await tester.pumpAndSettle();
      expect(value(tester, 'item-qty-0'), 0.25);
      await saveItem(tester, 0);
      expect(textOf(tester, 'item-kcal-0'), contains('50'));
    });

    for (final bad in ['0', '', 'abc', '-5']) {
      testWidgets('input "$bad" is ignored and reverts on blur', (
        tester,
      ) async {
        await h.pumpConfirm(tester, meal());
        await expand(tester, 0);
        await unit(tester, grams: true);
        await tester.enterText(find.byKey(const Key('item-grams-0')), bad);
        await tester.pumpAndSettle();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(value(tester, 'item-grams-0'), 150);
        await unit(tester, grams: false);
        expect(value(tester, 'item-qty-0'), 1);

        await saveItem(tester, 0);
        expect(textOf(tester, 'item-kcal-0'), contains('200'));
        expect(textOf(tester, 'total-kcal'), contains('365'));
      });
    }

    testWidgets('closing the sheet for another item discards the draft', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      await tester.tap(find.byKey(const Key('item-inc-0')));
      await tester.pumpAndSettle();
      await dismissSheet(tester);
      await expand(tester, 1);

      expect(textOf(tester, 'item-kcal-0'), contains('200'));
      expect(textOf(tester, 'total-kcal'), contains('365'));
      await dismissSheet(tester);
      await expand(tester, 0);
      expect(value(tester, 'item-qty-0'), 1);
    });

    testWidgets('closing the sheet discards the draft', (tester) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      await tester.tap(find.byKey(const Key('item-inc-0')));
      await tester.pumpAndSettle();
      await dismissSheet(tester);
      await expand(tester, 0);

      expect(value(tester, 'item-qty-0'), 1);
      expect(textOf(tester, 'total-kcal'), contains('365'));
    });

    testWidgets('a draft never reaches the saved meal', (tester) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      await tester.tap(find.byKey(const Key('item-inc-0')));
      await tester.pumpAndSettle();
      await dismissSheet(tester);
      await tester.tap(find.byKey(const Key('save-button')));
      await tester.pumpAndSettle();

      expect(h.repo.added.single.kcal, 365);
    });
  });

  group('item editor layout', () {
    Future<void> open(WidgetTester tester, [Meal? m]) async {
      await h.pumpConfirm(tester, m ?? meal());
      await expand(tester, 0);
    }

    Future<void> toGrams(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('unit-grams')));
      await tester.pumpAndSettle();
    }

    testWidgets('unit switch is one two-segment control', (tester) async {
      await open(tester);
      final sw = tester.widget<SegmentedButton<bool>>(
        find.byKey(const Key('unit-switch')),
      );
      expect(sw.segments.length, 2);
      expect(find.text('Portions'), findsOneWidget);
      expect(find.text('Grams'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('the big number shows one unit at a time with a caption', (
      tester,
    ) async {
      await open(tester);
      expect(find.byKey(const Key('item-qty-0')), findsOneWidget);
      expect(find.byKey(const Key('item-grams-0')), findsNothing);
      expect(textOf(tester, 'item-unit-caption-0'), 'bowl of rice');
      expect(tester.getSize(find.byKey(const Key('item-qty-0'))).width, 120);

      await toGrams(tester);
      expect(find.byKey(const Key('item-qty-0')), findsNothing);
      expect(value(tester, 'item-grams-0'), 150);
      expect(textOf(tester, 'item-unit-caption-0'), 'grams');
    });

    testWidgets('switching units keeps the amount equivalent', (tester) async {
      await open(tester);
      await toGrams(tester);
      await tester.enterText(find.byKey(const Key('item-grams-0')), '300');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('unit-portions')));
      await tester.pumpAndSettle();
      expect(value(tester, 'item-qty-0'), 2);
    });

    testWidgets('round 48 px tonal buttons step 0.5 portion', (tester) async {
      await open(tester);
      expect(
        tester.getSize(find.byKey(const Key('item-inc-0'))),
        const Size(48, 48),
      );
      expect(
        tester.getSize(find.byKey(const Key('item-dec-0'))),
        const Size(48, 48),
      );
      await tester.tap(find.byKey(const Key('item-inc-0')));
      await tester.pumpAndSettle();
      expect(value(tester, 'item-qty-0'), 1.5);
    });

    testWidgets('in grams the buttons step 5 g and stop at 5 g', (
      tester,
    ) async {
      await open(tester);
      await toGrams(tester);
      await tester.tap(find.byKey(const Key('item-inc-0')));
      await tester.pumpAndSettle();
      expect(value(tester, 'item-grams-0'), 155);
      for (var n = 0; n < 40; n++) {
        await tester.tap(find.byKey(const Key('item-dec-0')));
      }
      await tester.pumpAndSettle();
      expect(value(tester, 'item-grams-0'), 5);
    });

    testWidgets('slider is plain, thick, with min and max labels', (
      tester,
    ) async {
      await open(tester);
      final theme = SliderTheme.of(
        tester.element(find.byKey(const Key('quantity-slider'))),
      );
      expect(theme.trackHeight, 6);
      expect(theme.tickMarkShape, SliderTickMarkShape.noTickMark);
      expect(textOf(tester, 'slider-min-0'), '0.25');
      expect(textOf(tester, 'slider-max-0'), '4');
      await toGrams(tester);
      expect(textOf(tester, 'slider-min-0'), '5 g');
      expect(textOf(tester, 'slider-max-0'), '500 g');
    });

    testWidgets('sheet header shows the whole kcal big and follows the draft', (
      tester,
    ) async {
      await open(tester);
      final t = tester.widget<Text>(find.byKey(const Key('sheet-kcal-0')));
      final big = Theme.of(
        tester.element(find.byKey(const Key('sheet-kcal-0'))),
      ).textTheme.titleLarge!.fontSize;
      expect(t.style!.fontSize, big);
      expect(t.data, '200 kcal');
      await tester.tap(find.byKey(const Key('item-inc-0')));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'sheet-kcal-0'), '300 kcal');
    });

    testWidgets('live macro chips follow the draft', (tester) async {
      await open(tester);
      expect(textOf(tester, 'item-macro-p-0'), 'P 4 g');
      expect(textOf(tester, 'item-macro-c-0'), 'C 44 g');
      expect(textOf(tester, 'item-macro-f-0'), 'F 0.5 g');
      await tester.tap(find.byKey(const Key('item-inc-0')));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'item-macro-p-0'), 'P 6 g');
      expect(textOf(tester, 'item-macro-c-0'), 'C 66 g');
      // Header kcal follows the draft; the meal total waits for Save.
      expect(textOf(tester, 'item-kcal-0'), '300 kcal');
      expect(textOf(tester, 'total-kcal'), contains('365'));
    });

    testWidgets('footer: error-coloured text Delete, 48 px filled Save', (
      tester,
    ) async {
      await open(tester);
      final del = tester.widget<TextButton>(
        find.byKey(const Key('item-delete-0')),
      );
      final scheme = Theme.of(
        tester.element(find.byKey(const Key('item-delete-0'))),
      ).colorScheme;
      expect(del.style!.foregroundColor!.resolve({}), scheme.error);
      final save = find.byKey(const Key('item-save-0'));
      expect(tester.widget(save), isA<FilledButton>());
      expect(tester.getSize(save).height, 48);
      expect(
        tester.getTopLeft(find.byKey(const Key('item-delete-0'))).dx,
        lessThan(tester.getTopLeft(save).dx),
      );
    });
  });

  group('item delete (undo instead of asking)', () {
    testWidgets('deleting is immediate and Undo brings the item back', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      await tester.tap(find.byKey(const Key('item-delete-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('delete-confirm')), findsNothing);
      expect(textOf(tester, 'total-kcal'), contains('165'));
      expect(find.byKey(const Key('undo-delete-item')), findsOneWidget);

      await tester.tap(find.byKey(const Key('undo-delete-item')));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'total-kcal'), contains('365'));
      expect(textOf(tester, 'item-kcal-0'), contains('200'));
      expect(find.byKey(const Key('item-1')), findsOneWidget);
    });

    testWidgets('Confirm removes the item and the totals follow', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal());
      await expand(tester, 0);
      await deleteItem(tester, 0);

      expect(find.byKey(const Key('item-1')), findsNothing);
      expect(textOf(tester, 'total-kcal'), contains('165'));
    });

    testWidgets('deleting the last item disables Save', (tester) async {
      await h.pumpConfirm(tester, meal(items: [rice()]));
      await expand(tester, 0);
      await deleteItem(tester, 0);

      expect(find.byKey(const Key('item-0')), findsNothing);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save-button')))
            .onPressed,
        isNull,
      );
    });
  });

  group('food memory on save (AC4)', () {
    testWidgets('Save hands the meal items to the food store', (tester) async {
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('save-button')));
      await tester.pumpAndSettle();

      expect(h.foods.upserted.single.map((i) => i.food), ['Rice', 'Chicken']);
    });

    testWidgets('Discard stores nothing', (tester) async {
      await h.pumpConfirm(tester, meal());
      await discardViaMenu(tester);
      expect(h.foods.upserted, isEmpty);
    });
  });

  group('compact layout (AC4)', () {
    testWidgets('2 item cards are visible above Save at 412x800', (
      tester,
    ) async {
      await h.pumpConfirm(tester, meal(), height: 800);
      final saveTop = tester
          .getTopLeft(find.byKey(const Key('save-button')))
          .dy;
      for (final k in ['item-0', 'item-1']) {
        final r = tester.getRect(find.byKey(Key(k)));
        expect(r.top, greaterThanOrEqualTo(0), reason: k);
        expect(r.bottom, lessThanOrEqualTo(saveTop), reason: k);
      }
    });
  });

  group('re-analyze mic (AC2)', () {
    testWidgets('the mic fills the note field and it is sent', (tester) async {
      h.speech.transcript = 'brown rice';
      h.estimator.result = meal();
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('reanalyze-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note-mic')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<TextField>(find.byKey(const Key('note-field')))
            .controller!
            .text,
        contains('brown rice'),
      );
      await tester.tap(find.byKey(const Key('reanalyze-submit')));
      await tester.pumpAndSettle();
      expect(h.estimator.lastNote, contains('brown rice'));
    });

    testWidgets('an unavailable engine shows a message in the dialog', (
      tester,
    ) async {
      h.speech.isAvailable = false;
      await h.pumpConfirm(tester, meal());
      await tester.tap(find.byKey(const Key('reanalyze-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note-mic')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('speech-message')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('note-field')), 'typed');
      expect(find.text('typed'), findsOneWidget);
    });
  });
}
