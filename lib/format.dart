/// One decimal at most, no trailing ".0" (365, 4.1, 0.5).
String fmt(double v) {
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// Calories are shown as whole numbers: a decimal on 1273 kcal is noise.
String fmtKcal(double kcal) => kcal.round().toString();

/// Grams keep one decimal only under 10 (4.1 g, 35 g), no trailing ".0".
String fmtGrams(double g) => g.abs() < 10 ? fmt(g) : g.round().toString();
