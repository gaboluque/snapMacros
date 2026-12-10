import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/screens/composer_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/screens/settings_screen.dart';
import 'package:snap_macros/services/app_config.dart';
import 'package:snap_macros/services/food_store.dart';
import 'package:snap_macros/services/health_writer.dart';
import 'package:snap_macros/services/macro_estimator.dart';
import 'package:snap_macros/theme.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
  });

  group('colour', () {
    for (final b in Brightness.values) {
      test('warning text reaches 4.5:1 on ${b.name} surfaces', () {
        final scheme = buildTheme(b).colorScheme;
        final w = MacroColors.warningFor(b);
        for (final bg in [
          scheme.surface,
          scheme.surfaceContainerLow,
          scheme.surfaceContainerHigh,
        ]) {
          expect(contrast(w, bg), greaterThanOrEqualTo(4.5), reason: '$bg');
        }
      });

      test('field edges are visible (3:1) on ${b.name} surfaces', () {
        final t = buildTheme(b);
        final border =
            (t.inputDecorationTheme.enabledBorder! as OutlineInputBorder)
                .borderSide
                .color;
        expect(
          contrast(border, t.colorScheme.surface),
          greaterThanOrEqualTo(3),
        );
      });
    }
  });

  group('touch targets are at least 48 dp', () {
    double h48(WidgetTester t, String key) =>
        t.getSize(find.byKey(Key(key))).height;

    testWidgets('Home: Fix and Retry', (t) async {
      h.health.statusResult = HealthStatus.permissionDenied;
      h.repo.meals.add(meal(id: 'a', synced: false));
      await h.pump(t, const HomeScreen());
      expect(h48(t, 'hc-fix-button'), greaterThanOrEqualTo(48));
      expect(h48(t, 'retry-a'), greaterThanOrEqualTo(48));
    });

    testWidgets('Settings: Fix', (t) async {
      h.health.statusResult = HealthStatus.permissionDenied;
      await h.pump(t, const SettingsScreen());
      await t.ensureVisible(find.byKey(const Key('hc-fix-button')));
      expect(h48(t, 'hc-fix-button'), greaterThanOrEqualTo(48));
    });

    testWidgets('Ideas: the Settings button', (t) async {
      await h.pump(t, const HomeScreen());
      await t.tap(find.byKey(const Key('tab-ideas')));
      await t.pumpAndSettle();
      expect(h48(t, 'ideas-settings'), greaterThanOrEqualTo(48));
    });
  });

  group('macros keep their colour and are named', () {
    MealItem item(double p) => MealItem(
      food: 'Mix',
      quantity: 1,
      unitLabel: 'bowl',
      grams: 100,
      kcal: 400,
      proteinG: p,
      carbsG: 50,
      fatG: 11,
    );

    testWidgets('a goal bar stays the macro colour; reaching shows a check', (
      t,
    ) async {
      await h.config.setMacroGoals(const MacroGoals(proteinG: 25, fatG: 100));
      h.repo.meals.add(meal(id: 'a', items: [item(25)]));
      await h.pump(t, const HomeScreen());
      Color barColor(String k) => t
          .widget<LinearProgressIndicator>(find.byKey(Key('macro-bar-$k')))
          .color!;
      expect(barColor('protein'), MacroColors.protein);
      expect(barColor('fat'), MacroColors.fat);
      expect(find.byKey(const Key('goal-reached-protein')), findsOneWidget);
      expect(find.byKey(const Key('goal-reached-fat')), findsNothing);
    });

    testWidgets('Home has a P/C/F legend', (t) async {
      h.repo.meals.add(meal(id: 'a'));
      await h.pump(t, const HomeScreen());
      expect(find.byKey(const Key('macro-legend')), findsOneWidget);
      expect(find.text('P protein'), findsOneWidget);
    });

    testWidgets('meal rows and macro chips have spoken labels', (t) async {
      final handle = t.ensureSemantics();
      h.repo.meals.add(meal(id: 'a'));
      await h.pump(t, const HomeScreen());
      final tile = t.getSemantics(find.byKey(const Key('meal-title-a')));
      // The row announces name, kcal and macros in words.
      expect(
        find.bySemanticsLabel(RegExp(r'Chicken and rice.*365 kcal')),
        findsWidgets,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Protein 35 g')),
        findsWidgets,
        reason: tile.label,
      );
      handle.dispose();
    });
  });

  testWidgets('"+N over" carries its unit', (t) async {
    t.view.physicalSize = const Size(412, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await h.config.setMacroGoals(const MacroGoals(kcal: 300, proteinG: 20));
    h.repo.meals.add(meal(id: 'a'));
    await h.pump(t, const HomeScreen());
    await t.tap(find.byKey(const Key('tab-ideas')));
    await t.pumpAndSettle();
    expect(textOf(t, 'left-kcal'), '+65 kcal over');
    expect(textOf(t, 'left-protein'), '+15 g over');
  });

  testWidgets('a broken photo placeholder uses the theme, not black12', (
    t,
  ) async {
    h.photos.galleryBytes = Uint8List.fromList([1, 2, 3]);
    await h.pump(t, const ComposerScreen());
    await t.tap(find.byKey(const Key('composer-gallery')));
    await t.pumpAndSettle();
    final scheme = Theme.of(
      t.element(find.byKey(const Key('composer-photo'))),
    ).colorScheme;
    final fills = find
        .descendant(
          of: find.byKey(const Key('composer-photo')),
          matching: find.byType(ColoredBox),
        )
        .evaluate()
        .map((e) => (e.widget as ColoredBox).color);
    expect(fills, contains(scheme.surfaceContainerHighest));
    expect(fills, isNot(contains(Colors.black12)));
  });

  group('no overflow at 320 dp with text x2.0', () {
    void small(WidgetTester t) {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
    }

    FoodEntry longFood(String name) => FoodEntry(
      name: name,
      unitLabel: 'bowl',
      gramsPerPortion: 80,
      kcal: 1300,
      proteinG: 10,
      carbsG: 50,
      fatG: 6,
      lastUsed: DateTime(2026, 1, 21),
    );

    testWidgets('Composer with a photo and long food rows', (t) async {
      small(t);
      h.photos.galleryBytes = Uint8List.fromList([1, 2, 3]);
      h.foods.entries.add(
        longFood('whole grain oats with almond milk and sliced banana'),
      );
      await h.pump(t, const HomeScreen());
      await t.tap(find.byKey(const Key('log-meal')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byKey(const Key('composer-gallery')),
        100,
        scrollable: find
            .descendant(
              of: find.byType(ComposerScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.tap(find.byKey(const Key('composer-gallery')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byKey(const Key('composer-add-from-foods')),
        100,
        scrollable: find
            .descendant(
              of: find.byType(ComposerScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.tap(find.byKey(const Key('composer-add-from-foods')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key('food-pick-${h.foods.entries.first.name}')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });

    testWidgets('Confirm cards with long names and the item sheet', (t) async {
      small(t);
      final long = MealItem(
        food: 'Whole grain rice cake with almond butter and sliced banana',
        quantity: 1,
        unitLabel: 'portion',
        grams: 150,
        kcal: 1234,
        proteinG: 14,
        carbsG: 44,
        fatG: 20,
      );
      await h.pumpConfirm(t, meal(items: [long, chicken()]));
      t.view.physicalSize = const Size(320, 568);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('item-0')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });

    testWidgets('Analyze error card', (t) async {
      small(t);
      h.estimator.error = const EstimatorException(
        EstimatorError.network,
        'No connection, try again and check that your phone is online',
      );
      await h.pump(t, const ComposerScreen());
      await t.enterText(find.byKey(const Key('composer-field')), 'pizza');
      await t.pump();
      await t.ensureVisible(find.byKey(const Key('composer-analyze')));
      await t.tap(find.byKey(const Key('composer-analyze')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('analyze-error')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('Today with goals and a not-synced meal', (t) async {
      small(t);
      await h.config.setMacroGoals(
        const MacroGoals(kcal: 2000, proteinG: 150, carbsG: 250, fatG: 70),
      );
      h.repo.meals.add(meal(id: 'a', synced: false));
      await h.pump(t, const HomeScreen());
      expect(t.takeException(), isNull);
    });
  });
}
