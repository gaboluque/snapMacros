import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'providers.dart';
import 'screens/home_screen.dart';
import 'services/app_config.dart';
import 'services/food_store.dart';
import 'services/health_platform.dart';
import 'services/health_writer.dart';
import 'services/macro_estimator.dart';
import 'services/meal_repository.dart';
import 'services/photo_source.dart';
import 'services/secure_store.dart';
import 'services/speech_input.dart';
import 'screens/privacy_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final platform = PluginHealthPlatform();
  await platform.configure();
  final health = HealthConnectWriter(platform);

  final prefs = await SharedPreferences.getInstance();
  final docs = await getApplicationDocumentsDirectory();
  final config = AppConfig(secure: const KeystoreSecureStore(), prefs: prefs);

  final foods = FoodStore(prefs: prefs);
  final estimator = MacroEstimator(
    client: http.Client(),
    apiKey: config.apiKey,
    model: config.model,
    foods: foods,
  );

  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        healthWriterProvider.overrideWithValue(health),
        mealRepositoryProvider.overrideWithValue(
          MealRepository(
            prefs: prefs,
            thumbnailDir: Directory('${docs.path}/thumbnails'),
            health: health,
          ),
        ),
        macroEstimatorProvider.overrideWithValue(estimator),
        foodStoreProvider.overrideWithValue(foods),
        photoSourceProvider.overrideWithValue(ImagePickerPhotoSource()),
        speechInputProvider.overrideWithValue(DeviceSpeechInput()),
      ],
      child: const SnapMacrosApp(),
    ),
  );
}

class SnapMacrosApp extends StatelessWidget {
  const SnapMacrosApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Snap Macros',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    // Health Connect's privacy-policy link starts the app on '/privacy'
    // (MainActivity.getInitialRoute): Home underneath, Privacy on top.
    routes: {
      '/': (_) => const HomeScreen(),
      '/privacy': (_) => const PrivacyScreen(),
    },
  );
}
