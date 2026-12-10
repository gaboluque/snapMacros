import 'dart:convert';
import 'dart:developer' as developer;

import 'package:shared_preferences/shared_preferences.dart';

import '../models/meal.dart';
import 'async_lock.dart';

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

  Map<String, Object?> toJson() => {
    'name': name,
    'unit': unitLabel,
    'grams': gramsPerPortion,
    'kcal': kcal,
    'protein': proteinG,
    'carbs': carbsG,
    'fat': fatG,
    'corrected': corrected,
    'lastUsed': lastUsed.toIso8601String(),
  };

  static FoodEntry fromJson(Map<String, Object?> m) => FoodEntry(
    name: m['name']! as String,
    unitLabel: m['unit']! as String,
    gramsPerPortion: (m['grams']! as num).toDouble(),
    kcal: (m['kcal']! as num).toDouble(),
    proteinG: (m['protein']! as num).toDouble(),
    carbsG: (m['carbs']! as num).toDouble(),
    fatG: (m['fat']! as num).toDouble(),
    corrected: m['corrected']! as bool,
    lastUsed: DateTime.parse(m['lastUsed']! as String),
  );

  FoodEntry copyWith({String? name, DateTime? lastUsed, bool? corrected}) =>
      FoodEntry(
        name: name ?? this.name,
        unitLabel: unitLabel,
        gramsPerPortion: gramsPerPortion,
        kcal: kcal,
        proteinG: proteinG,
        carbsG: carbsG,
        fatG: fatG,
        corrected: corrected ?? this.corrected,
        lastUsed: lastUsed ?? this.lastUsed,
      );
}

/// Foods Claude returned, remembered locally (one JSON string in prefs) so
/// verified per-portion values can be fed back into the estimate prompt.
class FoodStore {
  FoodStore({required this.prefs, DateTime Function()? now, this.cap = 200})
    : now = now ?? DateTime.now;

  static const _prefsKey = 'foods.v1';

  final SharedPreferences prefs;
  final DateTime Function() now;
  final int cap;

  /// Lowercase, trimmed, inner whitespace collapsed.
  static String keyFor(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  final _lock = AsyncLock();
  static const _backupKey = 'foods.v1.corrupt';

  /// Tolerant: one unreadable entry is skipped, an unreadable blob is backed
  /// up and read as empty, so remembered foods can never break logging.
  Map<String, FoodEntry> _read() {
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return {};
    final out = <String, FoodEntry>{};
    var skipped = 0;
    try {
      for (final m in jsonDecode(raw) as List<Object?>) {
        try {
          final e = FoodEntry.fromJson(m! as Map<String, Object?>);
          out[e.name] = e;
        } on Object catch (e) {
          skipped++;
          developer.log('Skipped an unreadable food: ${e.runtimeType}');
        }
      }
    } on Object catch (e) {
      developer.log('Foods blob unreadable: ${e.runtimeType}');
      prefs.setString(_backupKey, raw);
      prefs.remove(_prefsKey);
      return {};
    }
    if (skipped > 0) prefs.setString(_backupKey, raw);
    return out;
  }

  Future<void> _write(Map<String, FoodEntry> all) => prefs.setString(
    _prefsKey,
    jsonEncode(all.values.map((e) => e.toJson()).toList()),
  );

  static int _recentFirst(FoodEntry a, FoodEntry b) =>
      b.lastUsed.compareTo(a.lastUsed);

  /// Most recently used first.
  Future<List<FoodEntry>> list() async =>
      _read().values.toList()..sort(_recentFirst);

  /// Upserts per-portion values of [items]; never overwrites a corrected entry
  /// (only its lastUsed moves). Evicts least recently used non-corrected
  /// entries beyond [cap]; when every other entry is corrected, the least
  /// recently used corrected one goes. The entries just upserted stay.
  Future<void> upsertItems(List<MealItem> items) =>
      _lock.synchronized(() async => _upsertItems(items));

  Future<void> _upsertItems(List<MealItem> items) async {
    if (items.isEmpty) return;
    final all = _read();
    final touched = <String>{};
    for (final item in items) {
      final key = keyFor(item.food);
      if (key.isEmpty || item.quantity <= 0) continue;
      final existing = all[key];
      final stamp = now();
      touched.add(key);
      if (existing != null && existing.corrected) {
        all[key] = existing.copyWith(lastUsed: stamp);
        continue;
      }
      final q = item.quantity;
      all[key] = FoodEntry(
        name: key,
        unitLabel: item.unitLabel,
        gramsPerPortion: item.grams / q,
        kcal: item.kcal / q,
        proteinG: item.proteinG / q,
        carbsG: item.carbsG / q,
        fatG: item.fatG / q,
        lastUsed: stamp,
      );
    }
    final others = all.values.where((e) => !touched.contains(e.name)).toList()
      ..sort((a, b) => a.lastUsed.compareTo(b.lastUsed));
    final evictable = [
      ...others.where((e) => !e.corrected),
      ...others.where((e) => e.corrected),
    ];
    for (final e in evictable) {
      if (all.length <= cap) break;
      all.remove(e.name);
    }
    await _write(all);
  }

  /// The My foods edit: replaces the entry stored under [key] (rename allowed)
  /// and marks it corrected.
  Future<void> update(String key, FoodEntry edited) =>
      _lock.synchronized(() async => _update(key, edited));

  Future<void> _update(String key, FoodEntry edited) async {
    final all = _read()..remove(key);
    final newKey = keyFor(edited.name);
    all[newKey] = edited.copyWith(
      name: newKey,
      corrected: true,
      lastUsed: now(),
    );
    await _write(all);
  }

  Future<void> delete(String key) => _lock.synchronized(() async {
    final all = _read()..remove(key);
    await _write(all);
  });

  /// Prompt selection: all corrected entries plus the most recently used
  /// others, [max] in total.
  Future<List<FoodEntry>> promptFoods({int max = 40}) async {
    final all = await list();
    final corrected = all.where((e) => e.corrected).take(max).toList();
    final rest = all.where((e) => !e.corrected).take(max - corrected.length);
    return [...corrected, ...rest]..sort(_recentFirst);
  }
}
