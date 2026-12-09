import 'package:flutter_test/flutter_test.dart';
import 'package:snap_macros/format.dart';

void main() {
  test('fmtGrams keeps one decimal only under 10', () {
    expect(fmtGrams(35.6), '36');
    expect(fmtGrams(9.5), '9.5');
    expect(fmtGrams(9.96), '10');
    expect(fmtGrams(4.14), '4.1');
  });

  test('fmtKcal rounds to a whole number', () {
    expect(fmtKcal(1273.1), '1273');
  });
}
