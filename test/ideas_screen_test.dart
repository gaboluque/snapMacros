import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/composer_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/screens/settings_screen.dart';
import 'package:snap_macros/services/app_config.dart';
import 'package:snap_macros/services/macro_estimator.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
    h.estimator.suggestResult = threeIdeas();
  });

  Future<void> openIdeas(WidgetTester t, {bool phone = true}) async {
    if (phone) {
      t.view.physicalSize = const Size(412, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
    }
    await h.pump(t, const HomeScreen());
    await t.tap(find.byKey(const Key('tab-ideas')));
    await t.pumpAndSettle();
  }

  Future<void> suggest(WidgetTester t) async {
    await t.tap(find.byKey(const Key('ideas-suggest')));
    await t.pumpAndSettle();
  }

  group('tab', () {
    testWidgets('third tab with a lightbulb, no FAB', (t) async {
      await openIdeas(t);
      expect(find.byKey(const Key('tab-ideas')), findsOneWidget);
      expect(find.byIcon(Icons.lightbulb), findsOneWidget);
      expect(find.byKey(const Key('log-meal')), findsNothing);
      expect(find.byKey(const Key('food-add')), findsNothing);
    });
  });

  group('left today', () {
    testWidgets('shows goal minus eaten, and +N over, only for set goals', (
      t,
    ) async {
      await h.config.setMacroGoals(const MacroGoals(kcal: 300, proteinG: 100));
      h.repo.meals.add(meal(id: 'a')); // 365 kcal, 35 g protein
      await openIdeas(t);
      expect(textOf(t, 'left-kcal'), '+65 kcal over');
      expect(textOf(t, 'left-protein'), '65 g left');
      expect(find.byKey(const Key('left-carbs')), findsNothing);
      expect(find.byKey(const Key('left-fat')), findsNothing);
      expect(find.byKey(const Key('ideas-set-goals')), findsNothing);
    });

    testWidgets('no goals: a card sends you to Settings, Suggest still works', (
      t,
    ) async {
      await openIdeas(t);
      expect(find.text('Set goals to get targeted ideas'), findsOneWidget);
      await t.tap(find.byKey(const Key('ideas-settings')));
      await t.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await suggest(t);
      expect(h.estimator.suggestCalls, 1);
    });
  });

  group('refresh and robustness', () {
    testWidgets('Left today refreshes after Log it saves a meal', (t) async {
      await h.config.setMacroGoals(const MacroGoals(kcal: 2000));
      h.estimator.result = meal(id: 'new'); // 365 kcal
      await openIdeas(t);
      await suggest(t);
      expect(textOf(t, 'left-kcal'), '2000 kcal left');
      await t.tap(find.byKey(const Key('suggestion-0')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('suggestion-log-it')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('composer-analyze')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('save-button')));
      await t.pumpAndSettle();
      expect(h.repo.added, hasLength(1));
      expect(find.byKey(const Key('suggestion-0')), findsOneWidget);
      expect(textOf(t, 'left-kcal'), '1635 kcal left');
    });

    testWidgets('a double tap on Suggest sends one request', (t) async {
      h.estimator.suggestGate = Completer<void>();
      await openIdeas(t);
      final button = find.byKey(const Key('ideas-suggest'));
      await t.tap(button);
      await t.tap(button);
      await t.pump();
      h.estimator.suggestGate!.complete();
      await t.pumpAndSettle();
      expect(h.estimator.suggestCalls, 1);
    });

    testWidgets('an unexpected Error ends loading and offers Retry', (t) async {
      h.estimator.suggestError = StateError('storage');
      await openIdeas(t);
      await suggest(t);
      expect(find.byKey(const Key('ideas-error')), findsOneWidget);
      expect(find.byKey(const Key('ideas-loading')), findsNothing);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('ideas-suggest')))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('dictation fills the Ideas note', (t) async {
      h.speech.transcript = 'tomatoes and feta';
      await openIdeas(t);
      await t.tap(find.byKey(const Key('ideas-mic')));
      await t.pumpAndSettle();
      expect(
        t
            .widget<TextField>(find.byKey(const Key('ideas-field')))
            .controller!
            .text,
        'tomatoes and feta',
      );
      await t.tap(find.byKey(const Key('ideas-mic'))); // stop
      await t.pumpAndSettle();
    });
  });

  group('suggest', () {
    testWidgets('sends goals, totals, meals, note and one photo', (t) async {
      await h.config.setMacroGoals(const MacroGoals(kcal: 2000));
      h.repo.meals.add(meal(id: 'a'));
      h.photos.galleryBytes = Uint8List.fromList([1, 2, 3]);
      await openIdeas(t);
      await t.enterText(find.byKey(const Key('ideas-field')), 'eggs, spinach');
      await t.tap(find.byKey(const Key('ideas-gallery')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('ideas-photo')), findsOneWidget);
      await suggest(t);

      expect(h.estimator.lastGoals!.kcal, 2000);
      expect(h.estimator.lastTotals!.kcal, 365);
      expect(h.estimator.lastTodaysMeals, hasLength(1));
      expect(h.estimator.lastSuggestNote, 'eggs, spinach');
      expect(h.estimator.lastSuggestPhoto, isNotNull);
    });

    testWidgets('empty input is allowed (goals alone)', (t) async {
      await openIdeas(t);
      await suggest(t);
      expect(h.estimator.suggestCalls, 1);
      expect(h.estimator.lastSuggestNote, isNull);
      expect(h.estimator.lastSuggestPhoto, isNull);
    });

    testWidgets('a photo can be removed', (t) async {
      h.photos.cameraBytes = Uint8List.fromList([1]);
      await openIdeas(t);
      await t.tap(find.byKey(const Key('ideas-camera')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('ideas-photo-remove')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('ideas-photo')), findsNothing);
    });

    testWidgets('loading disables the button and shows progress', (t) async {
      h.estimator.suggestGate = Completer<void>();
      await openIdeas(t);
      await t.tap(find.byKey(const Key('ideas-suggest')));
      await t.pump();
      expect(find.byKey(const Key('ideas-loading')), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('ideas-suggest')))
            .onPressed,
        isNull,
      );
      h.estimator.suggestGate!.complete();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('ideas-loading')), findsNothing);
      expect(find.byKey(const Key('suggestion-0')), findsOneWidget);
    });

    testWidgets('no API key shows the same prompt as Analyze', (t) async {
      h.secure.values.clear();
      await openIdeas(t);
      await t.tap(find.byKey(const Key('ideas-suggest')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('settings-prompt')), findsOneWidget);
      expect(h.estimator.suggestCalls, 0);
      await t.tap(find.byKey(const Key('settings-prompt-open')));
      await t.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('an error shows the message and Retry runs it again', (
      t,
    ) async {
      h.estimator.suggestError = const EstimatorException(
        EstimatorError.network,
        'No connection, try again',
      );
      await openIdeas(t);
      await suggest(t);
      expect(find.text('No connection, try again'), findsOneWidget);
      expect(find.byKey(const Key('suggestion-0')), findsNothing);

      h.estimator.suggestError = null;
      await t.tap(find.byKey(const Key('ideas-retry')));
      await t.pumpAndSettle();
      expect(h.estimator.suggestCalls, 2);
      expect(find.byKey(const Key('suggestion-0')), findsOneWidget);
      expect(find.byKey(const Key('ideas-error')), findsNothing);
    });
  });

  group('results', () {
    testWidgets('three cards with name, why and macro chips', (t) async {
      await openIdeas(t);
      await suggest(t);
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(Key('suggestion-$i')), findsOneWidget);
      }
      expect(find.text('Chicken bowl'), findsOneWidget);
      expect(find.text('adds 35 g protein'), findsWidgets);
      expect(find.byKey(const Key('suggestion-macros-0')), findsOneWidget);
    });

    testWidgets('results survive a tab switch; a new Suggest replaces them', (
      t,
    ) async {
      await openIdeas(t);
      await suggest(t);
      await t.tap(find.byKey(const Key('tab-today')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('tab-ideas')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('suggestion-0')), findsOneWidget);
      expect(h.estimator.suggestCalls, 1);

      h.estimator.suggestResult = [idea('X'), idea('Y'), idea('Z')];
      await suggest(t);
      expect(find.text('Chicken bowl'), findsNothing);
      expect(find.text('X'), findsOneWidget);
    });

    testWidgets('nothing is saved or written to Health Connect', (t) async {
      await openIdeas(t);
      await suggest(t);
      expect(h.repo.added, isEmpty);
      expect(h.health.written, isEmpty);
    });
  });

  group('detail', () {
    Future<void> openDetail(WidgetTester t) async {
      await openIdeas(t);
      await suggest(t);
      await t.tap(find.byKey(const Key('suggestion-0')));
      await t.pumpAndSettle();
    }

    testWidgets('ingredients, steps, macros and a pinned Log it', (t) async {
      await openDetail(t);
      expect(find.text('150 g chicken breast'), findsOneWidget);
      expect(find.text('Grill the chicken'), findsOneWidget);
      expect(find.byKey(const Key('suggestion-log-it')), findsOneWidget);
    });

    testWidgets('a menu pick without steps hides the steps section', (t) async {
      h.estimator.suggestResult = [
        idea('Pasta', steps: []),
        idea('B'),
        idea('C'),
      ];
      await openDetail(t);
      expect(find.byKey(const Key('detail-steps')), findsNothing);
    });

    testWidgets('Log it opens the composer prefilled and editable', (t) async {
      await openDetail(t);
      await t.tap(find.byKey(const Key('suggestion-log-it')));
      await t.pumpAndSettle();
      expect(find.byType(ComposerScreen), findsOneWidget);
      String text() => t
          .widget<TextField>(find.byKey(const Key('composer-field')))
          .controller!
          .text;
      expect(text(), 'Chicken bowl: 150 g chicken breast, 1 cup rice');
      await t.enterText(find.byKey(const Key('composer-field')), 'edited');
      await t.pump();
      expect(text(), 'edited');
      expect(
        t
            .widget<FilledButton>(find.byKey(const Key('composer-analyze')))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('the Log it bar clears the system nav bar', (t) async {
      await openDetail(t);
      t.view.padding = const FakeViewPadding(bottom: 48);
      t.view.viewPadding = const FakeViewPadding(bottom: 48);
      addTearDown(t.view.resetPadding);
      addTearDown(t.view.resetViewPadding);
      await t.pumpAndSettle();
      expect(
        t.getRect(find.byKey(const Key('suggestion-log-it'))).bottom,
        lessThanOrEqualTo(t.view.physicalSize.height - 48),
      );
    });
  });

  group('small screens and keyboard', () {
    for (final scale in [1.0, 1.5]) {
      testWidgets('Ideas with goals, results and detail at 320 dp x$scale', (
        t,
      ) async {
        t.view.physicalSize = const Size(320, 640);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearAllTestValues);
        await h.config.setMacroGoals(
          const MacroGoals(kcal: 2000, proteinG: 150, carbsG: 250, fatG: 70),
        );
        h.repo.meals.add(meal(id: 'a'));
        await openIdeas(t, phone: false);
        await t.scrollUntilVisible(
          find.byKey(const Key('ideas-suggest')),
          200,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await suggest(t);
        expect(t.takeException(), isNull);
        await t.scrollUntilVisible(
          find.byKey(const Key('suggestion-0')),
          200,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await t.tap(find.byKey(const Key('suggestion-0')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('the Suggest button can be reached with the keyboard up', (
      t,
    ) async {
      await openIdeas(t);
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.resetViewInsets);
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('ideas-suggest')));
      await t.pumpAndSettle();
      expect(
        t.getRect(find.byKey(const Key('ideas-suggest'))).bottom,
        lessThanOrEqualTo(t.view.physicalSize.height - 300),
      );
      expect(t.takeException(), isNull);
    });
  });
}
