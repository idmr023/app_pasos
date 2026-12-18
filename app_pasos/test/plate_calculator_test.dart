import 'package:flutter_test/flutter_test.dart';
import 'package:app_pasos/utils/plate_calculator.dart';

void main() {
  test('100 kg con barra de 20: 25 + 15 por lado', () {
    final r = calculatePlates(100);
    expect(r.perSide, [25, 15]);
    expect(r.loadedKg, 100);
    expect(r.exact, isTrue);
  });

  test('usa el disco más chico: 65 kg = 20 + 2,5 por lado', () {
    final r = calculatePlates(65);
    expect(r.perSide, [20, 2.5]);
    expect(r.exact, isTrue);
  });

  test('no hay disco de 1,25 kg: 62,5 kg carga 60 y avisa que faltan 2,5', () {
    final r = calculatePlates(62.5);
    expect(r.perSide, [20]);
    expect(r.loadedKg, 60);
    expect(r.missingKg, closeTo(2.5, 0.001));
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

  test('en libras: 135 lb con barra de 45 = un disco de 45 por lado', () {
    final r = calculatePlates(135, barKg: kDefaultBarLb, plates: kStandardPlatesLb);
    expect(r.perSide, [45]);
    expect(r.exact, isTrue);
  });

  test('en libras: 225 = 45 + 45, y 185 = 45 + 25 por lado', () {
    expect(calculatePlates(225, barKg: 45, plates: kStandardPlatesLb).perSide, [45, 45]);
    expect(calculatePlates(185, barKg: 45, plates: kStandardPlatesLb).perSide, [45, 25]);
  });

  test('en libras avisa lo que falta (132,3 lb = 60 kg)', () {
    final r = calculatePlates(132.3, barKg: 45, plates: kStandardPlatesLb);
    expect(r.perSide, [35, 5, 2.5]);
    expect(r.loadedKg, 130);
    expect(r.missingKg, closeTo(2.3, 0.001));
  });

  test('barra y discos configurables', () {
    final r = calculatePlates(35, barKg: 15, plates: const [10, 5]);
    expect(r.perSide, [10]);
    expect(r.exact, isTrue);
  });
}
