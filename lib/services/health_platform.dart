import 'package:health/health.dart' as h;

import 'health_writer.dart';

/// [HealthPlatform] over the `health` plugin (Android Health Connect only).
class PluginHealthPlatform implements HealthPlatform {
  PluginHealthPlatform([h.Health? health]) : _health = health ?? h.Health();
  final h.Health _health;

  static const _types = [h.HealthDataType.NUTRITION];
  static const _access = [h.HealthDataAccess.READ_WRITE];

  @override
  Future<void> configure() => _health.configure();

  @override
  Future<bool> isAvailable() => _health.isHealthConnectAvailable();

  @override
  Future<bool> hasPermissions() async =>
      await _health.hasPermissions(_types, permissions: _access) ?? false;

  @override
  Future<bool> requestAuthorization() =>
      _health.requestAuthorization(_types, permissions: _access);

  @override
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
  }) => _health.writeMeal(
    mealType: h.MealType.values.byName(mealType.toUpperCase()),
    startTime: startTime,
    endTime: endTime,
    name: name,
    caloriesConsumed: calories,
    protein: protein,
    carbohydrates: carbs,
    fatTotal: fat,
    fiber: fiber,
    sugar: sugar,
    clientRecordId: clientRecordId,
    clientRecordVersion: clientRecordVersion.toDouble(),
  );

  @override
  Future<bool> deleteByClientRecordId(String clientRecordId) =>
      _health.deleteByClientRecordId(
        dataTypeKey: h.HealthDataType.NUTRITION,
        clientRecordId: clientRecordId,
      );

  @override
  Future<void> openFix() => _health.installHealthConnect();
}
