import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/screens/my_foods_screen.dart';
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

  testWidgets('My foods opens the stored foods list', (tester) async {
    await h.init();
    await h.pump(tester, const SettingsScreen());
    await tester.ensureVisible(find.byKey(const Key('my-foods-tile')));
    expect(find.text('My foods'), findsOneWidget);

    await tester.tap(find.byKey(const Key('my-foods-tile')));
    await tester.pumpAndSettle();
    expect(find.byType(MyFoodsScreen), findsOneWidget);
  });
}
