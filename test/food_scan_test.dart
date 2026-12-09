import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/my_foods_screen.dart';
import 'package:snap_macros/services/macro_estimator.dart';

import 'support/fakes.dart' show food;
import 'support/harness.dart';

void main() {
  late Harness h;
  final label = Uint8List.fromList([9, 8, 7]);
  const oatBar = LabelFood(
    name: 'Oat bar',
    servingGrams: 30,
    kcal: 120,
    proteinG: 3,
    carbsG: 20.5,
    fatG: 4,
  );

  setUp(() async {
    h = Harness();
    await h.init();
    h.estimator.labelResult = oatBar;
    h.photos.cameraBytes = label;
    h.photos.galleryBytes = label;
  });

  Future<void> openEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await h.pump(tester, const Scaffold(body: MyFoodsScreen()));
    await tester.tap(find.byKey(const Key('food-add')));
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester t, String key) =>
      t.widget<TextField>(find.byKey(Key(key))).controller!.text;

  Future<void> type(WidgetTester t, String key, String text) async {
    await t.enterText(find.byKey(Key(key)), text);
    await t.pumpAndSettle();
  }

  void expectPrefilled(WidgetTester t) {
    expect(fieldText(t, 'food-name'), 'Oat bar');
    expect(fieldText(t, 'food-grams'), '30');
    expect(fieldText(t, 'food-kcal'), '120');
    expect(fieldText(t, 'food-protein'), '3');
    expect(fieldText(t, 'food-carbs'), '20.5');
    expect(fieldText(t, 'food-fat'), '4');
  }

  testWidgets('the add editor offers both scan buttons', (tester) async {
    await openEditor(tester);
    expect(find.byKey(const Key('food-scan-camera')), findsOneWidget);
    expect(find.byKey(const Key('food-scan-gallery')), findsOneWidget);
  });

  testWidgets('the edit editor of an existing food has no scan buttons', (
    tester,
  ) async {
    h.foods.entries.add(food());
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await h.pump(tester, const Scaffold(body: MyFoodsScreen()));
    await tester.tap(find.byKey(const Key('food-rice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-scan-camera')), findsNothing);
  });

  testWidgets('camera scan prefills the fields and does not save', (
    tester,
  ) async {
    await openEditor(tester);
    await tester.tap(find.byKey(const Key('food-scan-camera')));
    await tester.pumpAndSettle();

    expectPrefilled(tester);
    expect(h.photos.cameraCalls, 1);
    expect(h.estimator.lastLabelPhoto, label);
    expect(h.estimator.labelCalls, 1);
    expect(h.foods.entries, isEmpty);
    expect(find.byKey(const Key('food-scan-error')), findsNothing);
  });

  testWidgets('gallery scan prefills the fields', (tester) async {
    await openEditor(tester);
    await tester.tap(find.byKey(const Key('food-scan-gallery')));
    await tester.pumpAndSettle();

    expectPrefilled(tester);
    expect(h.photos.galleryCalls, 1);
    expect(h.foods.entries, isEmpty);
  });

  testWidgets('prefilled values can be edited, then Save stores them', (
    tester,
  ) async {
    await openEditor(tester);
    await tester.tap(find.byKey(const Key('food-scan-gallery')));
    await tester.pumpAndSettle();
    await type(tester, 'food-kcal', '125');
    await tester.tap(find.byKey(const Key('food-save')));
    await tester.pumpAndSettle();

    final e = h.foods.entries.single;
    expect(e.name, 'oat bar');
    expect(e.gramsPerPortion, 30);
    expect(e.kcal, 125);
    expect(e.corrected, true);
  });

  testWidgets('shows a loading state while Claude reads the label', (
    tester,
  ) async {
    final gate = h.estimator.labelGate = Completer<void>();
    await openEditor(tester);
    await tester.tap(find.byKey(const Key('food-scan-camera')));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('food-scan-loading')), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-scan-loading')), findsNothing);
    expectPrefilled(tester);
  });

  testWidgets('a cancelled picker does nothing', (tester) async {
    h.photos.cameraBytes = null;
    await openEditor(tester);
    await tester.tap(find.byKey(const Key('food-scan-camera')));
    await tester.pumpAndSettle();

    expect(h.estimator.labelCalls, 0);
    expect(fieldText(tester, 'food-name'), '');
    expect(find.byKey(const Key('food-scan-loading')), findsNothing);
  });

  testWidgets('an unreadable label shows an error and keeps fields editable', (
    tester,
  ) async {
    h.estimator.error = const EstimatorException(
      EstimatorError.badResponse,
      "Couldn't read that label, try another photo",
    );
    await openEditor(tester);
    await type(tester, 'food-name', 'Typed name');
    await tester.tap(find.byKey(const Key('food-scan-camera')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('food-scan-error'))).data,
      "Couldn't read that label, try another photo",
    );
    expect(fieldText(tester, 'food-name'), 'Typed name');
    expect(find.byKey(const Key('food-scan-loading')), findsNothing);

    await type(tester, 'food-grams', '50');
    await type(tester, 'food-kcal', '200');
    await type(tester, 'food-protein', '1');
    await type(tester, 'food-carbs', '2');
    await type(tester, 'food-fat', '3');
    await tester.tap(find.byKey(const Key('food-save')));
    await tester.pumpAndSettle();
    expect(h.foods.entries.single.name, 'typed name');
  });

  testWidgets('a later successful scan clears the earlier error', (
    tester,
  ) async {
    h.estimator.error = const EstimatorException(
      EstimatorError.network,
      'No connection, try again',
    );
    await openEditor(tester);
    await tester.tap(find.byKey(const Key('food-scan-camera')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-scan-error')), findsOneWidget);

    h.estimator.error = null;
    await tester.tap(find.byKey(const Key('food-scan-camera')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-scan-error')), findsNothing);
    expectPrefilled(tester);
  });
}
