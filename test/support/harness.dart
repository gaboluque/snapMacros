import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snap_macros/providers.dart';
import 'package:snap_macros/screens/confirm_screen.dart';
import 'package:snap_macros/screens/home_screen.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snap_macros/services/app_config.dart';
import 'package:snap_macros/services/speech_input.dart';

import 'fakes.dart';

/// Synthetic speech engine. Each [listen] is one session that stays open
/// until the test ends it; [transcript] (if set) is delivered as a final
/// result at the start. Drive a session with [say], [endSession], [fail].
class FakeSpeechInput implements SpeechInput {
  bool isAvailable = true;
  String? transcript;
  int listens = 0;
  int stops = 0;
  StreamController<SpeechEvent>? current;

  @override
  Future<bool> available() async => isAvailable;
  @override
  Stream<SpeechEvent> listen() {
    listens++;
    final c = StreamController<SpeechEvent>();
    current = c;
    final t = transcript;
    if (t != null) {
      transcript = null;
      Future.microtask(() => c.add(SpeechEvent(t, isFinal: true)));
    }
    return c.stream;
  }

  void say(String words, {bool isFinal = false}) =>
      current!.add(SpeechEvent(words, isFinal: isFinal));

  /// Android closing the session (silence or time limit).
  void endSession() => current!.close();

  void fail({bool benign = true}) {
    current!.addError(SpeechFailure(benign: benign));
    current!.close();
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

class Harness {
  final speech = FakeSpeechInput();
  final health = FakeHealthWriter();
  final repo = FakeMealRepository();
  FakeEstimator estimator = FakeEstimator();
  final photos = FakePhotoSource();
  final secure = FakeSecureStore();
  final foods = FakeFoodStore();
  late AppConfig config;

  /// [apiKey] null means no key is configured anywhere.
  Future<void> init({
    String? apiKey = 'test-key',
    bool privacyAccepted = true,
    bool firstRunDismissed = true,
  }) async {
    if (apiKey == null) secure.values.remove(apiKeyStorageKey);
    SharedPreferences.setMockInitialValues({
      if (privacyAccepted) 'privacy_accepted': true,
      if (firstRunDismissed) 'first_run_dismissed': true,
    });
    if (apiKey != null) secure.values[apiKeyStorageKey] = apiKey;
    config = AppConfig(
      secure: secure,
      prefs: await SharedPreferences.getInstance(),
      dartDefineApiKey: '',
    );
  }

  /// [home] is wrapped in a MaterialApp, unless [wrap] is false (pass the
  /// real SnapMacrosApp, which has its own).
  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    bool wrap = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(config),
          healthWriterProvider.overrideWithValue(health),
          mealRepositoryProvider.overrideWithValue(repo),
          macroEstimatorProvider.overrideWithValue(estimator),
          photoSourceProvider.overrideWithValue(photos),
          imagePrepProvider.overrideWithValue(PassthroughImagePrep()),
          foodStoreProvider.overrideWithValue(foods),
          speechInputProvider.overrideWithValue(speech),
        ],
        child: wrap ? MaterialApp(home: home) : home,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Home first, then the confirm screen pushed on top, as the capture flow does.
  Future<void> pumpConfirm(
    WidgetTester tester,
    Meal draft, {
    double height = 1100,
    Uint8List? photo,
    bool noPhoto = false,
    bool editing = false,
  }) async {
    // The confirm screen is laid out for a real phone, not the 800x600 default,
    // and tall enough that the first items and their controls sit above the
    // sticky Save bar.
    tester.view.physicalSize = Size(412, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, const HomeScreen());
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => ConfirmScreen(
          draft: draft,
          photo: noPhoto ? null : (photo ?? Uint8List(4)),
          editing: editing,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

String textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;
