import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snap_macros/models/suggestion.dart';
import 'package:snap_macros/services/app_config.dart';
import 'package:snap_macros/services/food_store.dart';
import 'package:snap_macros/services/macro_estimator.dart';

import 'support/fakes.dart';

Map<String, Object?> sug(String name, {Object? kcal = 500}) => {
  'name': name,
  'why': 'adds 35 g protein',
  'kcal': kcal,
  'protein_g': 35,
  'carbs_g': 40,
  'fat_g': 18,
  'ingredients': ['150 g chicken', '1 cup rice'],
  'steps': ['Cook it'],
};

http.Response reply(List<Map<String, Object?>> list) => http.Response(
  jsonEncode({
    'content': [
      {
        'type': 'tool_use',
        'id': 't',
        'name': 'suggest_meals',
        'input': {'suggestions': list},
      },
    ],
    'usage': {'input_tokens': 1500, 'output_tokens': 400},
  }),
  200,
);

MacroEstimator build(http.Client c, {FakeFoodStore? foods}) => MacroEstimator(
  client: c,
  apiKey: () async => 'test-key',
  model: () async => 'claude-sonnet-5-5',
  delay: (_) async {},
  foods: foods,
);

Future<List<Suggestion>> run(
  MacroEstimator e, {
  String? note,
  Uint8List? photo,
}) => e.suggest(
  goals: const MacroGoals(kcal: 2000, proteinG: 150),
  totals: const MacroTotals(kcal: 800, proteinG: 60, carbsG: 90, fatG: 20),
  todaysMeals: [meal()],
  note: note,
  jpegBytes: photo,
);

void main() {
  test('forces suggest_meals and sends goals, totals, meals, note, photo, '
      'known foods', () async {
    late http.Request seen;
    final foods = FakeFoodStore()
      ..entries.add(
        FoodEntry(
          name: 'oats',
          unitLabel: 'bowl',
          gramsPerPortion: 80,
          kcal: 300,
          proteinG: 10,
          carbsG: 50,
          fatG: 6,
          lastUsed: DateTime(2026),
        ),
      );
    final e = build(
      MockClient((r) async {
        seen = r;
        return reply([sug('A'), sug('B'), sug('C')]);
      }),
      foods: foods,
    );
    await run(e, note: 'eggs and spinach', photo: Uint8List.fromList([9, 8]));
    final body = jsonDecode(seen.body) as Map<String, dynamic>;
    expect(body['tool_choice'], {'type': 'tool', 'name': 'suggest_meals'});
    expect((body['tools'] as List).single['name'], 'suggest_meals');
    final content = body['messages'][0]['content'] as List<dynamic>;
    expect(content.where((b) => b['type'] == 'image'), hasLength(1));
    final text =
        content.firstWhere((b) => b['type'] == 'text')['text'] as String;
    expect(text, contains('eggs and spinach'));
    expect(text, contains('2000'));
    expect(text, contains('150'));
    expect(text, contains('800'));
    expect(text, contains('Chicken and rice'));
    expect(text, contains('Rice'));
    expect(text, contains('oats'));
  });

  test('no photo and no note still works: goals alone', () async {
    late http.Request seen;
    final e = build(
      MockClient((r) async {
        seen = r;
        return reply([sug('A'), sug('B'), sug('C')]);
      }),
    );
    await run(e);
    final content = jsonDecode(seen.body)['messages'][0]['content'] as List;
    expect(content.where((b) => b['type'] == 'image'), isEmpty);
  });

  test('parses exactly three suggestions', () async {
    final e = build(
      MockClient((_) async => reply([sug('A'), sug('B'), sug('C')])),
    );
    final r = await run(e);
    expect(r.map((s) => s.name), ['A', 'B', 'C']);
    expect(r.first.why, 'adds 35 g protein');
    expect(r.first.kcal, 500);
    expect(r.first.ingredients, ['150 g chicken', '1 cup rice']);
    expect(r.first.steps, ['Cook it']);
  });

  test('menu picks may have no steps', () async {
    final noSteps = {...sug('A')}..remove('steps');
    final e = build(
      MockClient((_) async => reply([noSteps, sug('B'), sug('C')])),
    );
    expect((await run(e)).first.steps, isEmpty);
  });

  for (final (label, list) in [
    ('two suggestions', [sug('A'), sug('B')]),
    ('four suggestions', [sug('A'), sug('B'), sug('C'), sug('D')]),
    ('a non-numeric kcal', [sug('A', kcal: 'lots'), sug('B'), sug('C')]),
    ('a negative kcal', [sug('A', kcal: -1), sug('B'), sug('C')]),
    ('a blank name', [sug(' '), sug('B'), sug('C')]),
  ]) {
    test('rejects $label as a bad response', () async {
      final e = build(MockClient((_) async => reply(list)));
      expect(
        run(e),
        throwsA(
          isA<EstimatorException>().having(
            (x) => x.kind,
            'kind',
            EstimatorError.badResponse,
          ),
        ),
      );
    });
  }

  test('no tool call is a bad response; 401 is invalid key', () async {
    final none = build(
      MockClient((_) async => http.Response(jsonEncode({'content': []}), 200)),
    );
    expect(
      run(none),
      throwsA(
        isA<EstimatorException>().having(
          (x) => x.kind,
          'kind',
          EstimatorError.badResponse,
        ),
      ),
    );
    final bad = build(MockClient((_) async => http.Response('{}', 401)));
    expect(
      run(bad),
      throwsA(
        isA<EstimatorException>().having(
          (x) => x.kind,
          'kind',
          EstimatorError.invalidKey,
        ),
      ),
    );
  });
}
