import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/app_config.dart';
import 'services/food_store.dart';
import 'services/health_writer.dart';
import 'services/image_prep.dart';
import 'services/macro_estimator.dart';
import 'services/meal_repository.dart';
import 'services/photo_source.dart';
import 'services/speech_input.dart';

// The async-built services are created in main() and injected through
// ProviderScope overrides; tests override them with fakes.
final appConfigProvider = Provider<AppConfig>(
  (ref) => throw UnimplementedError('appConfigProvider'),
);
final healthWriterProvider = Provider<HealthWriter>(
  (ref) => throw UnimplementedError('healthWriterProvider'),
);
final mealRepositoryProvider = Provider<MealRepository>(
  (ref) => throw UnimplementedError('mealRepositoryProvider'),
);
final macroEstimatorProvider = Provider<MacroEstimator>(
  (ref) => throw UnimplementedError('macroEstimatorProvider'),
);
final photoSourceProvider = Provider<PhotoSource>(
  (ref) => throw UnimplementedError('photoSourceProvider'),
);
final imagePrepProvider = Provider<ImagePrep>(
  (ref) => const CompressImagePrep(),
);
final speechInputProvider = Provider<SpeechInput>(
  (ref) => throw UnimplementedError('speechInputProvider'),
);
final foodStoreProvider = Provider<FoodStore>(
  (ref) => throw UnimplementedError('foodStoreProvider'),
);
