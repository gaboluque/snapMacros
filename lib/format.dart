/// One decimal at most, no trailing ".0" (365, 4.1, 0.5).
String fmt(double v) {
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}
