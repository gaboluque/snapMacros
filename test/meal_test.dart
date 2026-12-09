import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/models/meal.dart';

import 'support/fakes.dart';

void main() {
  group('defaultMealTypeFor', () {
    MealType at(int h, int m) =>
        defaultMealTypeFor(DateTime(2026, 12, 9, h, m));

    test('before 10:30 is breakfast', () {
      expect(at(6, 0), MealType.breakfast);
      expect(at(10, 29), MealType.breakfast);
    });
    test('10:30 up to 15:00 is lunch', () {
      expect(at(10, 30), MealType.lunch);
      expect(at(14, 59), MealType.lunch);
    });
    test('15:00 up to 21:00 is dinner', () {
      expect(at(15, 0), MealType.dinner);
      expect(at(20, 59), MealType.dinner);
    });
    test('21:00 and later, and the small hours, are snack', () {
      expect(at(21, 0), MealType.snack);
      expect(at(23, 59), MealType.snack);
    });
  });

  group('MealItem scaling', () {
    test('doubling the quantity doubles grams and every macro', () {
      final item = rice().withQuantity(2);
      expect(item.quantity, 2);
      expect(item.grams, 300);
      expect(item.kcal, 400);
      expect(item.proteinG, 8);
      expect(item.carbsG, 88);
      expect(item.fatG, 1);
      expect(item.fiberG, 2);
    });

    test('scaling is relative to the current values, not compounding', () {
      final item = rice().withQuantity(2).withQuantity(0.5);
      expect(item.kcal, closeTo(100, 1e-9));
      expect(item.grams, closeTo(75, 1e-9));
    });

    test('missing fiber and sugar stay null', () {
      final item = chicken().withQuantity(2);
      expect(item.fiberG, isNull);
      expect(item.sugarG, 1);
    });

    test('grams per portion comes from the item', () {
      expect(rice().gramsPerPortion, 150);
      expect(rice(quantity: 2).gramsPerPortion, 150);
    });

    test('withGrams converts through grams per portion', () {
      final item = rice().withGrams(300);
      expect(item.quantity, closeTo(2, 1e-9));
      expect(item.kcal, closeTo(400, 1e-9));
    });
  });

  group('Meal totals', () {
    test('are the sum of items', () {
      final m = meal();
      expect(m.kcal, 365);
      expect(m.proteinG, 35);
      expect(m.carbsG, 44);
      expect(m.fatG, closeTo(4.1, 1e-9));
    });

    test('fiber and sugar sum only what is present, null when none', () {
      expect(meal().fiberG, 1);
      expect(meal().sugarG, 0.5);
      expect(meal(items: [rice()]).sugarG, isNull);
    });

    test('follow an item edit', () {
      final m = meal(items: [rice().withQuantity(2), chicken()]);
      expect(m.kcal, 565);
    });
  });

  test('JSON round trip keeps every field', () {
    final m = meal(
      time: DateTime(2026, 12, 9, 12, 30),
      synced: true,
      version: 3,
      thumbnailPath: '/t/meal-1.jpg',
    );
    final back = Meal.fromJson(m.toJson());
    expect(back.id, m.id);
    expect(back.type, m.type);
    expect(back.confidence, m.confidence);
    expect(back.time, m.time);
    expect(back.synced, true);
    expect(back.version, 3);
    expect(back.thumbnailPath, '/t/meal-1.jpg');
    expect(back.items.map((i) => i.food), ['Rice', 'Chicken']);
    expect(back.kcal, m.kcal);
  });
}
