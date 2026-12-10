import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/main.dart';
import 'package:snap_macros/screens/analyze_screen.dart';
import 'package:snap_macros/screens/composer_screen.dart';
import 'package:snap_macros/screens/confirm_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/screens/settings_screen.dart';
import 'package:snap_macros/services/food_store.dart';
import 'package:snap_macros/services/health_writer.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

FoodEntry oats({String name = 'oats'}) => FoodEntry(
  name: name,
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
  });

  NavigatorState nav(WidgetTester t) =>
      t.state<NavigatorState>(find.byType(Navigator).first);

  Future<void> toComposer(WidgetTester t) async {
    await h.pump(t, const HomeScreen());
    await t.tap(find.byKey(const Key('log-meal')));
    await t.pumpAndSettle();
  }

  group('back is never a silent discard', () {
    testWidgets('a new meal on Confirm asks first; Keep editing stays', (
      t,
    ) async {
      await h.pumpConfirm(t, meal());
      nav(t).maybePop();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('delete-confirm')), findsOneWidget);
      await t.tap(find.byKey(const Key('delete-cancel')));
      await t.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsOneWidget);

      nav(t).maybePop();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('delete-confirm')));
      await t.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsNothing);
      expect(h.repo.added, isEmpty);
    });

    testWidgets('an unchanged saved meal leaves at once; an edited one asks', (
      t,
    ) async {
      await h.pumpConfirm(t, meal(), editing: true);
      nav(t).maybePop();
      await t.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsNothing);

      await h.pumpConfirm(t, meal(), editing: true);
      await t.ensureVisible(find.byKey(const Key('meal-type-dinner')));
      await t.tap(find.byKey(const Key('meal-type-dinner')));
      await t.pumpAndSettle();
      nav(t).maybePop();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('delete-confirm')), findsOneWidget);
    });

    testWidgets('Save still leaves without asking', (t) async {
      await h.pumpConfirm(t, meal());
      await t.tap(find.byKey(const Key('save-button')));
      await t.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsNothing);
      expect(find.byKey(const Key('delete-confirm')), findsNothing);
    });

    testWidgets('the Composer asks only when it holds something', (t) async {
      await toComposer(t);
      nav(t).maybePop();
      await t.pumpAndSettle();
      expect(find.byType(ComposerScreen), findsNothing);

      await t.tap(find.byKey(const Key('log-meal')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('composer-field')), 'pizza');
      await t.pump();
      nav(t).maybePop();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('composer-discard-confirm')), findsOneWidget);
      await t.tap(find.byKey(const Key('composer-discard-keep')));
      await t.pumpAndSettle();
      expect(find.byType(ComposerScreen), findsOneWidget);
      nav(t).maybePop();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('composer-discard-confirm')));
      await t.pumpAndSettle();
      expect(find.byType(ComposerScreen), findsNothing);
    });
  });

  group('the API key is needed only to analyze', () {
    testWidgets('Analyze with a note and no key opens the prompt', (t) async {
      await h.init(apiKey: null);
      await toComposer(t);
      await t.enterText(find.byKey(const Key('composer-field')), 'pizza');
      await t.pump();
      await t.tap(find.byKey(const Key('composer-analyze')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-prompt')), findsOneWidget);
      expect(h.estimator.calls, 0);
      await t.tap(find.byKey(const Key('settings-prompt-open')));
      await t.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('foods-only Review needs no key', (t) async {
      await h.init(apiKey: null);
      h.foods.entries.add(oats());
      t.view.physicalSize = const Size(412, 1100);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await toComposer(t);
      await t.tap(find.byKey(const Key('composer-add-from-foods')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('food-pick-oats')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('composer-analyze')));
      await t.pumpAndSettle();
      expect(find.byType(ConfirmScreen), findsOneWidget);
      expect(find.byKey(const Key('settings-prompt')), findsNothing);
    });
  });

  group('tabs keep their state', () {
    testWidgets('the Ideas note survives a tab switch', (t) async {
      t.view.physicalSize = const Size(412, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await h.pump(t, const HomeScreen());
      await t.tap(find.byKey(const Key('tab-ideas')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('ideas-field')), 'eggs, spinach');
      await t.tap(find.byKey(const Key('tab-today')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('tab-ideas')));
      await t.pumpAndSettle();
      expect(
        t
            .widget<TextField>(find.byKey(const Key('ideas-field')))
            .controller!
            .text,
        'eggs, spinach',
      );
    });

    testWidgets('My foods keeps its search and still refreshes', (t) async {
      h.foods.entries.addAll([
        for (var i = 0; i < 9; i++) oats(name: 'food $i'),
        oats(name: 'bread'),
      ]);
      await h.pump(t, const HomeScreen());
      await t.tap(find.byKey(const Key('tab-foods')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('food-search')), 'bre');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('tab-today')));
      await t.pumpAndSettle();
      h.foods.entries.add(oats(name: 'brewed tea'));
      await t.tap(find.byKey(const Key('tab-foods')));
      await t.pumpAndSettle();
      expect(
        t
            .widget<TextField>(find.byKey(const Key('food-search')))
            .controller!
            .text,
        'bre',
      );
      expect(find.byKey(const Key('food-brewed tea')), findsOneWidget);
    });
  });

  testWidgets('"Saved, but not synced" offers Retry', (t) async {
    h.repo.nextAddSynced = false;
    await h.pumpConfirm(t, meal());
    await t.tap(find.byKey(const Key('save-button')));
    await t.pumpAndSettle();
    expect(find.textContaining('not synced'), findsOneWidget);
    await t.tap(find.byKey(const Key('save-retry')));
    await t.pumpAndSettle();
    expect(h.repo.retried, ['meal-1']);
  });

  group('first run', () {
    testWidgets('a card with both steps shows until dismissed', (t) async {
      await h.init(apiKey: null, firstRunDismissed: false);
      await h.pump(t, const HomeScreen());
      expect(find.byKey(const Key('first-run-card')), findsOneWidget);
      expect(find.byKey(const Key('first-run-key-done')), findsNothing);
      await t.tap(find.byKey(const Key('first-run-settings')));
      await t.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('first-run-dismiss')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('first-run-card')), findsNothing);
      expect(h.config.prefs.getBool('first_run_dismissed'), true);
    });

    testWidgets('the Health Connect step runs Fix and replaces the banner', (
      t,
    ) async {
      await h.init(firstRunDismissed: false);
      h.health.statusResult = HealthStatus.permissionDenied;
      await h.pump(t, const HomeScreen());
      expect(find.byKey(const Key('first-run-key-done')), findsOneWidget);
      expect(find.byKey(const Key('hc-banner')), findsNothing);
      await t.tap(find.byKey(const Key('first-run-health')));
      await t.pumpAndSettle();
      expect(h.health.fixCalls, 1);
    });

    testWidgets('it disappears once both steps are done', (t) async {
      await h.init(firstRunDismissed: false);
      await h.pump(t, const HomeScreen());
      expect(find.byKey(const Key('first-run-card')), findsNothing);
    });
  });

  group('privacy disclosure', () {
    Future<void> analyzeNote(WidgetTester t) async {
      await toComposer(t);
      await t.enterText(find.byKey(const Key('composer-field')), 'pizza');
      await t.pump();
      await t.tap(find.byKey(const Key('composer-analyze')));
      await t.pumpAndSettle();
    }

    testWidgets('the first Claude call asks; Cancel sends nothing', (t) async {
      await h.init(privacyAccepted: false);
      await analyzeNote(t);
      expect(find.byKey(const Key('privacy-dialog')), findsOneWidget);
      await t.tap(find.byKey(const Key('privacy-cancel')));
      await t.pumpAndSettle();
      expect(h.estimator.calls, 0);
      expect(find.byType(AnalyzeScreen), findsNothing);
      expect(h.config.prefs.getBool('privacy_accepted'), isNull);
    });

    testWidgets('Accept goes on, is remembered and is not asked again', (
      t,
    ) async {
      await h.init(privacyAccepted: false);
      h.estimator.result = meal();
      await analyzeNote(t);
      await t.tap(find.byKey(const Key('privacy-accept')));
      await t.pumpAndSettle();
      expect(h.estimator.calls, 1);
      expect(h.config.prefs.getBool('privacy_accepted'), true);
    });

    testWidgets('Settings has a Privacy page', (t) async {
      await h.pump(t, const SettingsScreen());
      await t.ensureVisible(find.byKey(const Key('privacy-tile')));
      await t.tap(find.byKey(const Key('privacy-tile')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('privacy-page')), findsOneWidget);
    });

    testWidgets('the Health Connect rationale opens the Privacy page', (
      t,
    ) async {
      t.binding.platformDispatcher.defaultRouteNameTestValue = '/privacy';
      addTearDown(t.binding.platformDispatcher.clearDefaultRouteNameTestValue);
      await h.pump(t, const SnapMacrosApp(), wrap: false);
      expect(find.byKey(const Key('privacy-page')), findsOneWidget);
    });
  });
}
