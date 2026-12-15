import 'package:flutter_test/flutter_test.dart';
import 'package:app_pasos/utils/plate_calculator.dart';

void main() {
  test('100 kg con barra de 20: 25 + 15 por lado', () {
    final r = calculatePlates(100);
    expect(r.perSide, [25, 15]);
    expect(r.loadedKg, 100);
    expect(r.exact, isTrue);
  });

  test('usa los discos pequeños: 62,5 kg = 20 + 1,25 por lado', () {
    final r = calculatePlates(62.5);
    expect(r.perSide, [20, 1.25]);
    expect(r.exact, isTrue);
  });

  test('igual o menos que la barra: solo barra', () {
    expect(calculatePlates(20).barOnly, isTrue);
    expect(calculatePlates(15).perSide, isEmpty);
  });

  test('sin combinación exacta avisa lo que falta', () {
    final r = calculatePlates(21);
    expect(r.perSide, isEmpty);
    expect(r.loadedKg, 20);
    expect(r.missingKg, closeTo(1, 0.001));
    expect(r.exact, isFalse);
  });

  test('barra y discos configurables', () {
    final r = calculatePlates(35, barKg: 15, plates: const [10, 5]);
    expect(r.perSide, [10]);
    expect(r.exact, isTrue);
  });
}
