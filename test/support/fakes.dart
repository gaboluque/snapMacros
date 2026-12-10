import 'dart:async';
import 'dart:typed_data';

import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/models/suggestion.dart';
import 'package:snap_macros/services/app_config.dart';
import 'package:snap_macros/services/food_store.dart';
import 'package:snap_macros/services/health_writer.dart';
import 'package:snap_macros/services/image_prep.dart';
import 'package:snap_macros/services/macro_estimator.dart';
import 'package:snap_macros/services/meal_repository.dart';
import 'package:snap_macros/services/photo_source.dart';

// All values are synthetic.
MealItem rice({double quantity = 1}) => MealItem(
  food: 'Rice',
  quantity: quantity,
  unitLabel: 'bowl',
  grams: 150 * quantity,
  kcal: 200 * quantity,
  proteinG: 4 * quantity,
  carbsG: 44 * quantity,
  fatG: 0.5 * quantity,
  fiberG: 1 * quantity,
);

MealItem chicken({double quantity = 1}) => MealItem(
  food: 'Chicken',
  quantity: quantity,
  unitLabel: 'piece',
  grams: 100 * quantity,
  kcal: 165 * quantity,
  proteinG: 31 * quantity,
  carbsG: 0,
  fatG: 3.6 * quantity,
  sugarG: 0.5 * quantity,
);

Meal meal({
  String id = 'meal-1',
  Confidence confidence = Confidence.high,
  List<MealItem>? items,
  DateTime? time,
  bool synced = false,
  int version = 0,
  String? thumbnailPath,
}) => Meal(
  id: id,
  name: 'Chicken and rice',
  confidence: confidence,
  assumptions: 'Assumed 1 tsp oil',
  type: MealType.lunch,
  time: time ?? DateTime.now(),
  items: items ?? [rice(), chicken()],
  synced: synced,
  version: version,
  thumbnailPath: thumbnailPath,
);

class FakeHealthWriter implements HealthWriter {
  bool writeResult = true;
  bool deleteResult = true;
  HealthStatus statusResult = HealthStatus.ready;
  final written = <Meal>[];
  final deleted = <String>[];
  int fixCalls = 0;

  /// Runs before each write: lets a test look at storage mid-operation.
  Future<void> Function(Meal)? onWrite;
  Object? writeError;
  Duration writeDelay = Duration.zero;
  int _active = 0;
  int maxConcurrentWrites = 0;

  @override
  Future<HealthStatus> status() async => statusResult;
  @override
  Future<void> fix() async => fixCalls++;
  @override
  Future<bool> write(Meal meal) async {
    written.add(meal);
    _active++;
    if (_active > maxConcurrentWrites) maxConcurrentWrites = _active;
    try {
      await onWrite?.call(meal);
      if (writeDelay > Duration.zero) await Future<void>.delayed(writeDelay);
      if (writeError != null) throw writeError!;
      return writeResult;
    } finally {
      _active--;
    }
  }

  @override
  Future<bool> deleteByClientRecordId(String clientRecordId) async {
    deleted.add(clientRecordId);
    return deleteResult;
  }
}

class FakeMealRepository implements MealRepository {
  final meals = <Meal>[];
  final added = <Meal>[];
  final updated = <Meal>[];
  final retried = <String>[];
  bool deleteFails = false;
  bool nextAddSynced = true;

  @override
  Future<Meal> add(Meal meal, {Uint8List? thumbnailJpeg}) async {
    final saved = meal.copyWith(synced: nextAddSynced);
    added.add(saved);
    meals.add(saved);
    return saved;
  }

  @override
  Future<List<Meal>> list() async => List.of(meals);
  @override
  Future<List<Meal>> forDay(DateTime day) async => List.of(meals);
  @override
  Future<Meal> update(Meal meal) async {
    updated.add(meal);
    return meal;
  }

  @override
  Future<void> delete(String id, {bool localOnly = false}) async {
    if (deleteFails && !localOnly) throw DeleteFailedException(id);
    meals.removeWhere((m) => m.id == id);
  }

  @override
  Future<Meal?> retrySync(String id) async {
    retried.add(id);
    return meals.where((m) => m.id == id).firstOrNull;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeEstimator implements MacroEstimator {
  Meal? result;
  Object? error;
  String? lastNote;
  Uint8List? lastPhoto;
  List<MealItem>? lastItems;
  int calls = 0;

  LabelFood? labelResult;
  Uint8List? lastLabelPhoto;
  int labelCalls = 0;

  /// When set, extractLabel waits for it: lets a test see the loading state.
  Completer<void>? labelGate;

  FoodEstimate? foodResult;
  Uint8List? lastFoodPhoto;
  int foodCalls = 0;
  Completer<void>? foodGate;

  @override
  Future<FoodEstimate> estimateFood(Uint8List jpegBytes) async {
    foodCalls++;
    lastFoodPhoto = jpegBytes;
    await foodGate?.future;
    if (error != null) throw error!;
    return foodResult!;
  }

  @override
  Future<LabelFood> extractLabel(Uint8List jpegBytes) async {
    labelCalls++;
    lastLabelPhoto = jpegBytes;
    await labelGate?.future;
    if (error != null) throw error!;
    return labelResult!;
  }

  @override
  Future<Meal> estimate(
    Uint8List? jpegBytes, {
    String? note,
    List<MealItem>? currentItems,
  }) async {
    calls++;
    lastPhoto = jpegBytes;
    lastNote = note;
    lastItems = currentItems;
    if (error != null) throw error!;
    return result!;
  }

  List<Suggestion>? suggestResult;
  Object? suggestError;
  int suggestCalls = 0;
  MacroGoals? lastGoals;
  MacroTotals? lastTotals;
  List<Meal>? lastTodaysMeals;
  String? lastSuggestNote;
  Uint8List? lastSuggestPhoto;

  /// When set, suggest waits for it: lets a test see the loading state.
  Completer<void>? suggestGate;

  @override
  Future<List<Suggestion>> suggest({
    required MacroGoals goals,
    required MacroTotals totals,
    required List<Meal> todaysMeals,
    String? note,
    Uint8List? jpegBytes,
  }) async {
    suggestCalls++;
    lastGoals = goals;
    lastTotals = totals;
    lastTodaysMeals = todaysMeals;
    lastSuggestNote = note;
    lastSuggestPhoto = jpegBytes;
    await suggestGate?.future;
    if (suggestError != null) throw suggestError!;
    return suggestResult!;
  }

  @override
  Future<void> testConnection() async {
    if (error != null) throw error!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePhotoSource implements PhotoSource {
  int cameraCalls = 0;
  int galleryCalls = 0;

  /// What the next pick yields; null means the user cancelled.
  Uint8List? cameraBytes;
  Uint8List? galleryBytes;
  @override
  Future<Uint8List?> fromCamera() async {
    cameraCalls++;
    return cameraBytes;
  }

  @override
  Future<Uint8List?> fromGallery() async {
    galleryCalls++;
    return galleryBytes;
  }
}

class FakeSecureStore implements SecureStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

FoodEntry food({
  String name = 'rice',
  String unit = 'bowl',
  double grams = 150,
  double kcal = 200,
  double protein = 4,
  double carbs = 44,
  double fat = 0.5,
  bool corrected = false,
  DateTime? lastUsed,
}) => FoodEntry(
  name: name,
  unitLabel: unit,
  gramsPerPortion: grams,
  kcal: kcal,
  proteinG: protein,
  carbsG: carbs,
  fatG: fat,
  corrected: corrected,
  lastUsed: lastUsed ?? DateTime(2026, 1, 1),
);

/// In-memory store. [promptFoods] returns every entry as is: the selection
/// rule is covered against the real FoodStore.
class FakeFoodStore implements FoodStore {
  final entries = <FoodEntry>[];
  final upserted = <List<MealItem>>[];
  Object? upsertError;

  @override
  Future<List<FoodEntry>> list() async => List.of(entries);

  @override
  Future<void> upsertItems(List<MealItem> items) async {
    if (upsertError != null) throw upsertError!;
    upserted.add(List.of(items));
  }

  @override
  Future<void> update(String key, FoodEntry edited) async {
    // Like the real store: drop the old key, then replace-or-add by new name.
    final old = entries.indexWhere((e) => e.name == key);
    if (old >= 0) entries.removeAt(old);
    final i = entries.indexWhere((e) => e.name == edited.name);
    final saved = FoodEntry(
      name: edited.name,
      unitLabel: edited.unitLabel,
      gramsPerPortion: edited.gramsPerPortion,
      kcal: edited.kcal,
      proteinG: edited.proteinG,
      carbsG: edited.carbsG,
      fatG: edited.fatG,
      lastUsed: edited.lastUsed,
      corrected: true,
    );
    if (i < 0) {
      entries.add(saved);
    } else {
      entries[i] = saved;
    }
  }

  @override
  Future<void> delete(String key) async =>
      entries.removeWhere((e) => e.name == key);

  @override
  Future<List<FoodEntry>> promptFoods({int max = 40}) async =>
      entries.take(max).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Returns the photo untouched; the real prep needs the native plugin.
class PassthroughImagePrep implements ImagePrep {
  @override
  Future<Uint8List> forUpload(Uint8List photo) async => photo;
  @override
  Future<Uint8List> thumbnail(Uint8List photo) async => photo;
}

Suggestion idea(
  String name, {
  List<String>? ingredients,
  List<String>? steps,
}) => Suggestion(
  name: name,
  why: 'adds 35 g protein',
  kcal: 520,
  proteinG: 35,
  carbsG: 40,
  fatG: 18,
  ingredients: ingredients ?? ['150 g chicken breast', '1 cup rice'],
  steps: steps ?? ['Grill the chicken', 'Serve on the rice'],
);

List<Suggestion> threeIdeas() => [
  idea('Chicken bowl'),
  idea('Tofu stir fry'),
  idea('Greek yogurt and berries'),
];
