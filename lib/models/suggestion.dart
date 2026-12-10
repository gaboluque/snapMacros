import 'meal.dart';

/// One meal idea from Claude. Macros are for the whole suggested meal.
class Suggestion {
  const Suggestion({
    required this.name,
    required this.why,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.ingredients,
    required this.steps,
  });

  final String name;

  /// One line, e.g. "adds 35 g protein".
  final String why;
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;

  /// Each entry carries its quantity, e.g. "150 g chicken breast".
  final List<String> ingredients;

  /// Empty when the idea is a dish picked from a menu.
  final List<String> steps;

  /// Text for the Log a meal screen: "Name: ingredient, ingredient".
  String get logText => '$name: ${ingredients.join(', ')}';
}

/// What has been eaten so far today.
class MacroTotals {
  const MacroTotals({
    this.kcal = 0,
    this.proteinG = 0,
    this.carbsG = 0,
    this.fatG = 0,
  });

  factory MacroTotals.of(Iterable<Meal> meals) {
    double sum(double Function(Meal) f) => meals.fold(0.0, (a, m) => a + f(m));
    return MacroTotals(
      kcal: sum((m) => m.kcal),
      proteinG: sum((m) => m.proteinG),
      carbsG: sum((m) => m.carbsG),
      fatG: sum((m) => m.fatG),
    );
  }

  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
}
