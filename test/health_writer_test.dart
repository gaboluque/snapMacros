import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/services/health_writer.dart';

import 'support/fakes.dart';

class FakePlatform implements HealthPlatform {
  bool available = true;
  bool permitted = true;
  bool writeResult = true;
  Map<String, Object?>? args;

  @override
  Future<void> configure() async {}
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<bool> hasPermissions() async => permitted;
  @override
  Future<bool> requestAuthorization() async => true;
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
  }) async {
    args = {
      'mealType': mealType,
      'start': startTime,
      'end': endTime,
      'name': name,
      'calories': calories,
      'protein': protein,
      'carbs': carbs,
      'fat': fat,
      'fiber': fiber,
      'sugar': sugar,
      'id': clientRecordId,
      'version': clientRecordVersion,
    };
    return writeResult;
  }

  @override
  Future<bool> deleteByClientRecordId(String clientRecordId) async => true;
  @override
  Future<void> openFix() async {}
}

void main() {
  test('write maps the meal to writeMeal arguments', () async {
    final platform = FakePlatform();
    final start = DateTime(2026, 12, 9, 12, 30);
    final m = meal(time: start, version: 2);
    final ok = await HealthConnectWriter(platform).write(m);

    expect(ok, true);
    final a = platform.args!;
    expect(a['start'], start);
    expect(a['end'], start.add(const Duration(minutes: 1)));
    expect(a['id'], m.id);
    expect(a['version'], 2);
    expect(a['name'], 'Chicken and rice');
    expect(a['mealType'], MealType.lunch.name);
    expect(a['calories'], 365);
    expect(a['protein'], 35);
    expect(a['carbs'], 44);
    expect(a['fiber'], 1);
    expect(a['sugar'], 0.5);
  });

  test('fiber and sugar are omitted when no item has them', () async {
    final platform = FakePlatform();
    await HealthConnectWriter(platform).write(
      meal(
        items: [chicken(), rice()]
            .map(
              (i) => MealItem(
                food: i.food,
                quantity: i.quantity,
                unitLabel: i.unitLabel,
                grams: i.grams,
                kcal: i.kcal,
                proteinG: i.proteinG,
                carbsG: i.carbsG,
                fatG: i.fatG,
              ),
            )
            .toList(),
      ),
    );
    expect(platform.args!['fiber'], isNull);
    expect(platform.args!['sugar'], isNull);
  });

  test('a failed platform write returns false', () async {
    final platform = FakePlatform()..writeResult = false;
    expect(await HealthConnectWriter(platform).write(meal()), false);
  });

  test('status reports not installed, permission denied and ready', () async {
    final platform = FakePlatform()..available = false;
    final writer = HealthConnectWriter(platform);
    expect(await writer.status(), HealthStatus.notInstalled);
    platform
      ..available = true
      ..permitted = false;
    expect(await writer.status(), HealthStatus.permissionDenied);
    platform.permitted = true;
    expect(await writer.status(), HealthStatus.ready);
  });
}
