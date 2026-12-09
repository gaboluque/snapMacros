import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/composer_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/screens/settings_screen.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

/// Android's gesture/3-button bar: the system reports a bottom padding that
/// pinned buttons must clear.
const _nav = 48.0;

void navBar(WidgetTester t) {
  t.view.padding = const FakeViewPadding(bottom: _nav);
  t.view.viewPadding = const FakeViewPadding(bottom: _nav);
  addTearDown(t.view.resetPadding);
  addTearDown(t.view.resetViewPadding);
}

void main() {
  late Harness h;
  setUp(() async {
    h = Harness();
    await h.init();
  });

  double bottomOf(WidgetTester t, String key) =>
      t.getRect(find.byKey(Key(key))).bottom;
  double screenH(WidgetTester t) => t.view.physicalSize.height;

  testWidgets('item sheet: Delete/Save clear the nav bar', (tester) async {
    await h.pumpConfirm(tester, meal());
    navBar(tester);
    await tester.tap(find.byKey(const Key('item-0')));
    await tester.pumpAndSettle();
    expect(
      bottomOf(tester, 'item-save-0'),
      lessThanOrEqualTo(screenH(tester) - _nav),
    );
    expect(
      bottomOf(tester, 'item-delete-0'),
      lessThanOrEqualTo(screenH(tester) - _nav),
    );
  });

  testWidgets('item sheet slides up instead of appearing at once', (
    tester,
  ) async {
    await h.pumpConfirm(tester, meal());
    await tester.tap(find.byKey(const Key('item-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final early = tester.getTopLeft(find.byType(BottomSheet)).dy;
    await tester.pumpAndSettle();
    final done = tester.getTopLeft(find.byType(BottomSheet)).dy;
    expect(early, greaterThan(done));
  });

  testWidgets('item sheet stays above the keyboard', (tester) async {
    await h.pumpConfirm(tester, meal());
    await tester.tap(find.byKey(const Key('item-0')));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Scrollable: bring Save into view above the keyboard.
    await tester.ensureVisible(find.byKey(const Key('item-save-0')));
    await tester.pumpAndSettle();
    expect(
      bottomOf(tester, 'item-save-0'),
      lessThanOrEqualTo(screenH(tester) - 300),
    );
  });

  testWidgets('Edit meal: Save bar clears the nav bar', (tester) async {
    await h.pumpConfirm(tester, meal(), editing: true);
    navBar(tester);
    await tester.pumpAndSettle();
    expect(
      bottomOf(tester, 'save-button'),
      lessThanOrEqualTo(screenH(tester) - _nav),
    );
  });

  testWidgets('Composer: Analyze clears the nav bar', (tester) async {
    await h.pump(tester, const ComposerScreen());
    navBar(tester);
    await tester.pumpAndSettle();
    expect(
      bottomOf(tester, 'composer-analyze'),
      lessThanOrEqualTo(screenH(tester) - _nav),
    );
  });

  testWidgets('Add food: Save clears the nav bar', (tester) async {
    await h.pump(tester, const HomeScreen());
    await tester.tap(find.byKey(const Key('tab-foods')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-add')));
    await tester.pumpAndSettle();
    navBar(tester);
    await tester.pumpAndSettle();
    expect(
      bottomOf(tester, 'food-save'),
      lessThanOrEqualTo(screenH(tester) - _nav),
    );
  });

  testWidgets('Settings: last control clears the nav bar', (tester) async {
    tester.view.physicalSize = const Size(412, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await h.pump(tester, const SettingsScreen());
    navBar(tester);
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    expect(
      bottomOf(tester, 'goal-save'),
      lessThanOrEqualTo(screenH(tester) - _nav),
    );
  });
}
