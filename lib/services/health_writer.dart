import 'dart:developer' as developer;

import '../models/meal.dart';

enum HealthStatus { ready, notInstalled, permissionDenied }

/// Thin wrapper over the `health` plugin so argument mapping is testable.
abstract class HealthPlatform {
  Future<void> configure();
  Future<bool> isAvailable();
  Future<bool> hasPermissions();
  Future<bool> requestAuthorization();
  Future<bool> writeMeal({
    required String mealType,
    required DateTime startTime,
    required DateTime endTime,
    required String name,
    required double calories,
    required double protein,
    required double carbs,
    required double fat,
    double? fiber,
    double? sugar,
    required String clientRecordId,
    required int clientRecordVersion,
  });
  Future<bool> deleteByClientRecordId(String clientRecordId);
  Future<void> openFix();
}

/// What screens and the repository see; never the plugin.
abstract class HealthWriter {
  Future<HealthStatus> status();

  /// Installs/asks for permission, whichever is missing.
  Future<void> fix();

  /// Writes the meal (end = start + 1 min, clientRecordId = meal id).
  Future<bool> write(Meal meal);
  Future<bool> deleteByClientRecordId(String clientRecordId);
}

class HealthConnectWriter implements HealthWriter {
  HealthConnectWriter(this.platform);
  final HealthPlatform platform;

  @override
  Future<HealthStatus> status() async {
    if (!await platform.isAvailable()) return HealthStatus.notInstalled;
    if (!await platform.hasPermissions()) return HealthStatus.permissionDenied;
    return HealthStatus.ready;
  }

  @override
  Future<void> fix() async {
    switch (await status()) {
      case HealthStatus.notInstalled:
        await platform.openFix();
      case HealthStatus.permissionDenied:
        await platform.requestAuthorization();
      case HealthStatus.ready:
        break;
    }
  }

  @override
  Future<bool> write(Meal meal) => _guarded(
    'write',
    () => platform.writeMeal(
      mealType: meal.type.name,
      startTime: meal.time,
      endTime: meal.time.add(const Duration(minutes: 1)),
      name: meal.name,
      calories: meal.kcal,
      protein: meal.proteinG,
      carbs: meal.carbsG,
      fat: meal.fatG,
      fiber: meal.fiberG,
      sugar: meal.sugarG,
      clientRecordId: meal.id,
      clientRecordVersion: meal.version,
    ),
  );

  @override
  Future<bool> deleteByClientRecordId(String clientRecordId) =>
      _guarded('delete', () => platform.deleteByClientRecordId(clientRecordId));

  // The plugin throws when permission is revoked or Health Connect is gone.
  // Callers treat that as "not synced" / "delete failed", which the UI shows,
  // so the failure is logged here and reported as false rather than raised.
  Future<bool> _guarded(String op, Future<bool> Function() call) async {
    try {
      return await call();
    } on Exception catch (e) {
      developer.log('Health Connect $op failed: ${e.runtimeType}');
      return false;
    }
  }
}
