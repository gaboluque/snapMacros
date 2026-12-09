import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/meal.dart';
import 'health_writer.dart';

/// Thrown by [MealRepository.delete] when the Health Connect record could not
/// be removed; the meal is kept.
class DeleteFailedException implements Exception {
  const DeleteFailedException(this.mealId);
  final String mealId;
}

class MealRepository {
  MealRepository({
    required this.prefs,
    required this.thumbnailDir,
    required this.health,
  });

  final SharedPreferences prefs;
  final Directory thumbnailDir;
  final HealthWriter health;

  static const _key = 'meals';

  Future<List<Meal>> _load() async {
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List<Object?>)
        .map((m) => Meal.fromJson((m! as Map).cast<String, Object?>()))
        .toList();
  }

  Future<void> _save(List<Meal> meals) =>
      prefs.setString(_key, jsonEncode(meals.map((m) => m.toJson()).toList()));

  Future<void> _upsert(Meal meal) async {
    final meals = await _load();
    final index = meals.indexWhere((m) => m.id == meal.id);
    if (index == -1) {
      meals.add(meal);
    } else {
      meals[index] = meal;
    }
    await _save(meals);
  }

  /// Stores a new meal, writes it to Health Connect and records the result in
  /// `synced`. A failed write keeps the meal as not synced.
  Future<Meal> add(Meal meal, {Uint8List? thumbnailJpeg}) async {
    var toSave = meal;
    if (thumbnailJpeg != null) {
      await thumbnailDir.create(recursive: true);
      final file = File('${thumbnailDir.path}/${meal.id}.jpg');
      await file.writeAsBytes(thumbnailJpeg);
      toSave = toSave.copyWith(thumbnailPath: file.path);
    }
    final synced = await health.write(toSave);
    toSave = toSave.copyWith(synced: synced);
    await _upsert(toSave);
    return toSave;
  }

  /// Overwrites the stored meal with the same id: version + 1, same
  /// clientRecordId.
  Future<Meal> update(Meal meal) async {
    final stored = (await _load()).where((m) => m.id == meal.id).firstOrNull;
    final next = meal.copyWith(
      version: (stored?.version ?? meal.version) + 1,
      thumbnailPath: meal.thumbnailPath ?? stored?.thumbnailPath,
    );
    final synced = await health.write(next);
    final saved = next.copyWith(synced: synced);
    await _upsert(saved);
    return saved;
  }

  /// Newest first.
  Future<List<Meal>> list() async {
    final meals = await _load();
    meals.sort((a, b) => b.time.compareTo(a.time));
    return meals;
  }

  Future<List<Meal>> forDay(DateTime day) async => (await list())
      .where(
        (m) =>
            m.time.year == day.year &&
            m.time.month == day.month &&
            m.time.day == day.day,
      )
      .toList();

  /// Removes the Health Connect record first; throws [DeleteFailedException]
  /// and keeps the meal when that fails. Also deletes the thumbnail.
  Future<void> delete(String id) async {
    final meals = await _load();
    final meal = meals.where((m) => m.id == id).firstOrNull;
    if (meal == null) return;
    if (!await health.deleteByClientRecordId(id)) {
      throw DeleteFailedException(id);
    }
    meals.removeWhere((m) => m.id == id);
    await _save(meals);
    final path = meal.thumbnailPath;
    if (path != null) {
      final file = File(path);
      if (file.existsSync()) await file.delete();
    }
  }

  /// Retries the Health Connect write of a not-synced meal.
  Future<Meal> retrySync(String id) async {
    final meal = (await _load()).firstWhere((m) => m.id == id);
    final saved = meal.copyWith(synced: await health.write(meal));
    await _upsert(saved);
    return saved;
  }
}
