import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/suggestion.dart';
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

/// Session-only Ideas results (never persisted).
class SuggestionsState {
  const SuggestionsState({this.results, this.loading = false, this.error});
  final List<Suggestion>? results;
  final bool loading;
  final String? error;
}

/// Holds the last Ideas request and its results for the session. A new
/// [suggest] clears the old results; nothing is persisted.
class SuggestionsController extends Notifier<SuggestionsState> {
  String? _note;
  Uint8List? _photo;

  @override
  SuggestionsState build() => const SuggestionsState();

  Future<void> suggest({String? note, Uint8List? photo}) {
    _note = note;
    _photo = photo;
    return _run();
  }

  Future<void> retry() => _run();

  Future<void> _run() async {
    state = const SuggestionsState(loading: true);
    try {
      final goals = await ref.read(appConfigProvider).macroGoals();
      final meals = await ref
          .read(mealRepositoryProvider)
          .forDay(DateTime.now());
      final source = _photo;
      Uint8List? jpeg;
      if (source != null) {
        try {
          jpeg = await ref.read(imagePrepProvider).forUpload(source);
        } on Exception catch (e) {
          developer.log('Photo preparation failed: ${e.runtimeType}');
          throw const EstimatorException(
            EstimatorError.badResponse,
            "Couldn't read that photo, try another",
          );
        }
      }
      final results = await ref
          .read(macroEstimatorProvider)
          .suggest(
            goals: goals,
            totals: MacroTotals.of(meals),
            todaysMeals: meals,
            note: _note,
            jpegBytes: jpeg,
          );
      state = SuggestionsState(results: results);
    } on EstimatorException catch (e) {
      state = SuggestionsState(error: e.message);
    } catch (e) {
      // Errors too (StateError, TypeError from storage): loading must never
      // stick and block Suggest for the session.
      developer.log('Suggest failed: ${e.runtimeType}');
      state = const SuggestionsState(error: 'Something went wrong, try again');
    }
  }
}

final suggestionsProvider =
    NotifierProvider<SuggestionsController, SuggestionsState>(
      SuggestionsController.new,
    );
