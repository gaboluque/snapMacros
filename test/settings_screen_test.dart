import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/main.dart';
import 'package:snap_macros/screens/settings_screen.dart';
import 'package:snap_macros/services/app_config.dart';
import 'package:snap_macros/services/health_writer.dart';
import 'package:snap_macros/services/macro_estimator.dart';

import 'support/harness.dart';

void main() {
  late Harness h;
  setUp(() => h = Harness());

  testWidgets('the API key field is masked and Save stores it securely', (
    tester,
  ) async {
    await h.init(apiKey: null);
    await h.pump(tester, const SettingsScreen());

    final field = tester.widget<TextField>(
      find.byKey(const Key('api-key-field')),
    );
    expect(field.obscureText, true);

    await tester.enterText(
      find.byKey(const Key('api-key-field')),
      'synthetic-key',
    );
    await tester.tap(find.byKey(const Key('api-key-save')));
    await tester.pumpAndSettle();
    expect(h.secure.values[apiKeyStorageKey], 'synthetic-key');
  });

  testWidgets('choosing Haiku persists the model', (tester) async {
    await h.init();
    await h.pump(tester, const SettingsScreen());
    await tester.tap(find.byKey(const Key('model-claude-haiku-5-5')));
    await tester.pumpAndSettle();
    expect(await h.config.model(), haikuModel);
  });

  testWidgets('shows Health Connect status with a fix action', (tester) async {
    await h.init();
    h.health.statusResult = HealthStatus.permissionDenied;
    await h.pump(tester, const SettingsScreen());

    expect(find.byKey(const Key('hc-status')), findsOneWidget);
    await tester.tap(find.byKey(const Key('hc-fix-button')));
    await tester.pumpAndSettle();
    expect(h.health.fixCalls, 1);
  });

  testWidgets('test connection reports success', (tester) async {
    await h.init();
    await h.pump(tester, const SettingsScreen());
    await tester.tap(find.byKey(const Key('test-connection-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('test-connection-ok')), findsOneWidget);
  });

  testWidgets('test connection shows the estimator error', (tester) async {
    await h.init();
    h.estimator.error = const EstimatorException(
      EstimatorError.invalidKey,
      'API key invalid',
    );
    await h.pump(tester, const SettingsScreen());
    await tester.tap(find.byKey(const Key('test-connection-button')));
    await tester.pumpAndSettle();
    expect(find.text('API key invalid'), findsOneWidget);
  });
  group('daily calorie goal', () {
    testWidgets('saving a number stores the goal', (tester) async {
      await h.init();
      await h.pump(tester, const SettingsScreen());
      await tester.ensureVisible(find.byKey(const Key('goal-field')));
      await tester.enterText(find.byKey(const Key('goal-field')), '2100');
      await tester.tap(find.byKey(const Key('goal-save')));
      await tester.pumpAndSettle();
      expect(await h.config.dailyGoalKcal(), 2100);
    });

    testWidgets('shows the stored goal and clearing the field removes it', (
      tester,
    ) async {
      await h.init();
      await h.config.setDailyGoalKcal(1800);
      await h.pump(tester, const SettingsScreen());
      await tester.ensureVisible(find.byKey(const Key('goal-field')));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('goal-field')))
            .controller!
            .text,
        '1800',
      );

      await tester.enterText(find.byKey(const Key('goal-field')), '');
      await tester.tap(find.byKey(const Key('goal-save')));
      await tester.pumpAndSettle();
      expect(await h.config.dailyGoalKcal(), isNull);
    });
  });

  group('macro goals', () {
    Future<void> enter(WidgetTester t, String key, String v) async {
      await t.ensureVisible(find.byKey(Key(key)));
      await t.enterText(find.byKey(Key(key)), v);
    }

    Future<void> save(WidgetTester t) async {
      await t.ensureVisible(find.byKey(const Key('goal-save')));
      await t.tap(find.byKey(const Key('goal-save')));
      await t.pumpAndSettle();
    }

    testWidgets('four targets are saved together', (tester) async {
      await h.init();
      await h.pump(tester, const SettingsScreen());
      await enter(tester, 'goal-field', '2100');
      await enter(tester, 'goal-protein-field', '150');
      await enter(tester, 'goal-carbs-field', '240');
      await enter(tester, 'goal-fat-field', '70');
      await save(tester);
      final g = await h.config.macroGoals();
      expect([g.kcal, g.proteinG, g.carbsG, g.fatG], [2100, 150, 240, 70]);
    });

    testWidgets('stored targets are shown and a blank clears only that one', (
      tester,
    ) async {
      await h.init();
      await h.config.setMacroGoals(
        const MacroGoals(kcal: 2000, proteinG: 120, carbsG: 200, fatG: 60),
      );
      await h.pump(tester, const SettingsScreen());
      await tester.ensureVisible(find.byKey(const Key('goal-protein-field')));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('goal-protein-field')))
            .controller!
            .text,
        '120',
      );
      await enter(tester, 'goal-protein-field', '');
      await save(tester);
      final g = await h.config.macroGoals();
      expect(g.proteinG, isNull);
      expect(g.kcal, 2000);
      expect(g.fatG, 60);
    });

    for (final bad in ['0', '100000']) {
      testWidgets('"$bad" is refused with a message and nothing is saved', (
        tester,
      ) async {
        await h.init();
        await h.pump(tester, const SettingsScreen());
        await enter(tester, 'goal-field', '2000');
        await enter(tester, 'goal-fat-field', bad);
        await save(tester);
        expect(
          find.text('Goals are whole numbers from 1 to 99999'),
          findsOneWidget,
        );
        expect((await h.config.macroGoals()).kcal, isNull);
        expect((await h.config.macroGoals()).fatG, isNull);
      });
    }
  });

  testWidgets('My foods moved to a tab: no tile in Settings', (tester) async {
    await h.init();
    await h.pump(tester, const SettingsScreen());
    expect(find.byKey(const Key('my-foods-tile')), findsNothing);
    expect(find.text('Values Claude should reuse'), findsNothing);
  });

  group('settings polish (AC5)', () {
    testWidgets('models have friendly names with the id as a caption', (
      tester,
    ) async {
      await h.init();
      await h.pump(tester, const SettingsScreen());
      expect(find.text('Sonnet, most accurate'), findsOneWidget);
      expect(find.text('Haiku, faster and cheaper'), findsOneWidget);
      expect(find.text(defaultModel), findsOneWidget);
      expect(find.text(haikuModel), findsOneWidget);
    });

    testWidgets('API key and daily goal each live in one card', (tester) async {
      await h.init();
      await h.pump(tester, const SettingsScreen());
      for (final keys in [
        ['api-key-field', 'api-key-save', 'test-connection-button'],
        ['goal-field', 'goal-save'],
      ]) {
        final card = find.ancestor(
          of: find.byKey(Key(keys.first)),
          matching: find.byType(Card),
        );
        expect(card, findsWidgets);
        for (final k in keys.skip(1)) {
          await tester.ensureVisible(find.byKey(Key(k)));
          expect(
            find.descendant(of: card.first, matching: find.byKey(Key(k))),
            findsOneWidget,
            reason: k,
          );
        }
      }
    });

    testWidgets('Test connection is a quiet text button', (tester) async {
      await h.init();
      await h.pump(tester, const SettingsScreen());
      expect(
        find.descendant(
          of: find.byKey(const Key('test-connection-button')),
          matching: find.byType(Text),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget(find.byKey(const Key('test-connection-button'))),
        isA<TextButton>(),
      );
    });

    testWidgets('submitting the goal field saves it', (tester) async {
      await h.init();
      await h.pump(tester, const SettingsScreen());
      await tester.ensureVisible(find.byKey(const Key('goal-field')));
      await tester.enterText(find.byKey(const Key('goal-field')), '1900');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await h.config.dailyGoalKcal(), 1900);
    });

    testWidgets('Save with an empty field keeps the stored key', (
      tester,
    ) async {
      await h.init();
      await h.pump(tester, const SettingsScreen());
      await tester.tap(find.byKey(const Key('api-key-save')));
      await tester.pumpAndSettle();
      expect(h.secure.values[apiKeyStorageKey], 'test-key');
      expect(find.text('Enter a key first'), findsOneWidget);
    });

    testWidgets('the debug banner is off', (tester) async {
      await h.init();
      await h.pump(tester, const SnapMacrosApp());
      expect(
        tester
            .widget<MaterialApp>(
              find.descendant(
                of: find.byType(SnapMacrosApp),
                matching: find.byType(MaterialApp),
              ),
            )
            .debugShowCheckedModeBanner,
        isFalse,
      );
    });
  });
}
