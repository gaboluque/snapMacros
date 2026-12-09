import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/screens/home_screen.dart';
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
    testWidgets('camera is blocked with a prompt to Settings', (tester) async {
      await h.init(apiKey: null);
      await h.pump(tester, const HomeScreen());

      await tester.tap(find.byKey(const Key('capture-camera')));
      await tester.pumpAndSettle();

      expect(h.photos.cameraCalls, 0);
      expect(find.byKey(const Key('settings-prompt')), findsOneWidget);
    });

    testWidgets('gallery is blocked and the prompt opens Settings', (
      tester,
    ) async {
      await h.init(apiKey: null);
      await h.pump(tester, const HomeScreen());

      await tester.tap(find.byKey(const Key('capture-gallery')));
      await tester.pumpAndSettle();
      expect(h.photos.galleryCalls, 0);

      await tester.tap(find.byKey(const Key('settings-prompt-open')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    });

    testWidgets('with a key the camera opens', (tester) async {
      await h.init();
      await h.pump(tester, const HomeScreen());
      await tester.tap(find.byKey(const Key('capture-camera')));
      await tester.pumpAndSettle();
      expect(h.photos.cameraCalls, 1);
      expect(find.byKey(const Key('settings-prompt')), findsNothing);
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

    testWidgets('a failed delete keeps the meal and shows an error', (
      tester,
    ) async {
      await h.init();
      h.repo
        ..meals.add(meal(id: 'a', synced: true))
        ..deleteFails = true;
      await h.pump(tester, const HomeScreen());

      await tester.tap(find.byKey(const Key('delete-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('meal-a')), findsOneWidget);
      expect(find.textContaining('Kept'), findsOneWidget);
    });
  });
}
