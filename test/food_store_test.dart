import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/services/food_store.dart';

import 'support/fakes.dart';

MealItem named(String name, {double kcal = 100}) => MealItem(
  food: name,
  quantity: 1,
  unitLabel: 'bowl',
  grams: 100,
  kcal: kcal,
  proteinG: 1,
  carbsG: 2,
  fatG: 3,
);

void main() {
  late SharedPreferences prefs;
  late DateTime clock;
  late FoodStore store;

  FoodStore build() => FoodStore(
    prefs: prefs,
    now: () => clock = clock.add(const Duration(minutes: 1)),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    clock = DateTime(2026, 1, 1);
    store = build();
  });

  test('an empty store lists nothing and offers no prompt foods', () async {
    expect(await store.list(), isEmpty);
    expect(await store.promptFoods(), isEmpty);
  });

  test('upsert stores per-portion values under a normalised name', () async {
    final twoPortions = rice(quantity: 2).copyWith2(food: '  Rice  ');
    await store.upsertItems([twoPortions]);

    final e = (await store.list()).single;
    expect(e.name, 'rice');
    expect(FoodStore.keyFor('  Rice  '), 'rice');
    expect(e.unitLabel, 'bowl');
    expect(e.gramsPerPortion, 150);
    expect(e.kcal, 200);
    expect(e.proteinG, 4);
    expect(e.carbsG, 44);
    expect(e.fatG, 0.5);
    expect(e.corrected, false);
  });

  test(
    'the same food in another case upserts instead of duplicating',
    () async {
      await store.upsertItems([named('Rice', kcal: 100)]);
      await store.upsertItems([named('RICE', kcal: 120)]);

      final all = await store.list();
      expect(all, hasLength(1));
      expect(all.single.kcal, 120);
    },
  );

  test('list is most recently used first and a re-use moves it up', () async {
    await store.upsertItems([named('a')]);
    await store.upsertItems([named('b')]);
    expect((await store.list()).map((e) => e.name), ['b', 'a']);

    await store.upsertItems([named('a')]);
    expect((await store.list()).map((e) => e.name), ['a', 'b']);
  });

  test('entries survive a new store on the same preferences', () async {
    await store.upsertItems([named('rice')]);
    expect((await build().list()).map((e) => e.name), ['rice']);
  });

  group('corrected entries', () {
    test(
      'update marks the entry corrected and keeps the edited values',
      () async {
        await store.upsertItems([named('rice')]);
        await store.update('rice', food(name: 'rice', kcal: 999));

        final e = (await store.list()).single;
        expect(e.kcal, 999);
        expect(e.corrected, true);
      },
    );

    test(
      'a later meal does not overwrite them but refreshes last used',
      () async {
        await store.upsertItems([named('rice')]);
        await store.upsertItems([named('other')]);
        await store.update('rice', food(name: 'rice', kcal: 999, grams: 120));
        await store.upsertItems([named('rice', kcal: 100)]);

        final all = await store.list();
        expect(all.first.name, 'rice');
        expect(all.first.kcal, 999);
        expect(all.first.gramsPerPortion, 120);
        expect(all.first.corrected, true);
      },
    );

    test('renaming moves the entry to the new key', () async {
      await store.upsertItems([named('rice')]);
      await store.update('rice', food(name: 'brown rice'));
      expect((await store.list()).map((e) => e.name), ['brown rice']);
    });
  });

  test('delete removes only that entry', () async {
    await store.upsertItems([named('a'), named('b')]);
    await store.delete('a');
    expect((await store.list()).map((e) => e.name), ['b']);
  });

  group('cap of 200', () {
    test('the 201st food evicts the least recently used one', () async {
      for (var i = 0; i < 201; i++) {
        await store.upsertItems([named('food$i')]);
      }
      final names = (await store.list()).map((e) => e.name).toSet();
      expect(names, hasLength(200));
      expect(names, isNot(contains('food0')));
      expect(names, contains('food200'));
    });

    test('a corrected entry outlives older non-corrected ones', () async {
      await store.upsertItems([named('keeper')]);
      await store.update('keeper', food(name: 'keeper'));
      for (var i = 0; i < 200; i++) {
        await store.upsertItems([named('food$i')]);
      }
      final names = (await store.list()).map((e) => e.name).toSet();
      expect(names, hasLength(200));
      expect(names, contains('keeper'));
      expect(names, isNot(contains('food0')));
      expect(names, contains('food199'));
    });
  });

  test('with every entry corrected the least recently used one goes', () async {
    for (var i = 0; i < 200; i++) {
      await store.upsertItems([named('food$i')]);
      await store.update('food$i', food(name: 'food$i'));
    }
    await store.upsertItems([named('fresh')]);
    final names = (await store.list()).map((e) => e.name).toSet();
    expect(names, hasLength(200));
    expect(names, contains('fresh'));
    expect(names, isNot(contains('food0')));
    expect(names, contains('food1'));
  });

  group('promptFoods', () {
    test(
      'caps at 40, keeps every corrected food, then the most recent',
      () async {
        for (var i = 0; i < 3; i++) {
          await store.upsertItems([named('old$i')]);
          await store.update('old$i', food(name: 'old$i'));
        }
        for (var i = 0; i < 60; i++) {
          await store.upsertItems([named('food$i')]);
        }
        final names = (await store.promptFoods()).map((e) => e.name).toList();
        expect(names, hasLength(40));
        expect(names, containsAll(['old0', 'old1', 'old2']));
        expect(names, contains('food59'));
        expect(names, contains('food23'));
        expect(names, isNot(contains('food22')));
      },
    );

    test('fewer than 40 foods are all returned', () async {
      await store.upsertItems([named('a'), named('b')]);
      expect(await store.promptFoods(), hasLength(2));
    });
  });

  group('data safety', () {
    test('one bad entry is skipped, the others survive', () async {
      await store.upsertItems([named('rice'), named('beans')]);
      final raw = prefs.getString('foods.v1')!;
      await prefs.setString(
        'foods.v1',
        raw.replaceFirst(']', ',{"name":"broken"}]'),
      );
      final foods = await build().list();
      expect(foods.map((f) => f.name).toSet(), {'rice', 'beans'});
    });

    test('a corrupt blob is backed up and the store starts empty', () async {
      await prefs.setString('foods.v1', 'not json');
      expect(await build().list(), isEmpty);
      expect(prefs.getString('foods.v1.corrupt'), 'not json');
      await build().upsertItems([named('rice')]);
      expect(await build().list(), hasLength(1));
    });

    test('concurrent upserts keep every food', () async {
      await Future.wait([
        for (var i = 0; i < 5; i++) store.upsertItems([named('food $i')]),
      ]);
      expect(await store.list(), hasLength(5));
    });
  });
}

extension on MealItem {
  MealItem copyWith2({String? food}) => MealItem(
    food: food ?? this.food,
    quantity: quantity,
    unitLabel: unitLabel,
    grams: grams,
    kcal: kcal,
    proteinG: proteinG,
    carbsG: carbsG,
    fatG: fatG,
  );
}
