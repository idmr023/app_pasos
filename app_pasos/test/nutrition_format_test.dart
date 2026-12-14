import 'package:app_pasos/screens/nutrition/nutrition_screen.dart';
import 'package:app_pasos/screens/nutrition/race_fuel_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseRaceTime: h:mm o minutos', () {
    expect(parseRaceTime('3:45'), 225);
    expect(parseRaceTime('1h05'), 65);
    expect(parseRaceTime('50'), 50);
    expect(parseRaceTime('3:75'), isNull);
    expect(parseRaceTime('rápido'), isNull);
    expect(fmtRaceTime(225), '3:45');
  });

  test('sameMeal: mismo texto (sin mayúsculas) y mismo momento', () {
    expect(sameMeal({'text': 'Avena ', 'kind': 'desayuno'}, {'text': 'avena', 'kind': 'desayuno'}), isTrue);
    expect(sameMeal({'text': 'Avena', 'kind': 'desayuno'}, {'text': 'Avena', 'kind': 'cena'}), isFalse);
  });
}
