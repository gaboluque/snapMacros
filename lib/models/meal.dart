enum MealType { breakfast, lunch, dinner, snack }

enum Confidence { low, medium, high }

/// Before 10:30 breakfast, before 15:00 lunch, before 21:00 dinner, else snack.
MealType defaultMealTypeFor(DateTime time) {
  final minutes = time.hour * 60 + time.minute;
  if (minutes < 10 * 60 + 30) return MealType.breakfast;
  if (minutes < 15 * 60) return MealType.lunch;
  if (minutes < 21 * 60) return MealType.dinner;
  return MealType.snack;
}

/// One food in a meal. Macros are for the current [quantity] of [unitLabel].
class MealItem {
  const MealItem({
    required this.food,
    required this.quantity,
    required this.unitLabel,
    required this.grams,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    this.fiberG,
    this.sugarG,
  });

  final String food;
  final double quantity;
  final String unitLabel;

  /// Total grams at the current [quantity].
  final double grams;
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double? fiberG;
  final double? sugarG;

  /// Grams in one portion (grams / quantity).
  double get gramsPerPortion => quantity == 0 ? 0 : grams / quantity;

  /// Same item at [quantity] portions; grams and every macro scale
  /// proportionally to the current values.
  MealItem withQuantity(double quantity) {
    // A zero quantity has no ratio to scale from; the estimator rejects it.
    final f = this.quantity == 0 ? 1.0 : quantity / this.quantity;
    return _scaled(f, quantity);
  }

  /// Same item at [grams] grams (converted with [gramsPerPortion]).
  MealItem withGrams(double grams) {
    final perPortion = gramsPerPortion;
    if (perPortion == 0) return this;
    return withQuantity(grams / perPortion);
  }

  MealItem _scaled(double f, double newQuantity) => MealItem(
    food: food,
    quantity: newQuantity,
    unitLabel: unitLabel,
    grams: grams * f,
    kcal: kcal * f,
    proteinG: proteinG * f,
    carbsG: carbsG * f,
    fatG: fatG * f,
    fiberG: fiberG == null ? null : fiberG! * f,
    sugarG: sugarG == null ? null : sugarG! * f,
  );

  Map<String, Object?> toJson() => {
    'food': food,
    'quantity': quantity,
    'unit_label': unitLabel,
    'grams': grams,
    'kcal': kcal,
    'protein_g': proteinG,
    'carbs_g': carbsG,
    'fat_g': fatG,
    'fiber_g': fiberG,
    'sugar_g': sugarG,
  };

  factory MealItem.fromJson(Map<String, Object?> json) => MealItem(
    food: json['food']! as String,
    quantity: (json['quantity']! as num).toDouble(),
    unitLabel: json['unit_label']! as String,
    grams: (json['grams']! as num).toDouble(),
    kcal: (json['kcal']! as num).toDouble(),
    proteinG: (json['protein_g']! as num).toDouble(),
    carbsG: (json['carbs_g']! as num).toDouble(),
    fatG: (json['fat_g']! as num).toDouble(),
    fiberG: (json['fiber_g'] as num?)?.toDouble(),
    sugarG: (json['sugar_g'] as num?)?.toDouble(),
  );
}

/// The single meal shape shared by estimator, repository and Health Connect.
class Meal {
  const Meal({
    required this.id,
    required this.name,
    required this.confidence,
    required this.assumptions,
    required this.type,
    required this.time,
    required this.items,
    this.synced = false,
    this.version = 0,
    this.thumbnailPath,
  });

  /// Also the Health Connect `clientRecordId`.
  final String id;
  final String name;
  final Confidence confidence;
  final String assumptions;
  final MealType type;
  final DateTime time;
  final List<MealItem> items;
  final bool synced;

  /// Bumped on every overwrite; sent as `clientRecordVersion`.
  final int version;
  final String? thumbnailPath;

  // Totals are always the sum of items.
  double get kcal => items.fold(0.0, (a, i) => a + i.kcal);
  double get proteinG => items.fold(0.0, (a, i) => a + i.proteinG);
  double get carbsG => items.fold(0.0, (a, i) => a + i.carbsG);
  double get fatG => items.fold(0.0, (a, i) => a + i.fatG);

  /// Null when no item has fiber.
  double? get fiberG => _sumOptional((i) => i.fiberG);

  /// Null when no item has sugar.
  double? get sugarG => _sumOptional((i) => i.sugarG);

  double? _sumOptional(double? Function(MealItem) pick) {
    final values = items.map(pick).whereType<double>();
    return values.isEmpty ? null : values.fold<double>(0, (a, v) => a + v);
  }

  Meal copyWith({
    String? name,
    Confidence? confidence,
    String? assumptions,
    MealType? type,
    DateTime? time,
    List<MealItem>? items,
    bool? synced,
    int? version,
    String? thumbnailPath,
  }) => Meal(
    id: id,
    name: name ?? this.name,
    confidence: confidence ?? this.confidence,
    assumptions: assumptions ?? this.assumptions,
    type: type ?? this.type,
    time: time ?? this.time,
    items: items ?? this.items,
    synced: synced ?? this.synced,
    version: version ?? this.version,
    thumbnailPath: thumbnailPath ?? this.thumbnailPath,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'confidence': confidence.name,
    'assumptions': assumptions,
    'type': type.name,
    'time': time.toIso8601String(),
    'items': items.map((i) => i.toJson()).toList(),
    'synced': synced,
    'version': version,
    'thumbnail_path': thumbnailPath,
  };

  factory Meal.fromJson(Map<String, Object?> json) => Meal(
    id: json['id']! as String,
    name: json['name']! as String,
    confidence: Confidence.values.byName(json['confidence']! as String),
    assumptions: json['assumptions']! as String,
    type: MealType.values.byName(json['type']! as String),
    time: DateTime.parse(json['time']! as String),
    items: (json['items']! as List<Object?>)
        .map((i) => MealItem.fromJson((i! as Map).cast<String, Object?>()))
        .toList(),
    synced: json['synced']! as bool,
    version: json['version']! as int,
    thumbnailPath: json['thumbnail_path'] as String?,
  );
}
