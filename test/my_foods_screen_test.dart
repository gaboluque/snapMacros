import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/my_foods_screen.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The screen is a tab body: Home owns the Scaffold.
    await h.pump(tester, const Scaffold(body: MyFoodsScreen()));
  }

  Future<void> type(WidgetTester t, String key, String text) async {
    await t.enterText(find.byKey(Key(key)), text);
    await t.pumpAndSettle();
  }

  String textOf(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  String fieldText(WidgetTester t, String key) =>
      t.widget<TextField>(find.byKey(Key(key))).controller!.text;

  testWidgets('an empty store shows the empty state', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('my-foods-empty')), findsOneWidget);
    expect(find.textContaining('No foods yet'), findsOneWidget);
  });

  testWidgets('lists the stored foods and hides the empty state', (
    tester,
  ) async {
    h.foods.entries.addAll([food(name: 'rice'), food(name: 'oat porridge')]);
    await open(tester);

    expect(find.byKey(const Key('my-foods-empty')), findsNothing);
    expect(find.byKey(const Key('food-rice')), findsOneWidget);
    expect(find.byKey(const Key('food-oat porridge')), findsOneWidget);
  });

  group('edit', () {
    setUp(() {
      h.foods.entries.add(
        food(
          name: 'rice',
          grams: 150,
          kcal: 200,
          protein: 4,
          carbs: 44,
          fat: 0.5,
        ),
      );
    });

    testWidgets('tapping a food opens its values per portion', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('food-rice')));
      await tester.pumpAndSettle();

      expect(fieldText(tester, 'food-name'), 'rice');
      expect(fieldText(tester, 'food-grams'), '150');
      expect(fieldText(tester, 'food-kcal'), '200');
      expect(fieldText(tester, 'food-protein'), '4');
      expect(fieldText(tester, 'food-carbs'), '44');
      expect(fieldText(tester, 'food-fat'), '0.5');
    });

    testWidgets('renaming onto another food asks before overwriting', (
      tester,
    ) async {
      h.foods.entries.add(food(name: 'oats', kcal: 111));
      await open(tester);
      await tester.tap(find.byKey(const Key('food-rice')));
      await tester.pumpAndSettle();
      await type(tester, 'food-name', 'Oats');
      await tester.tap(find.byKey(const Key('food-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('overwrite-confirm')), findsOneWidget);

      await tester.tap(find.byKey(const Key('overwrite-cancel')));
      await tester.pumpAndSettle();
      expect(h.foods.entries.map((e) => e.name), ['rice', 'oats']);
      expect(h.foods.entries.last.kcal, 111);

      await tester.tap(find.byKey(const Key('food-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('overwrite-confirm')));
      await tester.pumpAndSettle();
      expect(h.foods.entries.map((e) => e.name), ['oats']);
      expect(h.foods.entries.single.kcal, 200);
    });

    testWidgets('Save stores the edit and marks the food corrected', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('food-rice')));
      await tester.pumpAndSettle();
      await type(tester, 'food-name', 'Brown rice');
      await type(tester, 'food-grams', '180');
      await type(tester, 'food-kcal', '230');
      await type(tester, 'food-protein', '5');
      await type(tester, 'food-carbs', '48');
      await type(tester, 'food-fat', '1.5');
      await tester.tap(find.byKey(const Key('food-save')));
      await tester.pumpAndSettle();

      final e = h.foods.entries.single;
      expect(e.name, 'brown rice');
      expect(e.gramsPerPortion, 180);
      expect(e.kcal, 230);
      expect(e.proteinG, 5);
      expect(e.carbsG, 48);
      expect(e.fatG, 1.5);
      expect(e.corrected, true);
      expect(find.byKey(const Key('food-brown rice')), findsOneWidget);
    });

    for (final bad in ['', 'abc', '-3']) {
      testWidgets('"$bad" in kcal is not saved', (tester) async {
        await open(tester);
        await tester.tap(find.byKey(const Key('food-rice')));
        await tester.pumpAndSettle();
        await type(tester, 'food-kcal', bad);
        await tester.tap(find.byKey(const Key('food-save')));
        await tester.pumpAndSettle();

        expect(h.foods.entries.single.kcal, 200);
        expect(h.foods.entries.single.corrected, false);
      });
    }

    testWidgets('leaving the editor without Save discards the edit', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('food-rice')));
      await tester.pumpAndSettle();
      await type(tester, 'food-kcal', '999');
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(h.foods.entries.single.kcal, 200);
      expect(h.foods.entries.single.corrected, false);
    });
  });

  group('add by hand (AC1)', () {
    Future<void> fillValid(
      WidgetTester tester, {
      String name = 'Oat bar',
    }) async {
      await type(tester, 'food-name', name);
      await type(tester, 'food-grams', '40');
      await type(tester, 'food-kcal', '160');
      await type(tester, 'food-protein', '3');
      await type(tester, 'food-carbs', '24');
      await type(tester, 'food-fat', '6');
    }

    testWidgets('the FAB opens the editor empty', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('food-add')));
      await tester.pumpAndSettle();

      for (final k in [
        'food-name',
        'food-grams',
        'food-kcal',
        'food-protein',
        'food-carbs',
        'food-fat',
      ]) {
        expect(fieldText(tester, k), '', reason: k);
      }
      expect(find.byKey(const Key('food-save')), findsOneWidget);
    });

    testWidgets('Save stores a new corrected entry and lists it', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('food-add')));
      await tester.pumpAndSettle();
      await fillValid(tester);
      await tester.tap(find.byKey(const Key('food-save')));
      await tester.pumpAndSettle();

      final e = h.foods.entries.single;
      expect(e.name, 'oat bar');
      expect(e.gramsPerPortion, 40);
      expect(e.kcal, 160);
      expect(e.proteinG, 3);
      expect(e.carbsG, 24);
      expect(e.fatG, 6);
      expect(e.corrected, true);
      expect(find.byKey(const Key('food-oat bar')), findsOneWidget);
      expect(find.byKey(const Key('my-foods-empty')), findsNothing);
    });

    testWidgets('a name with the same key updates the existing entry', (
      tester,
    ) async {
      h.foods.entries.add(food(name: 'oat bar', kcal: 100));
      await open(tester);
      await tester.tap(find.byKey(const Key('food-add')));
      await tester.pumpAndSettle();
      await fillValid(tester, name: '  OAT   Bar ');
      await tester.tap(find.byKey(const Key('food-save')));
      await tester.pumpAndSettle();

      final e = h.foods.entries.single;
      expect(e.kcal, 160);
      expect(e.corrected, true);
    });

    testWidgets('invalid input is not saved and the editor stays', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('food-add')));
      await tester.pumpAndSettle();
      await fillValid(tester);
      await type(tester, 'food-kcal', '0');
      await tester.tap(find.byKey(const Key('food-save')));
      await tester.pumpAndSettle();

      expect(h.foods.entries, isEmpty);
      expect(find.byKey(const Key('food-save')), findsOneWidget);
    });

    testWidgets('leaving without Save adds nothing', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('food-add')));
      await tester.pumpAndSettle();
      await fillValid(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(h.foods.entries, isEmpty);
      expect(find.byKey(const Key('my-foods-empty')), findsOneWidget);
    });
  });

  group('calmer list (ui-polish-2 AC2)', () {
    testWidgets('rows show unit, grams, kcal and macros; no bin', (
      tester,
    ) async {
      h.foods.entries.add(
        food(
          name: 'rice',
          grams: 150,
          kcal: 200.4,
          protein: 4,
          carbs: 44,
          fat: 0.5,
        ),
      );
      await open(tester);

      expect(textOf(tester, 'food-meta-rice'), '1 bowl · 150 g · 200 kcal');
      for (final m in ['4P', '44C', '0.5F']) {
        expect(find.text(m), findsOneWidget);
      }
      expect(find.byKey(const Key('food-delete-rice')), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
    });

    testWidgets('a long name stays on one line', (tester) async {
      h.foods.entries.add(
        food(name: 'extra long name of a food that keeps going and going on'),
      );
      await open(tester);
      final t = tester.widget<Text>(
        find.byKey(
          const Key(
            'food-title-extra long name of a food that keeps going and going on',
          ),
        ),
      );
      expect(t.maxLines, 1);
    });

    testWidgets('no search with 8 foods', (tester) async {
      h.foods.entries.addAll([for (var i = 0; i < 8; i++) food(name: 'f$i')]);
      await open(tester);
      expect(find.byKey(const Key('food-search')), findsNothing);
    });

    testWidgets('a search appears with 9 foods', (tester) async {
      h.foods.entries.addAll([for (var i = 0; i < 9; i++) food(name: 'f$i')]);
      await open(tester);
      expect(find.byKey(const Key('food-search')), findsOneWidget);
    });

    testWidgets('search filters by name and says when nothing matches', (
      tester,
    ) async {
      h.foods.entries.addAll([
        food(name: 'oat porridge'),
        for (var i = 0; i < 8; i++) food(name: 'f$i'),
      ]);
      await open(tester);
      await type(tester, 'food-search', 'OAT');
      expect(find.byKey(const Key('food-oat porridge')), findsOneWidget);
      expect(find.byKey(const Key('food-f1')), findsNothing);

      await type(tester, 'food-search', 'zzz');
      expect(find.byKey(const Key('food-search-empty')), findsOneWidget);
    });
  });

  group('delete', () {
    setUp(() => h.foods.entries.add(food(name: 'rice')));

    Future<void> openEditor(WidgetTester tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('food-rice')));
      await tester.pumpAndSettle();
    }

    testWidgets('adding a food offers no delete', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('food-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('food-editor-delete')), findsNothing);
    });

    testWidgets('the editor asks first and Cancel keeps the food', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.tap(find.byKey(const Key('food-editor-delete')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('delete-confirm')), findsOneWidget);
      expect(h.foods.entries, hasLength(1));

      await tester.tap(find.byKey(const Key('delete-cancel')));
      await tester.pumpAndSettle();
      expect(h.foods.entries, hasLength(1));
      expect(find.byKey(const Key('food-save')), findsOneWidget);
    });

    testWidgets('Confirm removes it, closes the editor, empty state returns', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.tap(find.byKey(const Key('food-editor-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-confirm')));
      await tester.pumpAndSettle();

      expect(h.foods.entries, isEmpty);
      expect(find.byKey(const Key('food-save')), findsNothing);
      expect(find.byKey(const Key('food-rice')), findsNothing);
      expect(find.byKey(const Key('my-foods-empty')), findsOneWidget);
    });
  });
}
