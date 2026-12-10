import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snap_macros/services/meal_repository.dart';

import 'support/fakes.dart';

void main() {
  late Directory dir;
  late FakeHealthWriter health;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    dir = await Directory.systemTemp.createTemp('snap_macros_thumbs');
    health = FakeHealthWriter();
  });
  tearDown(() => dir.delete(recursive: true));

  MealRepository repo() =>
      MealRepository(prefs: prefs, thumbnailDir: dir, health: health);

  final thumb = Uint8List.fromList([9, 9, 9]);

  test('add writes to Health Connect and stores the success flag', () async {
    final saved = await repo().add(meal(), thumbnailJpeg: thumb);
    expect(saved.synced, true);
    expect(health.written.single.id, 'meal-1');
    expect((await repo().list()).single.synced, true);
  });

  test('a failed Health Connect write stores the meal as not synced', () async {
    health.writeResult = false;
    final saved = await repo().add(meal());
    expect(saved.synced, false);
    expect((await repo().list()).single.synced, false);
  });

  test('retrySync writes again and marks the meal synced', () async {
    health.writeResult = false;
    await repo().add(meal());
    health.writeResult = true;
    final retried = await repo().retrySync('meal-1');
    expect(retried!.synced, true);
    expect(health.written, hasLength(2));
    expect((await repo().list()).single.synced, true);
  });

  test('the thumbnail is stored per meal and the path saved', () async {
    final saved = await repo().add(meal(), thumbnailJpeg: thumb);
    expect(saved.thumbnailPath, isNotNull);
    expect(await File(saved.thumbnailPath!).readAsBytes(), thumb);
  });

  test('update overwrites the same record and bumps the version', () async {
    final r = repo();
    final first = await r.add(meal());
    final edited = first.copyWith(items: [rice(quantity: 2)]);
    final updated = await r.update(edited);

    expect(updated.version, first.version + 1);
    final all = await r.list();
    expect(all, hasLength(1));
    expect(all.single.kcal, 400);
    expect(health.written.last.id, 'meal-1');
    expect(health.written.last.version, first.version + 1);
  });

  test(
    'delete removes the Health Connect record, the meal and the thumbnail',
    () async {
      final r = repo();
      final saved = await r.add(meal(), thumbnailJpeg: thumb);
      await r.delete('meal-1');
      expect(health.deleted, ['meal-1']);
      expect(await r.list(), isEmpty);
      expect(File(saved.thumbnailPath!).existsSync(), false);
    },
  );

  test('delete keeps the meal and throws when Health Connect fails', () async {
    final r = repo();
    final saved = await r.add(meal(), thumbnailJpeg: thumb);
    health.deleteResult = false;
    await expectLater(
      r.delete('meal-1'),
      throwsA(isA<DeleteFailedException>()),
    );
    expect(await r.list(), hasLength(1));
    expect(File(saved.thumbnailPath!).existsSync(), true);
  });

  test('forDay returns only that day, newest first', () async {
    final r = repo();
    final noon = DateTime(2026, 12, 9, 12);
    await r.add(meal(id: 'a', time: noon));
    await r.add(meal(id: 'b', time: noon.add(const Duration(hours: 3))));
    await r.add(meal(id: 'old', time: noon.subtract(const Duration(days: 1))));
    final today = await r.forDay(noon);
    expect(today.map((m) => m.id), ['b', 'a']);
  });

  test('history survives a restart', () async {
    await repo().add(meal(), thumbnailJpeg: thumb);
    final restarted = MealRepository(
      prefs: prefs,
      thumbnailDir: dir,
      health: health,
    );
    final all = await restarted.list();
    expect(all.single.id, 'meal-1');
    expect(all.single.items, hasLength(2));
  });

  group('data safety', () {
    test('an unsynced meal can always be deleted, without asking HC', () async {
      health.writeResult = false;
      final r = repo();
      await r.add(meal());
      health.deleteResult = false;
      await r.delete('meal-1');
      expect(await r.list(), isEmpty);
      expect(health.deleted, isEmpty);
    });

    test(
      '"remove from app only" deletes a synced meal HC cannot delete',
      () async {
        final r = repo();
        await r.add(meal());
        health.deleteResult = false;
        await r.delete('meal-1', localOnly: true);
        expect(await r.list(), isEmpty);
      },
    );

    test('add persists locally (unsynced) before the HC write', () async {
      var seenInPrefs = false;
      health.onWrite = (m) async {
        seenInPrefs = (prefs.getString('meals') ?? '').contains('meal-1');
      };
      await repo().add(meal());
      expect(seenInPrefs, true);
      expect((await repo().list()).single.synced, true);
    });

    test('a throwing HC write leaves the meal stored as not synced', () async {
      health.writeError = StateError('boom');
      final r = repo();
      await expectLater(r.add(meal()), throwsStateError);
      final stored = await r.list();
      expect(stored.single.synced, false);
    });

    test(
      'a failed update keeps the edit locally and marks it not synced',
      () async {
        final r = repo();
        final first = await r.add(meal());
        health.writeResult = false;
        await r.update(first.copyWith(items: [rice(quantity: 2)]));
        final stored = (await r.list()).single;
        expect(stored.kcal, 400);
        expect(stored.synced, false);
      },
    );

    test('operations are serialized: HC writes never overlap', () async {
      health.writeDelay = const Duration(milliseconds: 20);
      final r = repo();
      await Future.wait([
        r.add(meal(id: 'a')),
        r.add(meal(id: 'b')),
        r.add(meal(id: 'c')),
      ]);
      expect(health.maxConcurrentWrites, 1);
      expect(await r.list(), hasLength(3));
    });

    test('a corrupt meals blob is backed up and Home still loads', () async {
      await prefs.setString('meals', '{not json');
      final r = repo();
      expect(await r.list(), isEmpty);
      expect(prefs.getString('meals.corrupt'), '{not json');
      await r.add(meal());
      expect(await r.list(), hasLength(1));
    });

    test('retrySync for a meal that is gone returns null', () async {
      expect(await repo().retrySync('nope'), isNull);
    });
  });
}
