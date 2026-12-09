import 'package:shared_preferences/shared_preferences.dart';

import '../models/meal.dart';

// STUB for the red tests: the build task replaces every body. The signatures
// below are the contract the tests compile against.

/// One remembered food. Macros are for ONE portion of [unitLabel].
class FoodEntry {
  const FoodEntry({
    required this.name,
    required this.unitLabel,
    required this.gramsPerPortion,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.lastUsed,
    this.corrected = false,
  });

  /// Normalised key (trimmed, lowercase); also what the user edits.
  final String name;
  final String unitLabel;
  final double gramsPerPortion;
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final bool corrected;
  final DateTime lastUsed;
}

class FoodStore {
  FoodStore({required this.prefs, DateTime Function()? now, this.cap = 200})
    : now = now ?? DateTime.now;

  final SharedPreferences prefs;
  final DateTime Function() now;
  final int cap;

  /// Lowercase, trimmed, inner whitespace collapsed.
  static String keyFor(String name) => name;

  /// Most recently used first.
  Future<List<FoodEntry>> list() async => const [];

  /// Upserts per-portion values of [items]; never overwrites a corrected entry
  /// (only its lastUsed moves). Evicts least recently used non-corrected
  /// entries beyond [cap].
  Future<void> upsertItems(List<MealItem> items) async {}

  /// The My foods edit: replaces the entry stored under [key] (rename allowed)
  /// and marks it corrected.
  Future<void> update(String key, FoodEntry edited) async {}

  Future<void> delete(String key) async {}

  /// Prompt selection: all corrected entries plus the most recently used
  /// others, [max] in total.
  Future<List<FoodEntry>> promptFoods({int max = 40}) async => const [];
}
