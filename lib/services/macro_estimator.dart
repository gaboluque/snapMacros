import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../format.dart';
import '../models/meal.dart';
import '../models/suggestion.dart';
import 'app_config.dart';
import 'food_store.dart';

enum EstimatorError {
  busy,
  invalidKey,
  badResponse,
  timeout,
  network,
  server,

  /// 400/413: Claude refused the request itself (e.g. an oversized image).
  rejected,

  /// 403: the key is valid but not allowed to do this.
  forbidden,
}

class EstimatorException implements Exception {
  const EstimatorException(this.kind, this.message);
  final EstimatorError kind;
  final String message;
}

class TokenUsage {
  const TokenUsage({required this.inputTokens, required this.outputTokens});
  final int inputTokens;
  final int outputTokens;
}

/// Per-serving values read off a nutrition label.
class LabelFood {
  const LabelFood({
    required this.name,
    required this.servingGrams,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });
  final String name;
  final double servingGrams;
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
}

/// One portion of a food, estimated from a photo of the food itself.
class FoodEstimate {
  const FoodEstimate({
    required this.name,
    required this.servingGrams,
    required this.unitLabel,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });
  final String name;
  final double servingGrams;
  final String unitLabel;
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
}

Future<void> _defaultDelay(Duration d) => Future<void>.delayed(d);
void _ignoreUsage(TokenUsage usage) {}

/// One Messages API call with the forced `log_meal` tool.
class MacroEstimator {
  MacroEstimator({
    required this.client,
    required this.apiKey,
    required this.model,
    this.delay = _defaultDelay,
    this.timeout = const Duration(seconds: 30),
    this.onUsage = _ignoreUsage,
    this.foods,
  });

  /// Source of the "Known foods" prompt block; null or empty omits it.
  final FoodStore? foods;

  final http.Client client;
  final Future<String?> Function() apiKey;
  final Future<String> Function() model;

  /// Waits between the two attempts on 429/529 (2 s in production).
  final Future<void> Function(Duration) delay;
  final Duration timeout;

  /// Called with the token usage of every successful response.
  final void Function(TokenUsage) onUsage;

  static final _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');

  static const _numberProps = <String, Map<String, Object>>{
    'quantity': {'type': 'number', 'description': 'Amount in unit_label'},
    'grams': {'type': 'number', 'description': 'Total grams of this item'},
    'kcal': {'type': 'number'},
    'protein_g': {'type': 'number'},
    'carbs_g': {'type': 'number'},
    'fat_g': {'type': 'number'},
    'fiber_g': {'type': 'number'},
    'sugar_g': {'type': 'number'},
  };

  // Deviation from the handoff schema (per-item macros), see the ticket.
  static final _tool = <String, Object>{
    'name': 'log_meal',
    'description': 'Estimated nutrition for the pictured meal',
    'input_schema': {
      'type': 'object',
      'properties': {
        'name': {'type': 'string'},
        'items': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'food': {'type': 'string'},
              'unit_label': {
                'type': 'string',
                'description': 'Natural unit for one portion, e.g. bowl, slice',
              },
              ..._numberProps,
            },
            'required': [
              'food',
              'quantity',
              'unit_label',
              'grams',
              'kcal',
              'protein_g',
              'carbs_g',
              'fat_g',
            ],
          },
        },
        'confidence': {
          'type': 'string',
          'enum': ['low', 'medium', 'high'],
        },
        'assumptions': {'type': 'string', 'description': 'One line'},
      },
      'required': ['name', 'items', 'confidence'],
    },
  };

  static String _prompt(
    String? note,
    List<MealItem>? currentItems,
    List<FoodEntry> known, {
    required bool hasPhoto,
  }) {
    final buffer = StringBuffer(
      hasPhoto
          ? 'Estimate the nutrition for the meal in this photo. Identify each '
                'component and estimate its weight in grams, using plates, '
                'cutlery or hands for scale. Include likely cooking oil and '
                'sauces. '
          : 'Estimate the nutrition for the meal described in the user note '
                '(there is no photo). Identify each component and estimate '
                'its weight in grams from the description; include likely '
                'cooking oil and sauces unless the note rules them out. ',
    );
    buffer.write(
      'For each item give a quantity in a natural unit (unit_label) plus its '
      'grams, kcal and macros for that quantity. If the user note gives '
      'weights or ingredients, trust it${hasPhoto ? ' over the photo' : ''}. '
      'Totals are the sum of the items.',
    );
    if (currentItems != null && currentItems.isNotEmpty) {
      buffer.write(
        ' The user already reviewed an earlier estimate and edited it; these '
        'are the current items, correct them according to the note: '
        '${jsonEncode(currentItems.map((i) => i.toJson()).toList())}.',
      );
    }
    if (known.isNotEmpty) {
      buffer.write(
        '\nKnown foods (user-verified values per portion):\n'
        '${known.map(_foodLine).join('\n')}\n'
        'Prefer these values when the meal has the same food, and still '
        'report any new foods you see.\n',
      );
    }
    final trimmed = note?.trim();
    buffer.write(
      ' User note: ${trimmed == null || trimmed.isEmpty ? 'none' : trimmed}',
    );
    return buffer.toString();
  }

  static String _foodLine(FoodEntry f) =>
      '- ${f.name}: 1 ${f.unitLabel} = ${fmt(f.gramsPerPortion)} g, '
      '${fmt(f.kcal)} kcal, P ${fmt(f.proteinG)} / C ${fmt(f.carbsG)} / '
      'F ${fmt(f.fatG)}';

  /// [jpegBytes] is null for a text-only meal: no image block is sent and the
  /// prompt asks for an estimate from the note alone.
  ///
  /// [currentItems] are the user's edited items, sent as context on
  /// "Re-analyze with a note".
  Future<Meal> estimate(
    Uint8List? jpegBytes, {
    String? note,
    List<MealItem>? currentItems,
  }) async {
    final known = await foods?.promptFoods() ?? const <FoodEntry>[];
    final response = await _send({
      'model': await model(),
      'max_tokens': 1024,
      'tools': [_tool],
      'tool_choice': {'type': 'tool', 'name': 'log_meal'},
      'messages': [
        {
          'role': 'user',
          'content': [
            if (jpegBytes != null)
              {
                'type': 'image',
                'source': {
                  'type': 'base64',
                  'media_type': 'image/jpeg',
                  'data': base64Encode(jpegBytes),
                },
              },
            {
              'type': 'text',
              'text': _prompt(
                note,
                currentItems,
                known,
                hasPhoto: jpegBytes != null,
              ),
            },
          ],
        },
      ],
    });
    try {
      return _parse(response);
    } on TypeError {
      throw _badResponse;
    } on FormatException {
      throw _badResponse;
    } on ArgumentError {
      throw _badResponse; // unknown confidence value
    }
  }

  static const _labelTool = <String, Object>{
    'name': 'read_label',
    'description': 'Values printed on the nutrition label in the photo',
    'input_schema': {
      'type': 'object',
      'properties': {
        'readable': {
          'type': 'boolean',
          'description': 'False when no nutrition label can be read',
        },
        'name': {'type': 'string', 'description': 'Product name'},
        'serving_grams': {
          'type': 'number',
          'description':
              'Grams in one serving; omit when the label has no serving size',
        },
        'kcal': {'type': 'number'},
        'protein_g': {'type': 'number'},
        'carbs_g': {'type': 'number'},
        'fat_g': {'type': 'number'},
      },
      'required': ['name', 'kcal', 'protein_g', 'carbs_g', 'fat_g'],
    },
  };

  static const _labelPrompt =
      'Read the nutrition label in this photo. Give the product name, the '
      'grams in one serving, and kcal, protein, carbs and fat for ONE '
      'serving. If the label only lists values per 100 g and has no serving '
      'size, omit serving_grams and give the per 100 g values. Set readable '
      'to false if there is no legible nutrition label.';

  /// Reads one food off a nutrition label photo (already prepared for
  /// upload). The caller reviews the values before anything is saved.
  Future<LabelFood> extractLabel(Uint8List jpegBytes) async {
    final response = await _send({
      'model': await model(),
      'max_tokens': 512,
      'tools': [_labelTool],
      'tool_choice': {'type': 'tool', 'name': 'read_label'},
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': 'image/jpeg',
                'data': base64Encode(jpegBytes),
              },
            },
            {'type': 'text', 'text': _labelPrompt},
          ],
        },
      ],
    });
    try {
      return _parseLabel(response);
    } on TypeError {
      throw _unreadableLabel;
    }
  }

  static const _foodTool = <String, Object>{
    'name': 'estimate_food',
    'description': 'Nutrition of ONE portion of the single food in the photo',
    'input_schema': {
      'type': 'object',
      'properties': {
        'is_food': {
          'type': 'boolean',
          'description': 'False when the photo shows no food',
        },
        'name': {'type': 'string', 'description': 'Short name of the food'},
        'serving_grams': {
          'type': 'number',
          'description': 'Grams in the portion shown',
        },
        'unit_label': {
          'type': 'string',
          'description':
              'One word for a portion of it: slice, bowl, piece, cup, ...',
        },
        'kcal': {'type': 'number'},
        'protein_g': {'type': 'number'},
        'carbs_g': {'type': 'number'},
        'fat_g': {'type': 'number'},
      },
      'required': [
        'is_food',
        'name',
        'serving_grams',
        'kcal',
        'protein_g',
        'carbs_g',
        'fat_g',
      ],
    },
  };

  static const _foodPrompt =
      'The photo shows a single food or dish (not a label). Estimate it: a '
      'short name, the grams in the portion shown, a one-word unit for a '
      'portion (slice, bowl, piece, cup...), and kcal, protein, carbs and '
      'fat for ONE portion. Set is_food to false if there is no food.';

  /// Estimates one portion of the food in the photo (already prepared for
  /// upload). It is a guess: the caller shows it as such and the user edits
  /// the values before anything is saved.
  Future<FoodEstimate> estimateFood(Uint8List jpegBytes) async {
    final response = await _send({
      'model': await model(),
      'max_tokens': 512,
      'tools': [_foodTool],
      'tool_choice': {'type': 'tool', 'name': 'estimate_food'},
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': 'image/jpeg',
                'data': base64Encode(jpegBytes),
              },
            },
            {'type': 'text', 'text': _foodPrompt},
          ],
        },
      ],
    });
    try {
      return _parseFood(response);
    } on TypeError {
      throw _unreadableFood;
    }
  }

  static const _unreadableFood = EstimatorException(
    EstimatorError.badResponse,
    "Couldn't recognise a food in that photo, try another",
  );

  FoodEstimate _parseFood(Map<String, Object?> response) {
    final content = response['content'] as List<Object?>? ?? const [];
    final block = content
        .whereType<Map<String, Object?>>()
        .where((b) => b['type'] == 'tool_use' && b['name'] == 'estimate_food')
        .firstOrNull;
    if (block == null) throw _unreadableFood;
    final input = block['input']! as Map<String, Object?>;
    if (input['is_food'] == false) throw _unreadableFood;
    final name = (input['name']! as String).trim();
    if (name.isEmpty) throw _unreadableFood;
    double number(String k) {
      final v = input[k];
      if (v is! num || v < 0 || v.isNaN) throw _unreadableFood;
      return v.toDouble();
    }

    final kcal = number('kcal');
    final grams = number('serving_grams');
    if (kcal == 0 || grams == 0) throw _unreadableFood; // editor rejects 0
    final unit = input['unit_label'];
    return FoodEstimate(
      name: name,
      servingGrams: grams,
      unitLabel: unit is String && unit.trim().isNotEmpty
          ? unit.trim().toLowerCase()
          : 'portion',
      kcal: kcal,
      proteinG: number('protein_g'),
      carbsG: number('carbs_g'),
      fatG: number('fat_g'),
    );
  }

  static const _unreadableLabel = EstimatorException(
    EstimatorError.badResponse,
    "Couldn't read that label, try another photo",
  );

  LabelFood _parseLabel(Map<String, Object?> response) {
    final content = response['content'] as List<Object?>? ?? const [];
    final block = content
        .whereType<Map<String, Object?>>()
        .where((b) => b['type'] == 'tool_use' && b['name'] == 'read_label')
        .firstOrNull;
    if (block == null) throw _unreadableLabel;
    final input = block['input']! as Map<String, Object?>;
    if (input['readable'] == false) throw _unreadableLabel;

    final name = (input['name']! as String).trim();
    if (name.isEmpty) throw _unreadableLabel;
    double number(String k) {
      final v = input[k];
      if (v is! num || v < 0 || v.isNaN) throw _unreadableLabel;
      return v.toDouble();
    }

    final kcal = number('kcal');
    if (kcal == 0) throw _unreadableLabel; // the editor rejects 0 kcal too
    final serving = input['serving_grams'];
    return LabelFood(
      name: name,
      // Per-100 g-only labels carry no serving: the values are then per 100 g.
      servingGrams: serving is num && serving > 0 ? serving.toDouble() : 100,
      kcal: kcal,
      proteinG: number('protein_g'),
      carbsG: number('carbs_g'),
      fatG: number('fat_g'),
    );
  }

  static const _suggestTool = <String, Object>{
    'name': 'suggest_meals',
    'description': 'Exactly three meal ideas for the rest of the day',
    'input_schema': {
      'type': 'object',
      'properties': {
        'suggestions': {
          'type': 'array',
          'minItems': 3,
          'maxItems': 3,
          'items': {
            'type': 'object',
            'properties': {
              'name': {'type': 'string'},
              'why': {
                'type': 'string',
                'description': 'One line, e.g. "adds 35 g protein"',
              },
              'kcal': {'type': 'number'},
              'protein_g': {'type': 'number'},
              'carbs_g': {'type': 'number'},
              'fat_g': {'type': 'number'},
              'ingredients': {
                'type': 'array',
                'items': {'type': 'string'},
                'description': 'Each with its quantity, e.g. "150 g chicken"',
              },
              'steps': {
                'type': 'array',
                'items': {'type': 'string'},
                'description': 'Short steps; empty for a dish from a menu',
              },
            },
            'required': [
              'name',
              'why',
              'kcal',
              'protein_g',
              'carbs_g',
              'fat_g',
              'ingredients',
            ],
          },
        },
      },
      'required': ['suggestions'],
    },
  };

  static String _suggestPrompt({
    required MacroGoals goals,
    required MacroTotals totals,
    required List<Meal> meals,
    required List<FoodEntry> known,
    required String? note,
    required bool hasPhoto,
  }) {
    String goal(String label, int? v, double eaten, String unit) => v == null
        ? '$label: no goal (eaten ${fmt(eaten)} $unit)'
        : '$label: goal $v $unit, eaten ${fmt(eaten)} $unit';
    final b = StringBuffer(
      'Suggest exactly 3 meals for the user to eat next, fitting what is left '
      'of their daily targets. Each gets a one-line "why" that says what it '
      'adds (e.g. "adds 35 g protein"), estimated kcal, protein, carbs and '
      'fat for the whole meal, ingredients with quantities, and short steps. '
      'If the note or photo is a restaurant menu, pick dishes from it and '
      'leave steps empty. If it lists what the user has at home, cook from '
      'that. With no note or photo, suggest from the targets alone. '
      'Never shame the user for what they already ate.\n'
      'Daily targets and today so far:\n'
      '${goal('kcal', goals.kcal, totals.kcal, 'kcal')}\n'
      '${goal('protein', goals.proteinG, totals.proteinG, 'g')}\n'
      '${goal('carbs', goals.carbsG, totals.carbsG, 'g')}\n'
      '${goal('fat', goals.fatG, totals.fatG, 'g')}\n',
    );
    if (meals.isNotEmpty) {
      b.write("Today's meals:\n");
      for (final m in meals) {
        b.write(
          '- ${m.name}: ${m.items.map((i) => i.food).join(', ')} '
          '(${fmt(m.kcal)} kcal)\n',
        );
      }
    }
    if (known.isNotEmpty) {
      b.write(
        'Known foods (user-verified values per portion):\n'
        '${known.map(_foodLine).join('\n')}\n',
      );
    }
    final trimmed = note?.trim();
    b.write(hasPhoto ? 'A photo is attached. ' : '');
    b.write(
      'User note: ${trimmed == null || trimmed.isEmpty ? 'none' : trimmed}',
    );
    return b.toString();
  }

  static const _suggestions = 3;

  /// Three meal ideas for the rest of today; throws [EstimatorException] like
  /// [estimate]. Nothing is stored.
  Future<List<Suggestion>> suggest({
    required MacroGoals goals,
    required MacroTotals totals,
    required List<Meal> todaysMeals,
    String? note,
    Uint8List? jpegBytes,
  }) async {
    final known = await foods?.promptFoods() ?? const <FoodEntry>[];
    final response = await _send({
      'model': await model(),
      'max_tokens': 2048,
      'tools': [_suggestTool],
      'tool_choice': {'type': 'tool', 'name': 'suggest_meals'},
      'messages': [
        {
          'role': 'user',
          'content': [
            if (jpegBytes != null)
              {
                'type': 'image',
                'source': {
                  'type': 'base64',
                  'media_type': 'image/jpeg',
                  'data': base64Encode(jpegBytes),
                },
              },
            {
              'type': 'text',
              'text': _suggestPrompt(
                goals: goals,
                totals: totals,
                meals: todaysMeals,
                known: known,
                note: note,
                hasPhoto: jpegBytes != null,
              ),
            },
          ],
        },
      ],
    });
    try {
      return _parseSuggestions(response);
    } on TypeError {
      throw _badResponse;
    }
  }

  List<Suggestion> _parseSuggestions(Map<String, Object?> response) {
    final content = response['content'] as List<Object?>? ?? const [];
    final block = content
        .whereType<Map<String, Object?>>()
        .where((b) => b['type'] == 'tool_use' && b['name'] == 'suggest_meals')
        .firstOrNull;
    if (block == null) throw _badResponse;
    final input = block['input']! as Map<String, Object?>;
    final raw = input['suggestions']! as List<Object?>;
    if (raw.length != _suggestions) throw _badResponse;
    return raw.map((r) {
      final m = r! as Map<String, Object?>;
      double number(String k) {
        final v = m[k];
        if (v is! num || v < 0 || v.isNaN) throw _badResponse;
        return v.toDouble();
      }

      List<String> strings(String k) => (m[k] as List<Object?>? ?? const [])
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      final name = (m['name']! as String).trim();
      final ingredients = strings('ingredients');
      if (name.isEmpty || ingredients.isEmpty) throw _badResponse;
      return Suggestion(
        name: name,
        why: (m['why'] as String? ?? '').trim(),
        kcal: number('kcal'),
        proteinG: number('protein_g'),
        carbsG: number('carbs_g'),
        fatG: number('fat_g'),
        ingredients: ingredients,
        steps: strings('steps'),
      );
    }).toList();
  }

  /// Cheap call used by Settings "Test connection"; throws [EstimatorException].
  Future<void> testConnection() async {
    await _send({
      'model': await model(),
      'max_tokens': 1,
      'messages': [
        {'role': 'user', 'content': 'ping'},
      ],
    });
  }

  static const _badResponse = EstimatorException(
    EstimatorError.badResponse,
    "Couldn't read Claude's answer, try again",
  );

  Future<Map<String, Object?>> _send(Map<String, Object?> body) async {
    final key = await apiKey();
    if (key == null || key.isEmpty) {
      throw const EstimatorException(
        EstimatorError.invalidKey,
        'API key invalid',
      );
    }
    final encoded = jsonEncode(body);
    // One retry for anything transient: busy (429/529), server hiccups
    // (500/502/503), a timeout or a dropped connection.
    for (var attempt = 1; ; attempt++) {
      final retry = attempt == 1;
      final http.Response response;
      try {
        response = await client
            .post(
              _endpoint,
              headers: {
                'x-api-key': key,
                'anthropic-version': '2023-06-01',
                'content-type': 'application/json',
              },
              body: encoded,
            )
            .timeout(timeout);
      } on TimeoutException {
        if (retry) {
          await delay(const Duration(seconds: 2));
          continue;
        }
        throw const EstimatorException(
          EstimatorError.timeout,
          'Claude took too long, try again',
        );
      } on http.ClientException {
        if (retry) {
          await delay(const Duration(seconds: 2));
          continue;
        }
        throw const EstimatorException(
          EstimatorError.network,
          'No connection, try again',
        );
      }

      final status = response.statusCode;
      if (status == 429 || status == 529) {
        if (retry) {
          await delay(_retryAfter(response));
          continue;
        }
        throw const EstimatorException(EstimatorError.busy, 'Busy, try again');
      }
      if (const {500, 502, 503}.contains(status)) {
        if (retry) {
          await delay(_retryAfter(response));
          continue;
        }
        throw EstimatorException(
          EstimatorError.server,
          'Claude error (HTTP $status), try again',
        );
      }
      if (status == 401) {
        throw const EstimatorException(
          EstimatorError.invalidKey,
          'API key invalid',
        );
      }
      if (status == 403) {
        throw const EstimatorException(
          EstimatorError.forbidden,
          'This API key is not allowed to do that. Check its permissions.',
        );
      }
      if (status == 400 || status == 413) {
        throw const EstimatorException(
          EstimatorError.rejected,
          "Claude couldn't accept that request. Try a smaller or different photo.",
        );
      }
      if (status < 200 || status >= 300) {
        throw EstimatorException(
          EstimatorError.server,
          'Claude error (HTTP $status), try again',
        );
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        throw _badResponse;
      }
      if (decoded is! Map<String, Object?>) throw _badResponse;
      _reportUsage(decoded['usage']);
      return decoded;
    }
  }

  /// The server's `retry-after` (seconds), else 2 s; never more than 10 s so
  /// the user is not left waiting.
  static Duration _retryAfter(http.Response r) {
    final secs = int.tryParse(r.headers['retry-after'] ?? '');
    if (secs == null || secs < 0) return const Duration(seconds: 2);
    return Duration(seconds: secs > 10 ? 10 : secs);
  }

  void _reportUsage(Object? usage) {
    if (usage is! Map) return;
    final input = usage['input_tokens'];
    final output = usage['output_tokens'];
    if (input is! int || output is! int) return;
    final u = TokenUsage(inputTokens: input, outputTokens: output);
    developer.log('Claude usage: in=$input out=$output');
    onUsage(u);
  }

  Meal _parse(Map<String, Object?> response) {
    final content = response['content'] as List<Object?>? ?? const [];
    final block = content
        .whereType<Map<String, Object?>>()
        .where((b) => b['type'] == 'tool_use')
        .firstOrNull;
    if (block == null) throw _badResponse;
    final input = block['input']! as Map<String, Object?>;

    final rawItems = input['items']! as List<Object?>;
    if (rawItems.isEmpty) throw _badResponse;
    final items = rawItems.map((raw) {
      final m = raw! as Map<String, Object?>;
      for (final k in _numberProps.keys) {
        final v = m[k];
        if (v == null && (k == 'fiber_g' || k == 'sugar_g')) continue;
        if (v is! num || v < 0 || v.isNaN) throw _badResponse;
      }
      if ((m['quantity']! as num) == 0) throw _badResponse;
      return MealItem.fromJson(m);
    }).toList();

    final now = DateTime.now();
    return Meal(
      id: const Uuid().v4(),
      name: input['name']! as String,
      confidence: Confidence.values.byName(input['confidence']! as String),
      assumptions: input['assumptions'] as String? ?? '',
      type: defaultMealTypeFor(now),
      time: now,
      items: items,
    );
  }
}
