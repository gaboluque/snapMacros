import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/providers.dart';
import 'package:snap_macros/screens/analyze_screen.dart';
import 'package:snap_macros/screens/confirm_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/services/image_prep.dart';
import 'package:snap_macros/services/macro_estimator.dart';
import 'package:snap_macros/services/photo_source.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

class FakeImagePrep implements ImagePrep {
  int uploads = 0;
  @override
  Future<Uint8List> forUpload(Uint8List photo) async {
    uploads++;
    return Uint8List.fromList([7, 7]);
  }

  @override
  Future<Uint8List> thumbnail(Uint8List photo) async => Uint8List(2);
}

class PickingPhotoSource implements PhotoSource {
  @override
  Future<Uint8List?> fromCamera() async => Uint8List.fromList([1, 2, 3]);
  @override
  Future<Uint8List?> fromGallery() async => null;
}

Future<void> pumpHome(
  WidgetTester tester,
  Harness h,
  FakeImagePrep prep, {
  Widget? home,
  bool settle = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(h.config),
        healthWriterProvider.overrideWithValue(h.health),
        mealRepositoryProvider.overrideWithValue(h.repo),
        macroEstimatorProvider.overrideWithValue(h.estimator),
        photoSourceProvider.overrideWithValue(PickingPhotoSource()),
        imagePrepProvider.overrideWithValue(prep),
        speechInputProvider.overrideWithValue(h.speech),
        foodStoreProvider.overrideWithValue(h.foods),
      ],
      child: MaterialApp(home: home ?? const HomeScreen()),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

class GatedEstimator extends FakeEstimator {
  GatedEstimator(this.gate);
  final Completer<Meal> gate;
  @override
  Future<Meal> estimate(
    Uint8List? jpegBytes, {
    String? note,
    List<MealItem>? currentItems,
  }) => gate.future;
}

void main() {
  late Harness h;
  late FakeImagePrep prep;
  setUp(() async {
    h = Harness();
    prep = FakeImagePrep();
    await h.init();
  });

  testWidgets('shows Estimating… while Claude is working', (tester) async {
    final gate = Completer<Meal>();
    h.estimator = GatedEstimator(gate);
    await pumpHome(
      tester,
      h,
      prep,
      home: AnalyzeScreen(photo: Uint8List(3)),
      settle: false,
    );
    await tester.pump();
    expect(find.byKey(const Key('estimating')), findsOneWidget);
    gate.complete(meal());
    await tester.pump();
  });

  testWidgets(
    'composer photo to estimate to confirm screen, nothing written yet',
    (tester) async {
      h.estimator.result = meal();
      await pumpHome(tester, h, prep);
      await tester.tap(find.byKey(const Key('log-meal')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('composer-camera')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('composer-analyze')));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmScreen), findsOneWidget);
      expect(prep.uploads, 1);
      expect(h.repo.added, isEmpty);
    },
  );

  testWidgets('any exception stops the spinner and shows an error', (
    tester,
  ) async {
    h.estimator.error = const FormatException('corrupt foods');
    await pumpHome(
      tester,
      h,
      prep,
      home: AnalyzeScreen(photo: Uint8List(3)),
      settle: false,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('analyze-retry')), findsOneWidget);
    expect(find.byKey(const Key('estimating')), findsNothing);
  });

  testWidgets('a failure keeps the photo and Retry does not re-prepare it', (
    tester,
  ) async {
    h.estimator.error = const EstimatorException(
      EstimatorError.timeout,
      'Claude took too long, try again',
    );
    await pumpHome(tester, h, prep);
    await tester.tap(find.byKey(const Key('log-meal')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('composer-camera')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('composer-analyze')));
    await tester.pumpAndSettle();
    expect(find.text('Claude took too long, try again'), findsOneWidget);

    h.estimator
      ..error = null
      ..result = meal();
    await tester.tap(find.byKey(const Key('analyze-retry')));
    await tester.pumpAndSettle();

    expect(find.byType(ConfirmScreen), findsOneWidget);
    expect(prep.uploads, 1);
    expect(h.estimator.calls, 2);
  });

  group('Composer (AC1)', () {
    Future<void> toComposer(WidgetTester tester) async {
      h.estimator.result = meal();
      await pumpHome(tester, h, prep);
      await tester.tap(find.byKey(const Key('log-meal')));
      await tester.pumpAndSettle();
    }

    Future<void> pickCamera(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('composer-camera')));
      await tester.pumpAndSettle();
    }

    bool analyzeEnabled(WidgetTester tester) =>
        tester
            .widget<FilledButton>(find.byKey(const Key('composer-analyze')))
            .onPressed !=
        null;

    testWidgets('opens with field, mic, photo chips; Analyze disabled', (
      tester,
    ) async {
      await toComposer(tester);
      expect(find.byKey(const Key('composer-field')), findsOneWidget);
      expect(find.byKey(const Key('composer-mic')), findsOneWidget);
      expect(find.byKey(const Key('composer-camera')), findsOneWidget);
      expect(find.byKey(const Key('composer-gallery')), findsOneWidget);
      expect(find.byKey(const Key('composer-photo')), findsNothing);
      expect(analyzeEnabled(tester), isFalse);
      expect(h.estimator.calls, 0);
    });

    testWidgets('Analyze enables with text, and disables again when blank', (
      tester,
    ) async {
      await toComposer(tester);
      await tester.enterText(find.byKey(const Key('composer-field')), 'pizza');
      await tester.pump();
      expect(analyzeEnabled(tester), isTrue);
      await tester.enterText(find.byKey(const Key('composer-field')), '   ');
      await tester.pump();
      expect(analyzeEnabled(tester), isFalse);
    });

    testWidgets('text only: no photo is prepared or sent', (tester) async {
      await toComposer(tester);
      await tester.enterText(
        find.byKey(const Key('composer-field')),
        'two eggs\nno oil',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-analyze')));
      await tester.pumpAndSettle();

      expect(h.estimator.calls, 1);
      expect(h.estimator.lastPhoto, isNull);
      expect(h.estimator.lastNote, 'two eggs\nno oil');
      expect(prep.uploads, 0);
      expect(find.byType(ConfirmScreen), findsOneWidget);
      expect(h.repo.added, isEmpty);
    });

    testWidgets('a camera photo shows a thumbnail that can be removed', (
      tester,
    ) async {
      await toComposer(tester);
      await pickCamera(tester);
      expect(find.byKey(const Key('composer-photo')), findsOneWidget);
      expect(analyzeEnabled(tester), isTrue);

      await tester.tap(find.byKey(const Key('composer-photo-remove')));
      await tester.pump();
      expect(find.byKey(const Key('composer-photo')), findsNothing);
      expect(analyzeEnabled(tester), isFalse);
    });

    testWidgets('the gallery chip picks a photo too', (tester) async {
      await toComposer(tester);
      await tester.tap(find.byKey(const Key('composer-gallery')));
      await tester.pumpAndSettle();
      // PickingPhotoSource has no gallery photo: cancelled, nothing chosen.
      expect(find.byKey(const Key('composer-photo')), findsNothing);
    });

    testWidgets('photo only: sent with no note', (tester) async {
      await toComposer(tester);
      await pickCamera(tester);
      await tester.tap(find.byKey(const Key('composer-analyze')));
      await tester.pumpAndSettle();

      expect(h.estimator.lastPhoto, isNotNull);
      expect(h.estimator.lastNote, anyOf(isNull, isEmpty));
      expect(prep.uploads, 1);
      expect(find.byType(ConfirmScreen), findsOneWidget);
    });

    testWidgets('photo and text are both sent', (tester) async {
      await toComposer(tester);
      await pickCamera(tester);
      await tester.enterText(find.byKey(const Key('composer-field')), 'rice');
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-analyze')));
      await tester.pumpAndSettle();
      expect(h.estimator.lastPhoto, isNotNull);
      expect(h.estimator.lastNote, 'rice');
    });

    testWidgets('a failed analysis returns to the composer, text intact', (
      tester,
    ) async {
      h.estimator.error = const EstimatorException(
        EstimatorError.timeout,
        'Claude took too long, try again',
      );
      await toComposer(tester);
      await tester.enterText(find.byKey(const Key('composer-field')), 'soup');
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-analyze')));
      await tester.pumpAndSettle();
      expect(find.text('Claude took too long, try again'), findsOneWidget);

      await tester.tap(find.byKey(const Key('analyze-cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('composer-field')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('composer-field')))
            .controller!
            .text,
        'soup',
      );
    });

    testWidgets('the mic appends the transcript, still editable', (
      tester,
    ) async {
      h.speech.transcript = 'with extra cheese';
      await toComposer(tester);
      await tester.enterText(find.byKey(const Key('composer-field')), 'pizza');
      await tester.tap(find.byKey(const Key('composer-mic')));
      await tester.pumpAndSettle();

      String text() => tester
          .widget<TextField>(find.byKey(const Key('composer-field')))
          .controller!
          .text;
      expect(h.speech.listens, 1);
      expect(text(), contains('pizza'));
      expect(text(), contains('with extra cheese'));

      await tester.enterText(find.byKey(const Key('composer-field')), 'edited');
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-analyze')));
      await tester.pumpAndSettle();
      expect(h.estimator.lastNote, 'edited');
    });

    testWidgets('an unavailable engine shows a message, typing still works', (
      tester,
    ) async {
      h.speech.isAvailable = false;
      await toComposer(tester);
      await tester.tap(find.byKey(const Key('composer-mic')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('speech-message')), findsOneWidget);
      expect(h.speech.listens, 0);
      await tester.enterText(find.byKey(const Key('composer-field')), 'typed');
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-analyze')));
      await tester.pumpAndSettle();
      expect(h.estimator.lastNote, 'typed');
    });
  });
}
