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
}) => MacroEstimator(
  client: client,
  apiKey: () async => key,
  model: () async => 'claude-sonnet-5-5',
  delay: (d) async => delays?.add(d),
  timeout: timeout,
  onUsage: (u) => usages?.add(u),
);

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
}
