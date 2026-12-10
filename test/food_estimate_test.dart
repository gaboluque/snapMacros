import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/screens/my_foods_screen.dart';
import 'package:snap_macros/services/macro_estimator.dart';

import 'support/fakes.dart' show food;
import 'support/harness.dart';

/// "Estimate from photo": a photo of the food itself, not of its label.
void main() {
  late Harness h;
  final photo = Uint8List.fromList([4, 5, 6]);
  const pizza = FoodEstimate(
    name: 'Pizza margherita',
    servingGrams: 120,
    unitLabel: 'slice',
    kcal: 250,
    proteinG: 11,
    carbsG: 30.5,
    fatG: 9,
  );

  setUp(() async {
    h = Harness();
    await h.init();
    h.estimator.foodResult = pizza;
    h.photos.cameraBytes = photo;
    h.photos.galleryBytes = photo;
  });

  Future<void> openEditor(
    WidgetTester t, {
    Size size = const Size(412, 900),
    double text = 1,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await h.pump(t, const Scaffold(body: MyFoodsScreen()));
    await t.tap(find.byKey(const Key('food-add')));
    await t.pumpAndSettle();
  }

  String fieldText(WidgetTester t, String key) =>
      t.widget<TextField>(find.byKey(Key(key))).controller!.text;

  testWidgets('both estimate buttons sit next to the label scan', (t) async {
    await openEditor(t);
    expect(find.byKey(const Key('food-estimate-camera')), findsOneWidget);
    expect(find.byKey(const Key('food-estimate-gallery')), findsOneWidget);
    expect(find.byKey(const Key('food-scan-camera')), findsOneWidget);
  });

  testWidgets('the edit editor has no estimate buttons', (t) async {
    t.view.physicalSize = const Size(412, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    h.foods.entries.add(food());
    await h.pump(t, const Scaffold(body: MyFoodsScreen()));
    await t.tap(find.byKey(const Key('food-rice')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('food-estimate-camera')), findsNothing);
  });

  testWidgets('camera estimate prefills, marks it estimated, saves nothing', (
    t,
  ) async {
    await openEditor(t);
    expect(find.byKey(const Key('food-estimated-note')), findsNothing);
    await t.tap(find.byKey(const Key('food-estimate-camera')));
    await t.pumpAndSettle();

    expect(fieldText(t, 'food-name'), 'Pizza margherita');
    expect(fieldText(t, 'food-grams'), '120');
    expect(fieldText(t, 'food-kcal'), '250');
    expect(fieldText(t, 'food-protein'), '11');
    expect(fieldText(t, 'food-carbs'), '30.5');
    expect(fieldText(t, 'food-fat'), '9');
    expect(find.byKey(const Key('food-estimated-note')), findsOneWidget);
    expect(find.textContaining('1 slice'), findsOneWidget);
    expect(h.estimator.lastFoodPhoto, photo);
    expect(h.estimator.labelCalls, 0);
    expect(h.foods.entries, isEmpty);
  });

  testWidgets('gallery estimate, edit, then Save keeps the unit', (t) async {
    await openEditor(t);
    await t.tap(find.byKey(const Key('food-estimate-gallery')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('food-kcal')), '240');
    await t.tap(find.byKey(const Key('food-save')));
    await t.pumpAndSettle();
    final e = h.foods.entries.single;
    expect(e.name, 'pizza margherita');
    expect(e.unitLabel, 'slice');
    expect(e.kcal, 240);
  });

  testWidgets('shows a loading state while Claude looks', (t) async {
    final gate = h.estimator.foodGate = Completer<void>();
    await openEditor(t);
    await t.tap(find.byKey(const Key('food-estimate-camera')));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('food-estimate-loading')), findsOneWidget);
    gate.complete();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('food-estimate-loading')), findsNothing);
  });

  testWidgets('not a food: a message, fields untouched', (t) async {
    h.estimator.error = const EstimatorException(
      EstimatorError.badResponse,
      "Couldn't recognise a food in that photo, try another",
    );
    await openEditor(t);
    await t.enterText(find.byKey(const Key('food-name')), 'mine');
    await t.tap(find.byKey(const Key('food-estimate-camera')));
    await t.pumpAndSettle();
    expect(
      t.widget<Text>(find.byKey(const Key('food-estimate-error'))).data,
      contains('recognise'),
    );
    expect(fieldText(t, 'food-name'), 'mine');
    expect(find.byKey(const Key('food-estimated-note')), findsNothing);
  });

  testWidgets('a network error shows its message and can be retried', (
    t,
  ) async {
    h.estimator.error = const EstimatorException(
      EstimatorError.network,
      'No connection, try again',
    );
    await openEditor(t);
    await t.tap(find.byKey(const Key('food-estimate-camera')));
    await t.pumpAndSettle();
    expect(find.text('No connection, try again'), findsOneWidget);
    h.estimator.error = null;
    await t.tap(find.byKey(const Key('food-estimate-camera')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('food-estimate-error')), findsNothing);
    expect(fieldText(t, 'food-name'), 'Pizza margherita');
  });

  testWidgets('no API key opens the key prompt, nothing is sent', (t) async {
    await h.init(apiKey: null);
    await openEditor(t);
    await t.tap(find.byKey(const Key('food-estimate-camera')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('settings-prompt')), findsOneWidget);
    expect(h.estimator.foodCalls, 0);
  });

  testWidgets('first use asks for privacy consent', (t) async {
    await h.init(privacyAccepted: false);
    await openEditor(t);
    await t.tap(find.byKey(const Key('food-estimate-camera')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('privacy-dialog')), findsOneWidget);
    expect(h.estimator.foodCalls, 0);
    await t.tap(find.byKey(const Key('privacy-accept')));
    await t.pumpAndSettle();
    expect(h.estimator.foodCalls, 1);
  });

  for (final text in [1.0, 1.5]) {
    testWidgets('layout at 320 dp, text x$text, with the result shown', (
      t,
    ) async {
      await openEditor(t, size: const Size(320, 640), text: text);
      await t.tap(find.byKey(const Key('food-estimate-camera')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      h.estimator.error = const EstimatorException(
        EstimatorError.network,
        'No connection, try again and check that your phone is online',
      );
      await t.tap(find.byKey(const Key('food-estimate-gallery')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
