import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/meal.dart';
import 'async_lock.dart';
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
  static const _backupKey = 'meals.corrupt';

  /// Every read-modify-write runs under this lock (see [AsyncLock]).
  final _lock = AsyncLock();

  /// Never throws on bad data: an unreadable blob is kept under
  /// [_backupKey] and treated as empty, an unreadable entry is skipped, so a
  /// corrupt record cannot brick Home. The next save drops what was skipped
  /// (the raw copy stays in the backup).
  Future<List<Meal>> _load() async {
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    final meals = <Meal>[];
    var skipped = 0;
    try {
      for (final m in jsonDecode(raw) as List<Object?>) {
        try {
          meals.add(Meal.fromJson((m! as Map).cast<String, Object?>()));
        } on Object catch (e) {
          skipped++;
          developer.log('Skipped an unreadable meal: ${e.runtimeType}');
        }
      }
    } on Object catch (e) {
      developer.log('Meals blob unreadable: ${e.runtimeType}');
      await prefs.setString(_backupKey, raw);
      await prefs.remove(_key);
      return [];
    }
    if (skipped > 0) await prefs.setString(_backupKey, raw);
    return meals;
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

  /// Stores a new meal locally first (not synced), then writes it to Health
  /// Connect and records the result in `synced`. A failed or throwing write
  /// leaves the meal stored as not synced, never an orphan HC record.
  Future<Meal> add(Meal meal, {Uint8List? thumbnailJpeg}) =>
      _lock.synchronized(() async {
        var toSave = meal.copyWith(synced: false);
        if (thumbnailJpeg != null) {
          await thumbnailDir.create(recursive: true);
          final file = File('${thumbnailDir.path}/${meal.id}.jpg');
          await file.writeAsBytes(thumbnailJpeg);
          toSave = toSave.copyWith(thumbnailPath: file.path);
        }
        await _upsert(toSave);
        return _writeAndFlip(toSave);
      });

  Future<Meal> _writeAndFlip(Meal local) async {
    if (!await health.write(local)) return local;
    final synced = local.copyWith(synced: true);
    await _upsert(synced);
    return synced;
  }

  /// Overwrites the stored meal with the same id: version + 1, same
  /// clientRecordId. The edit is stored first as not synced (Health Connect
  /// still holds the old version until the write succeeds).
  Future<Meal> update(Meal meal) => _lock.synchronized(() async {
    final stored = (await _load()).where((m) => m.id == meal.id).firstOrNull;
    final next = meal.copyWith(
      version: (stored?.version ?? meal.version) + 1,
      thumbnailPath: meal.thumbnailPath ?? stored?.thumbnailPath,
      synced: false,
    );
    await _upsert(next);
    return _writeAndFlip(next);
  });

  /// Newest first.
  Future<List<Meal>> list() => _lock.synchronized(() async {
    final meals = await _load();
    meals.sort((a, b) => b.time.compareTo(a.time));
    return meals;
  });

  Future<List<Meal>> forDay(DateTime day) async => (await list())
      .where(
        (m) =>
            m.time.year == day.year &&
            m.time.month == day.month &&
            m.time.day == day.day,
      )
      .toList();

  /// Removes the Health Connect record first; throws [DeleteFailedException]
  /// and keeps the meal when that fails. A meal that never synced has no HC
  /// record, so it is deleted locally without asking. [localOnly] is the
  /// "remove from app only" escape for a synced meal HC cannot delete. Also
  /// deletes the thumbnail.
  Future<void> delete(String id, {bool localOnly = false}) =>
      _lock.synchronized(() async {
        final meals = await _load();
        final meal = meals.where((m) => m.id == id).firstOrNull;
        if (meal == null) return;
        if (meal.synced &&
            !localOnly &&
            !await health.deleteByClientRecordId(id)) {
          throw DeleteFailedException(id);
        }
        meals.removeWhere((m) => m.id == id);
        await _save(meals);
        final path = meal.thumbnailPath;
        if (path != null) {
          final file = File(path);
          if (file.existsSync()) await file.delete();
        }
      });

  /// Retries the Health Connect write of a not-synced meal; null when the
  /// meal no longer exists.
  Future<Meal?> retrySync(String id) => _lock.synchronized(() async {
    final meal = (await _load()).where((m) => m.id == id).firstOrNull;
    if (meal == null) return null;
    return _writeAndFlip(meal.copyWith(synced: false));
  });
}
