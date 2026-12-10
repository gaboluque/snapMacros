import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snap_macros/models/meal.dart';
import 'package:snap_macros/services/macro_estimator.dart';

import 'support/fakes.dart';

final photo = Uint8List.fromList([1, 2, 3, 4]);

Map<String, Object?> item({
  String food = 'Rice',
  num kcal = 200,
  num protein = 4,
}) => {
  'food': food,
  'quantity': 1,
  'unit_label': 'bowl',
  'grams': 150,
  'kcal': kcal,
  'protein_g': protein,
  'carbs_g': 44,
  'fat_g': 0.5,
};

http.Response ok({
  List<Map<String, Object?>>? items,
  bool toolUse = true,
  Map<String, Object?>? usage,
}) {
  final content = <Map<String, Object?>>[
    {'type': 'text', 'text': 'Here you go'},
    if (toolUse)
      {
        'type': 'tool_use',
        'id': 'tu_1',
        'name': 'log_meal',
        'input': {
          'name': 'Chicken and rice',
          'confidence': 'medium',
          'assumptions': 'Assumed 1 tsp oil',
          'items': items ?? [item(), item(food: 'Chicken', kcal: 165)],
        },
      },
  ];
  return http.Response(
    jsonEncode({
      'content': content,
      'usage': usage ?? {'input_tokens': 1200, 'output_tokens': 150},
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}

MacroEstimator build(
  http.Client client, {
  List<Duration>? delays,
  List<TokenUsage>? usages,
  Duration timeout = const Duration(seconds: 30),
  String? key = 'test-key',
  FakeFoodStore? foods,
}) => MacroEstimator(
  client: client,
  apiKey: () async => key,
  model: () async => 'claude-sonnet-5-5',
  delay: (d) async => delays?.add(d),
  timeout: timeout,
  onUsage: (u) => usages?.add(u),
  foods: foods,
);

String promptOf(http.Request r) => jsonDecode(r.body)['messages'][0]['content']
    .where((b) => b['type'] == 'text')
    .map((b) => b['text'])
    .join('\n');

void main() {
  group('request', () {
    test(
      'forces the log_meal tool and sends the photo, key and model',
      () async {
        late http.Request seen;
        final est = build(
          MockClient((r) async {
            seen = r;
            return ok();
          }),
        );
        await est.estimate(photo);

        expect(seen.url.toString(), 'https://api.anthropic.com/v1/messages');
        expect(seen.headers['x-api-key'], 'test-key');
        expect(seen.headers['anthropic-version'], isNotEmpty);
        final body = jsonDecode(seen.body) as Map<String, dynamic>;
        expect(body['model'], 'claude-sonnet-5-5');
        expect(body['tool_choice'], {'type': 'tool', 'name': 'log_meal'});
        expect((body['tools'] as List).single['name'], 'log_meal');
        final content =
            (body['messages'] as List).single['content'] as List<dynamic>;
        final image = content.firstWhere((b) => b['type'] == 'image');
        expect(image['source']['data'], base64Encode(photo));
        expect(image['source']['media_type'], 'image/jpeg');
      },
    );

    test('text only sends no image block, just the text', () async {
      late http.Request seen;
      final est = build(
        MockClient((r) async {
          seen = r;
          return ok();
        }),
      );
      await est.estimate(null, note: '200 g chicken, 1 tbsp oil');
      final content =
          jsonDecode(seen.body)['messages'][0]['content'] as List<dynamic>;
      expect(content.where((b) => b['type'] == 'image'), isEmpty);
      expect(content, hasLength(1));
      final text = promptOf(seen);
      expect(text, contains('200 g chicken, 1 tbsp oil'));
      expect(text, contains('no photo'));
      expect(text, isNot(contains('in this photo')));
    });

    test('a photo prompt still mentions the photo', () async {
      late http.Request seen;
      await build(
        MockClient((r) async {
          seen = r;
          return ok();
        }),
      ).estimate(photo);
      expect(promptOf(seen), contains('photo'));
    });

    test('re-analyze sends the note and the current items', () async {
      late http.Request seen;
      final est = build(
        MockClient((r) async {
          seen = r;
          return ok();
        }),
      );
      await est.estimate(
        photo,
        note: 'it was brown rice',
        currentItems: [rice(), chicken()],
      );
      final text = jsonDecode(seen.body)['messages'][0]['content']
          .where((b) => b['type'] == 'text')
          .map((b) => b['text'])
          .join('\n');
      expect(text, contains('it was brown rice'));
      expect(text, contains('Rice'));
      expect(text, contains('Chicken'));
    });
  });

  group('known foods block (AC6)', () {
    Future<String> promptWith(
      FakeFoodStore? foods, {
      List<MealItem>? currentItems,
    }) async {
      late http.Request seen;
      await build(
        MockClient((r) async {
          seen = r;
          return ok();
        }),
        foods: foods,
      ).estimate(photo, currentItems: currentItems);
      return promptOf(seen);
    }

    test(
      'lists each food compactly with the instruction to prefer them',
      () async {
        final foods = FakeFoodStore()
          ..entries.addAll([
            food(
              name: 'oat porridge',
              unit: 'bowl',
              grams: 250,
              kcal: 310,
              protein: 9,
              carbs: 52,
              fat: 6,
              corrected: true,
            ),
            food(name: 'rice', grams: 150, kcal: 200),
          ]);
        final text = await promptWith(foods);

        expect(
          text,
          contains('Known foods (user-verified values per portion)'),
        );
        final line = text
            .split('\n')
            .firstWhere((l) => l.contains('oat porridge'));
        for (final part in ['bowl', '250', '310', '9', '52', '6']) {
          expect(line, contains(part));
        }
        expect(text.split('\n').where((l) => l.contains('rice')), hasLength(1));
        expect(text.toLowerCase(), contains('prefer'));
        expect(text.toLowerCase(), contains('new foods'));
      },
    );

    test('is omitted when the store is empty', () async {
      expect(await promptWith(FakeFoodStore()), isNot(contains('Known foods')));
    });

    test('is omitted when no store is configured', () async {
      expect(await promptWith(null), isNot(contains('Known foods')));
    });

    test('is also sent on a re-analyze with a note', () async {
      final foods = FakeFoodStore()..entries.add(food(name: 'oat porridge'));
      final text = await promptWith(foods, currentItems: [rice()]);
      expect(text, contains('Known foods (user-verified values per portion)'));
      expect(text, contains('oat porridge'));
    });
  });

  group('parsing', () {
    test('reads the first tool_use block into a Meal draft', () async {
      final meal = await build(MockClient((_) async => ok())).estimate(photo);
      expect(meal.name, 'Chicken and rice');
      expect(meal.confidence, Confidence.medium);
      expect(meal.assumptions, 'Assumed 1 tsp oil');
      expect(meal.items.map((i) => i.food), ['Rice', 'Chicken']);
      expect(meal.items.first.unitLabel, 'bowl');
      expect(meal.items.first.grams, 150);
      expect(meal.id, isNotEmpty);
      expect(meal.synced, false);
    });

    test('totals are the sum of items', () async {
      final meal = await build(MockClient((_) async => ok())).estimate(photo);
      expect(meal.kcal, 365);
      expect(meal.proteinG, 8);
    });

    test('a negative number is rejected', () async {
      final est = build(MockClient((_) async => ok(items: [item(kcal: -5)])));
      expect(
        est.estimate(photo),
        throwsA(
          isA<EstimatorException>().having(
            (e) => e.kind,
            'kind',
            EstimatorError.badResponse,
          ),
        ),
      );
    });

    test('a response without a tool_use block is a bad response', () async {
      final est = build(MockClient((_) async => ok(toolUse: false)));
      expect(
        est.estimate(photo),
        throwsA(
          isA<EstimatorException>().having(
            (e) => e.kind,
            'kind',
            EstimatorError.badResponse,
          ),
        ),
      );
    });

    test('token usage of each response is reported', () async {
      final usages = <TokenUsage>[];
      await build(
        MockClient((_) async => ok()),
        usages: usages,
      ).estimate(photo);
      expect(usages.single.inputTokens, 1200);
      expect(usages.single.outputTokens, 150);
    });
  });

  group('errors', () {
    for (final status in [429, 529]) {
      test('$status retries once after 2 s and then succeeds', () async {
        var calls = 0;
        final delays = <Duration>[];
        final est = build(
          MockClient(
            (_) async => ++calls == 1 ? http.Response('', status) : ok(),
          ),
          delays: delays,
        );
        final meal = await est.estimate(photo);
        expect(calls, 2);
        expect(delays, [const Duration(seconds: 2)]);
        expect(meal.items, isNotEmpty);
      });

      test(
        '$status twice gives "Busy, try again" after exactly 2 calls',
        () async {
          var calls = 0;
          final est = build(
            MockClient((_) async {
              calls++;
              return http.Response('', status);
            }),
          );
          await expectLater(
            est.estimate(photo),
            throwsA(
              isA<EstimatorException>()
                  .having((e) => e.kind, 'kind', EstimatorError.busy)
                  .having((e) => e.message, 'message', 'Busy, try again'),
            ),
          );
          expect(calls, 2);
        },
      );
    }

    for (final status in [500, 502, 503]) {
      test('$status is retried once and then succeeds', () async {
        var calls = 0;
        final est = build(
          MockClient(
            (_) async => ++calls == 1 ? http.Response('', status) : ok(),
          ),
        );
        expect((await est.estimate(photo)).items, isNotEmpty);
        expect(calls, 2);
      });
    }

    test('a timeout is retried once', () async {
      var calls = 0;
      final est = build(
        MockClient((_) {
          if (++calls == 1) return Completer<http.Response>().future;
          return Future.value(ok());
        }),
        timeout: const Duration(milliseconds: 20),
      );
      expect((await est.estimate(photo)).items, isNotEmpty);
      expect(calls, 2);
    });

    test('a dropped connection is retried once', () async {
      var calls = 0;
      final est = build(
        MockClient((_) async {
          if (++calls == 1) throw http.ClientException('reset');
          return ok();
        }),
      );
      expect((await est.estimate(photo)).items, isNotEmpty);
      expect(calls, 2);
    });

    test('retry-after is respected (capped at 10 s)', () async {
      for (final (header, want) in [('5', 5), ('600', 10)]) {
        var calls = 0;
        final delays = <Duration>[];
        final est = build(
          MockClient(
            (_) async => ++calls == 1
                ? http.Response('', 429, headers: {'retry-after': header})
                : ok(),
          ),
          delays: delays,
        );
        await est.estimate(photo);
        expect(delays, [Duration(seconds: want)], reason: header);
      }
    });

    test('400 and 403 say what is wrong, with no retry', () async {
      for (final (status, kind) in [
        (400, EstimatorError.rejected),
        (403, EstimatorError.forbidden),
      ]) {
        var calls = 0;
        final est = build(
          MockClient((_) async {
            calls++;
            return http.Response('', status);
          }),
        );
        await expectLater(
          est.estimate(photo),
          throwsA(
            isA<EstimatorException>()
                .having((e) => e.kind, 'kind', kind)
                .having((e) => e.message, 'message', isNot(contains('HTTP'))),
          ),
        );
        expect(calls, 1);
      }
    });

    test('401 says the API key is invalid, with no retry', () async {
      var calls = 0;
      final est = build(
        MockClient((_) async {
          calls++;
          return http.Response('', 401);
        }),
      );
      await expectLater(
        est.estimate(photo),
        throwsA(
          isA<EstimatorException>()
              .having((e) => e.kind, 'kind', EstimatorError.invalidKey)
              .having((e) => e.message, 'message', 'API key invalid'),
        ),
      );
      expect(calls, 1);
    });

    test('other statuses surface a server error', () async {
      final est = build(MockClient((_) async => http.Response('', 500)));
      expect(
        est.estimate(photo),
        throwsA(
          isA<EstimatorException>().having(
            (e) => e.kind,
            'kind',
            EstimatorError.server,
          ),
        ),
      );
    });

    test('a request that exceeds the timeout surfaces a timeout', () async {
      final never = Completer<http.Response>();
      final est = build(
        MockClient((_) => never.future),
        timeout: const Duration(milliseconds: 20),
      );
      expect(
        est.estimate(photo),
        throwsA(
          isA<EstimatorException>().having(
            (e) => e.kind,
            'kind',
            EstimatorError.timeout,
          ),
        ),
      );
    });

    test('a network failure surfaces a network error', () async {
      final est = build(
        MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(
        est.estimate(photo),
        throwsA(
          isA<EstimatorException>().having(
            (e) => e.kind,
            'kind',
            EstimatorError.network,
          ),
        ),
      );
    });

    test(
      'no API key set fails as invalid key without calling the API',
      () async {
        var calls = 0;
        final est = build(
          MockClient((_) async {
            calls++;
            return ok();
          }),
          key: null,
        );
        await expectLater(
          est.estimate(photo),
          throwsA(
            isA<EstimatorException>().having(
              (e) => e.kind,
              'kind',
              EstimatorError.invalidKey,
            ),
          ),
        );
        expect(calls, 0);
      },
    );
  });

  group('extractLabel (AC2)', () {
    Map<String, Object?> labelInput({
      Object? servingGrams = 30,
      Object? kcal = 120,
      Map<String, Object?>? extra,
    }) => {
      'name': 'Oat bar',
      'serving_grams': ?servingGrams,
      'kcal': kcal,
      'protein_g': 3,
      'carbs_g': 20.5,
      'fat_g': 4,
      ...?extra,
    };

    http.Response labelOk(Map<String, Object?> input, {String? tool}) =>
        http.Response(
          jsonEncode({
            'content': [
              {
                'type': 'tool_use',
                'id': 'tu_1',
                'name': tool ?? 'read_label',
                'input': input,
              },
            ],
            'usage': {'input_tokens': 900, 'output_tokens': 60},
          }),
          200,
        );

    Future<LabelFood> read(http.Response r) =>
        build(MockClient((_) async => r)).extractLabel(photo);

    test('sends the photo, key and model and forces read_label', () async {
      late http.Request seen;
      await build(
        MockClient((r) async {
          seen = r;
          return labelOk(labelInput());
        }),
      ).extractLabel(photo);

      expect(seen.headers['x-api-key'], 'test-key');
      final body = jsonDecode(seen.body) as Map<String, dynamic>;
      expect(body['model'], 'claude-sonnet-5-5');
      expect(body['tool_choice'], {'type': 'tool', 'name': 'read_label'});
      expect((body['tools'] as List).single['name'], 'read_label');
      final content =
          (body['messages'] as List).single['content'] as List<dynamic>;
      final image = content.firstWhere((b) => b['type'] == 'image');
      expect(image['source']['data'], base64Encode(photo));
      expect(image['source']['media_type'], 'image/jpeg');
      final text = promptOf(seen);
      expect(text, contains('label'));
      expect(text, contains('per 100 g'));
    });

    test('parses per-serving values', () async {
      final f = await read(labelOk(labelInput()));
      expect(f.name, 'Oat bar');
      expect(f.servingGrams, 30);
      expect(f.kcal, 120);
      expect(f.proteinG, 3);
      expect(f.carbsG, 20.5);
      expect(f.fatG, 4);
    });

    test('no serving size falls back to 100 g', () async {
      final f = await read(labelOk(labelInput(servingGrams: null)));
      expect(f.servingGrams, 100);
      expect(f.kcal, 120);
    });

    test('a zero serving size also falls back to 100 g', () async {
      final f = await read(labelOk(labelInput(servingGrams: 0)));
      expect(f.servingGrams, 100);
    });

    final bad = <String, http.Response Function()>{
      'no tool call': () => ok(toolUse: false),
      'the wrong tool': () => labelOk(labelInput(), tool: 'log_meal'),
      'marked unreadable': () =>
          labelOk(labelInput(extra: {'readable': false})),
      'missing kcal': () => labelOk(labelInput(kcal: null)),
      'kcal as text': () => labelOk(labelInput(kcal: 'lots')),
      'zero kcal': () => labelOk(labelInput(kcal: 0)),
      'negative protein': () => labelOk(labelInput(extra: {'protein_g': -1})),
      'empty name': () => labelOk(labelInput(extra: {'name': '  '})),
      'input is not an object': () => labelOk({'x': 1}..['name'] = 5),
    };
    for (final e in bad.entries) {
      test('${e.key} is a bad response', () async {
        await expectLater(
          read(e.value()),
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

    test('shared error handling: 401 is an invalid key', () async {
      await expectLater(
        read(http.Response('{}', 401)),
        throwsA(
          isA<EstimatorException>().having(
            (x) => x.kind,
            'kind',
            EstimatorError.invalidKey,
          ),
        ),
      );
    });
  });

  group('estimateFood (B5)', () {
    Map<String, Object?> foodInput({
      Object? isFood = true,
      Object? kcal = 250,
      Object? unit = 'slice',
    }) => {
      'is_food': isFood,
      'name': 'Pizza margherita',
      'serving_grams': 120,
      'unit_label': ?unit,
      'kcal': kcal,
      'protein_g': 11,
      'carbs_g': 30.5,
      'fat_g': 9,
    };

    http.Response ok(Map<String, Object?> input, {String? tool}) =>
        http.Response(
          jsonEncode({
            'content': [
              {
                'type': 'tool_use',
                'id': 'tu_1',
                'name': tool ?? 'estimate_food',
                'input': input,
              },
            ],
            'usage': {'input_tokens': 900, 'output_tokens': 60},
          }),
          200,
        );

    Future<FoodEstimate> run(http.Response r) =>
        build(MockClient((_) async => r)).estimateFood(photo);

    test('sends the photo and forces a single-food tool', () async {
      late http.Request seen;
      await build(
        MockClient((r) async {
          seen = r;
          return ok(foodInput());
        }),
      ).estimateFood(photo);
      final body = jsonDecode(seen.body) as Map<String, dynamic>;
      expect(body['tool_choice'], {'type': 'tool', 'name': 'estimate_food'});
      expect((body['tools'] as List).single['name'], 'estimate_food');
      final content =
          (body['messages'] as List).single['content'] as List<dynamic>;
      final image = content.firstWhere((b) => b['type'] == 'image');
      expect(image['source']['data'], base64Encode(photo));
      expect(promptOf(seen), contains('ONE portion'));
    });

    test('parses one portion', () async {
      final f = await run(ok(foodInput()));
      expect(f.name, 'Pizza margherita');
      expect(f.servingGrams, 120);
      expect(f.unitLabel, 'slice');
      expect(f.kcal, 250);
      expect(f.proteinG, 11);
      expect(f.carbsG, 30.5);
      expect(f.fatG, 9);
    });

    test('a missing unit label falls back to portion', () async {
      expect((await run(ok(foodInput(unit: null)))).unitLabel, 'portion');
    });

    for (final c in {
      'not a food': ok(foodInput(isFood: false)),
      'zero kcal': ok(foodInput(kcal: 0)),
      'negative kcal': ok(foodInput(kcal: -5)),
      'text kcal': ok(foodInput(kcal: 'lots')),
      'wrong tool': ok(foodInput(), tool: 'read_label'),
    }.entries) {
      test('${c.key} is an unreadable photo', () async {
        await expectLater(
          run(c.value),
          throwsA(
            isA<EstimatorException>()
                .having((e) => e.kind, 'kind', EstimatorError.badResponse)
                .having((e) => e.message, 'message', contains('food')),
          ),
        );
      });
    }
  });
}
