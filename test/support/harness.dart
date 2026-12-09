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

import 'fakes.dart';

class Harness {
  final health = FakeHealthWriter();
  final repo = FakeMealRepository();
  FakeEstimator estimator = FakeEstimator();
  final photos = FakePhotoSource();
  final secure = FakeSecureStore();
  late AppConfig config;

  /// [apiKey] null means no key is configured anywhere.
  Future<void> init({String? apiKey = 'test-key'}) async {
    SharedPreferences.setMockInitialValues({});
    if (apiKey != null) secure.values[apiKeyStorageKey] = apiKey;
    config = AppConfig(
      secure: secure,
      prefs: await SharedPreferences.getInstance(),
      dartDefineApiKey: '',
    );
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(config),
          healthWriterProvider.overrideWithValue(health),
          mealRepositoryProvider.overrideWithValue(repo),
          macroEstimatorProvider.overrideWithValue(estimator),
          photoSourceProvider.overrideWithValue(photos),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Home first, then the confirm screen pushed on top, as the capture flow does.
  Future<void> pumpConfirm(WidgetTester tester, Meal draft) async {
    // The confirm screen is laid out for a real phone, not the 800x600 default,
    // and tall enough that the first items and their controls sit above the
    // sticky Save bar.
    tester.view.physicalSize = const Size(412, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, const HomeScreen());
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => ConfirmScreen(draft: draft, photo: Uint8List(4)),
      ),
    );
    await tester.pumpAndSettle();
  }
}

String textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;
