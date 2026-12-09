import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/screens/composer_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/screens/my_foods_screen.dart';
import 'package:snap_macros/screens/settings_screen.dart';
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
    testWidgets('Log a meal is blocked with a prompt to Settings', (
      tester,
    ) async {
      await h.init(apiKey: null);
      await h.pump(tester, const HomeScreen());

      await tester.tap(find.byKey(const Key('log-meal')));
      await tester.pumpAndSettle();

      expect(find.byType(ComposerScreen), findsNothing);
      expect(find.byKey(const Key('settings-prompt')), findsOneWidget);

      await tester.tap(find.byKey(const Key('settings-prompt-open')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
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
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('meal-a')), findsOneWidget);
      expect(find.textContaining('Kept'), findsOneWidget);
    });
  });
}
