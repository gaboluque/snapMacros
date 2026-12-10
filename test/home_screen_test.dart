import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/screens/composer_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/screens/my_foods_screen.dart';
import 'package:snap_macros/screens/settings_screen.dart';
import 'package:snap_macros/services/app_config.dart';
import 'package:snap_macros/services/health_writer.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

void main() {
  late Harness h;
  setUp(() => h = Harness());

  testWidgets('shows an empty state with no meals', (tester) async {
    await h.init();
    await h.pump(tester, const HomeScreen());
    expect(find.byKey(const Key('empty-history')), findsOneWidget);
  });

  testWidgets('lists today meals and daily totals', (tester) async {
    await h.init();
    h.repo.meals.addAll([
      meal(id: 'a'),
      meal(id: 'b', items: [rice(quantity: 2)]),
    ]);
    await h.pump(tester, const HomeScreen());

    expect(find.byKey(const Key('meal-a')), findsOneWidget);
    expect(find.byKey(const Key('meal-b')), findsOneWidget);
    expect(textOf(tester, 'meal-kcal-a'), contains('365'));
    expect(textOf(tester, 'meal-kcal-b'), contains('400'));
    expect(textOf(tester, 'daily-total-kcal'), contains('765'));
    expect(textOf(tester, 'daily-total-protein'), contains('43'));
  });

  testWidgets('a not synced meal shows a badge and a retry that syncs it', (
    tester,
  ) async {
    await h.init();
    h.repo.meals.add(meal(id: 'a', synced: false));
    await h.pump(tester, const HomeScreen());

    expect(find.byKey(const Key('not-synced-a')), findsOneWidget);
    await tester.tap(find.byKey(const Key('retry-a')));
    await tester.pumpAndSettle();
    expect(h.repo.retried, ['a']);
  });

  testWidgets('a synced meal has no badge', (tester) async {
    await h.init();
    h.repo.meals.add(meal(id: 'a', synced: true));
    await h.pump(tester, const HomeScreen());
    expect(find.byKey(const Key('not-synced-a')), findsNothing);
  });

  group('Health Connect banner', () {
    for (final status in [
      HealthStatus.notInstalled,
      HealthStatus.permissionDenied,
    ]) {
      testWidgets('shows one fix button when $status', (tester) async {
        await h.init();
        h.health.statusResult = status;
        await h.pump(tester, const HomeScreen());

        expect(find.byKey(const Key('hc-banner')), findsOneWidget);
        await tester.tap(find.byKey(const Key('hc-fix-button')));
        await tester.pumpAndSettle();
        expect(h.health.fixCalls, 1);
      });
    }

    testWidgets('is hidden when Health Connect is ready', (tester) async {
      await h.init();
      await h.pump(tester, const HomeScreen());
      expect(find.byKey(const Key('hc-banner')), findsNothing);
    });
  });

  group('no API key', () {
    testWidgets('Log a meal opens the composer even without a key', (
      tester,
    ) async {
      await h.init(apiKey: null);
      await h.pump(tester, const HomeScreen());
      await tester.tap(find.byKey(const Key('log-meal')));
      await tester.pumpAndSettle();
      expect(find.byType(ComposerScreen), findsOneWidget);
      expect(find.byKey(const Key('settings-prompt')), findsNothing);
    });

    testWidgets('with a key Log a meal opens the composer', (tester) async {
      await h.init();
      await h.pump(tester, const HomeScreen());
      await tester.tap(find.byKey(const Key('log-meal')));
      await tester.pumpAndSettle();
      expect(find.byType(ComposerScreen), findsOneWidget);
      expect(find.byKey(const Key('settings-prompt')), findsNothing);
    });
  });

  group('tabs (AC2)', () {
    testWidgets('Today and My foods destinations, Today first', (tester) async {
      await h.init();
      await h.pump(tester, const HomeScreen());
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byKey(const Key('tab-today')), findsOneWidget);
      expect(find.byKey(const Key('tab-foods')), findsOneWidget);
      expect(find.byKey(const Key('daily-total-kcal')), findsOneWidget);
      expect(find.byType(MyFoodsScreen), findsNothing);
    });

    testWidgets('My foods tab shows the foods, no back button', (tester) async {
      await h.init();
      await h.pump(tester, const HomeScreen());
      await tester.tap(find.byKey(const Key('tab-foods')));
      await tester.pumpAndSettle();

      expect(find.byType(MyFoodsScreen), findsOneWidget);
      expect(find.byKey(const Key('my-foods-empty')), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byKey(const Key('log-meal')), findsNothing);
      expect(find.byKey(const Key('daily-total-kcal')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-today')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily-total-kcal')), findsOneWidget);
      expect(find.byKey(const Key('log-meal')), findsOneWidget);
    });

    testWidgets('settings is still reachable from Today', (tester) async {
      await h.init();
      await h.pump(tester, const HomeScreen());
      await tester.tap(find.byKey(const Key('open-settings')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    });
  });

  group('past meals', () {
    testWidgets('opening one and saving updates the same record', (
      tester,
    ) async {
      await h.init();
      h.repo.meals.add(meal(id: 'a', synced: true));
      await h.pump(tester, const HomeScreen());

      await tester.tap(find.byKey(const Key('meal-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-button')));
      await tester.pumpAndSettle();

      expect(h.repo.updated.single.id, 'a');
      expect(h.repo.added, isEmpty);
      expect(find.byKey(const Key('meal-a')), findsOneWidget);
    });
  });

  group('daily goal ring', () {
    testWidgets('without a goal there is no ring, totals still show', (
      tester,
    ) async {
      await h.init();
      h.repo.meals.add(meal(id: 'a'));
      await h.pump(tester, const HomeScreen());
      expect(find.byKey(const Key('calorie-ring')), findsNothing);
      expect(textOf(tester, 'daily-total-kcal'), contains('365'));
    });

    testWidgets('with a goal the ring shows progress and remaining', (
      tester,
    ) async {
      await h.init();
      await h.config.setDailyGoalKcal(2000);
      h.repo.meals.add(meal(id: 'a'));
      await h.pump(tester, const HomeScreen());
      expect(find.byKey(const Key('calorie-ring')), findsOneWidget);
      expect(textOf(tester, 'goal-remaining'), contains('1635'));
      expect(textOf(tester, 'daily-total-kcal'), contains('365'));
    });

    testWidgets('over the goal says so instead of a negative number', (
      tester,
    ) async {
      await h.init();
      await h.config.setDailyGoalKcal(300);
      h.repo.meals.add(meal(id: 'a'));
      await h.pump(tester, const HomeScreen());
      expect(textOf(tester, 'goal-remaining'), isNot(contains('-')));
      expect(textOf(tester, 'goal-remaining'), contains('over'));
    });
  });

  group('macro goals on Today (slice 1)', () {
    MealItem item(double kcal, double p, double c, double f) => MealItem(
      food: 'Mix',
      quantity: 1,
      unitLabel: 'bowl',
      grams: 100,
      kcal: kcal,
      proteinG: p,
      carbsG: c,
      fatG: f,
    );

    LinearProgressIndicator bar(WidgetTester t, String k) =>
        t.widget<LinearProgressIndicator>(find.byKey(Key('macro-bar-$k')));

    testWidgets('a set goal shows consumed / goal and progress towards it', (
      tester,
    ) async {
      await h.init();
      await h.config.setMacroGoals(const MacroGoals(proteinG: 100));
      h.repo.meals.add(meal(id: 'a', items: [item(400, 25, 50, 11)]));
      await h.pump(tester, const HomeScreen());
      expect(textOf(tester, 'daily-total-protein'), '25 / 100 g');
      expect(bar(tester, 'protein').value, closeTo(0.25, 0.001));
      final scheme = Theme.of(
        tester.element(find.byKey(const Key('macro-bar-protein'))),
      ).colorScheme;
      expect(bar(tester, 'protein').color, scheme.primary);
    });

    testWidgets('unset goals keep plain totals and the kcal-share bar', (
      tester,
    ) async {
      await h.init();
      await h.config.setMacroGoals(const MacroGoals(proteinG: 100));
      h.repo.meals.add(meal(id: 'a', items: [item(400, 25, 50, 11)]));
      await h.pump(tester, const HomeScreen());
      expect(textOf(tester, 'daily-total-carbs'), '50 g');
      expect(bar(tester, 'carbs').value, closeTo(200 / 400, 0.001));
    });

    testWidgets('reaching or passing a goal is calm: full bar, never red', (
      tester,
    ) async {
      await h.init();
      await h.config.setMacroGoals(const MacroGoals(fatG: 10));
      h.repo.meals.add(meal(id: 'a', items: [item(400, 25, 50, 15)]));
      await h.pump(tester, const HomeScreen());
      expect(textOf(tester, 'daily-total-fat'), '15 / 10 g');
      expect(bar(tester, 'fat').value, 1);
      final scheme = Theme.of(
        tester.element(find.byKey(const Key('macro-bar-fat'))),
      ).colorScheme;
      expect(bar(tester, 'fat').color, isNot(scheme.error));
      expect(bar(tester, 'fat').color, isNot(scheme.primary));
    });

    testWidgets('exactly at the goal counts as reached: neutral, full', (
      tester,
    ) async {
      await h.init();
      await h.config.setMacroGoals(const MacroGoals(fatG: 10));
      h.repo.meals.add(meal(id: 'a', items: [item(400, 25, 50, 10)]));
      await h.pump(tester, const HomeScreen());
      expect(textOf(tester, 'daily-total-fat'), '10 / 10 g');
      final scheme = Theme.of(
        tester.element(find.byKey(const Key('macro-bar-fat'))),
      ).colorScheme;
      expect(bar(tester, 'fat').value, 1);
      expect(bar(tester, 'fat').color, scheme.onSurfaceVariant);
    });

    testWidgets('an existing kcal goal still works untouched', (tester) async {
      await h.init();
      await h.config.setDailyGoalKcal(2000);
      h.repo.meals.add(meal(id: 'a'));
      await h.pump(tester, const HomeScreen());
      expect(textOf(tester, 'goal-remaining'), '1635 kcal left');
      expect(textOf(tester, 'goal-target'), '365 / 2000 kcal');
    });
  });

  group('compact Today (ui-polish-2 AC1)', () {
    MealItem item(double kcal, double p, double c, double f) => MealItem(
      food: 'Mix',
      quantity: 1,
      unitLabel: 'bowl',
      grams: 100,
      kcal: kcal,
      proteinG: p,
      carbsG: c,
      fatG: f,
    );

    Future<void> openToday(WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await h.pump(tester, const HomeScreen());
    }

    testWidgets('kcal are whole numbers, grams keep a decimal only under 10', (
      tester,
    ) async {
      await h.init();
      await h.config.setDailyGoalKcal(2000);
      h.repo.meals.add(
        meal(id: 'a', items: [item(1273.1, 35.04, 120.6, 4.14)]),
      );
      await openToday(tester);

      expect(textOf(tester, 'daily-total-kcal'), '1273');
      expect(textOf(tester, 'meal-kcal-a'), '1273 kcal');
      expect(textOf(tester, 'goal-remaining'), '727 kcal left');
      expect(textOf(tester, 'daily-total-protein'), '35 g');
      expect(textOf(tester, 'daily-total-carbs'), '121 g');
      expect(textOf(tester, 'daily-total-fat'), '4.1 g');
    });

    testWidgets('summary card is compact: 112 px ring, kcal left, goal', (
      tester,
    ) async {
      await h.init();
      await h.config.setDailyGoalKcal(2000);
      h.repo.meals.add(meal(id: 'a'));
      await openToday(tester);

      expect(
        tester.getSize(find.byKey(const Key('calorie-ring'))),
        const Size(112, 112),
      );
      expect(textOf(tester, 'goal-remaining'), '1635 kcal left');
      expect(textOf(tester, 'goal-target'), contains('2000'));
      expect(
        tester.getSize(find.byKey(const Key('summary-card'))).height,
        lessThan(300),
      );
    });

    testWidgets('each macro row has a thin bar: share of eaten kcal', (
      tester,
    ) async {
      await h.init();
      h.repo.meals.add(meal(id: 'a', items: [item(400, 25, 50, 11.1)]));
      await openToday(tester);

      double value(String k) => tester
          .widget<LinearProgressIndicator>(find.byKey(Key('macro-bar-$k')))
          .value!;
      expect(value('protein'), closeTo(100 / 400, 0.001));
      expect(value('carbs'), closeTo(200 / 400, 0.001));
      expect(value('fat'), closeTo(99.9 / 400, 0.001));
      expect(
        tester.getSize(find.byKey(const Key('macro-bar-protein'))).height,
        lessThanOrEqualTo(8),
      );
    });

    testWidgets('macro bars are empty, not NaN, with no meals', (tester) async {
      await h.init();
      await openToday(tester);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('macro-bar-protein')),
            )
            .value,
        0,
      );
    });

    testWidgets('meal row: kcal right-aligned at title height, 12 px gaps', (
      tester,
    ) async {
      await h.init();
      h.repo.meals.addAll([meal(id: 'a'), meal(id: 'b')]);
      await openToday(tester);

      final title = tester.getRect(find.byKey(const Key('meal-title-a')));
      final kcal = tester.getRect(find.byKey(const Key('meal-kcal-a')));
      final row = tester.getRect(find.byKey(const Key('meal-a')));
      expect((kcal.top - title.top).abs(), lessThan(6));
      expect(row.right - kcal.right, lessThanOrEqualTo(16));
      expect(
        tester.getSize(find.byKey(const Key('meal-thumb-a'))),
        const Size(64, 64),
      );
      final next = tester.getRect(find.byKey(const Key('meal-b')));
      expect(next.top - row.bottom, 12);
    });

    testWidgets('the last row clears the Log a meal button', (tester) async {
      await h.init();
      h.repo.meals.addAll([for (final i in 'abcdefgh'.split('')) meal(id: i)]);
      await openToday(tester);

      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      final last = tester.getRect(find.byKey(const Key('meal-h')));
      final fab = tester.getRect(find.byKey(const Key('log-meal')));
      expect(last.bottom, lessThanOrEqualTo(fab.top));
    });

    testWidgets('settings keeps a 48 px target', (tester) async {
      await h.init();
      await openToday(tester);
      final s = tester.getSize(find.byKey(const Key('open-settings')));
      expect(s.width, greaterThanOrEqualTo(48));
      expect(s.height, greaterThanOrEqualTo(48));
    });
  });

  group('swipe to delete', () {
    Future<void> swipe(WidgetTester tester) async {
      await tester.fling(
        find.byKey(const Key('meal-a')),
        const Offset(-800, 0),
        2000,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('hides the meal and offers Undo, no dialog', (tester) async {
      await h.init();
      h.repo.meals.add(meal(id: 'a', synced: true));
      await h.pump(tester, const HomeScreen());
      await swipe(tester);

      expect(find.byKey(const Key('meal-a')), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Undo'), findsOneWidget);
      expect(h.repo.meals, hasLength(1)); // not deleted yet
    });

    testWidgets('Undo brings the meal back and never deletes it', (
      tester,
    ) async {
      await h.init();
      h.repo.meals.add(meal(id: 'a', synced: true));
      await h.pump(tester, const HomeScreen());
      await swipe(tester);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle(const Duration(seconds: 10));

      expect(find.byKey(const Key('meal-a')), findsOneWidget);
      expect(h.repo.meals, hasLength(1));
    });

    testWidgets('the delete runs once the undo window passes', (tester) async {
      await h.init();
      h.repo.meals.add(meal(id: 'a', synced: true));
      await h.pump(tester, const HomeScreen());
      await swipe(tester);

      await tester.pumpAndSettle(const Duration(seconds: 10));
      expect(h.repo.meals, isEmpty);
      expect(find.byKey(const Key('meal-a')), findsNothing);
    });

    testWidgets('a failed delete restores the meal and shows an error', (
      tester,
    ) async {
      await h.init();
      h.repo
        ..meals.add(meal(id: 'a', synced: true))
        ..deleteFails = true;
      await h.pump(tester, const HomeScreen());
      await swipe(tester);

      // Past the undo window, then look while the error snackbar is open.
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('meal-a')), findsOneWidget);
      expect(find.textContaining('Kept'), findsOneWidget);
    });

    testWidgets('the undo window is 7 seconds', (tester) async {
      await h.init();
      h.repo.meals.add(meal(id: 'a', synced: true));
      await h.pump(tester, const HomeScreen());
      await swipe(tester);
      await tester.pump(const Duration(seconds: 5));
      expect(h.repo.meals, hasLength(1), reason: 'still undoable at 5 s');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(h.repo.meals, isEmpty);
    });

    testWidgets('the failure offers "Remove from app only"', (tester) async {
      await h.init();
      h.repo
        ..meals.add(meal(id: 'a', synced: true))
        ..deleteFails = true;
      await h.pump(tester, const HomeScreen());
      await swipe(tester);
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const Key('remove-local')));
      await tester.pumpAndSettle();
      expect(h.repo.meals, isEmpty);
      expect(find.byKey(const Key('meal-a')), findsNothing);
    });

    testWidgets('Retry for a meal deleted meanwhile does not crash', (
      tester,
    ) async {
      await h.init();
      h.repo.meals.add(meal(id: 'a', synced: false));
      await h.pump(tester, const HomeScreen());
      h.repo.meals.clear();
      await tester.tap(find.byKey(const Key('retry-a')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
