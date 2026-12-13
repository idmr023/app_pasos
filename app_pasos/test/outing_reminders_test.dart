import 'package:app_pasos/services/outing_reminders.dart';
import 'package:flutter_test/flutter_test.dart';

Map _o(String id, DateTime local, {String where = 'Parque Kennedy'}) => {
      '_id': id,
      'club': 'c1',
      'clubName': 'Runners Lima',
      'title': 'Fondo',
      'meetingPoint': where,
      'date': local.toUtc().toIso8601String(),
    };

void main() {
  final now = DateTime(2026, 12, 10, 12);

  test('salida madrugadora: aviso la noche anterior a las 20:00 y 1 h antes', () {
    final r = buildOutingReminders([_o('a', DateTime(2026, 12, 12, 6, 30))], now);
    expect(r.map((x) => x.when), [DateTime(2026, 12, 11, 20), DateTime(2026, 12, 12, 5, 30)]);
    expect(r.first.title, contains('Mañana'));
    expect(r.first.body, contains('06:30 en Parque Kennedy'));
    expect(r.last.payload, 'outing:c1:a');
    expect(r.map((x) => x.id), [5000, 5001]);
  });

  test('salida de la tarde: 2 h antes y 1 h antes; ids no chocan', () {
    final r = buildOutingReminders([
      _o('a', DateTime(2026, 12, 12, 6)),
      _o('b', DateTime(2026, 12, 13, 18, 0), where: ''),
    ], now);
    final b = r.where((x) => x.payload.endsWith(':b')).toList();
    expect(b.map((x) => x.when), [DateTime(2026, 12, 13, 16), DateTime(2026, 12, 13, 17)]);
    expect(b.first.title, contains('Hoy'));
    expect(b.first.body, isNot(contains(' en ')));
    expect(r.map((x) => x.id).toSet().length, r.length);
  });

  test('omite los avisos que ya pasaron y fechas inválidas', () {
    // Sale hoy a las 12:30: el de 2 h antes (10:30) ya pasó; el de 1 h antes (11:30) también.
    expect(buildOutingReminders([_o('a', DateTime(2026, 12, 10, 12, 30))], now), isEmpty);
    // Sale mañana 7:00 pero ya son las 20:30 → solo queda el de 1 h antes.
    final late = buildOutingReminders([_o('a', DateTime(2026, 12, 11, 7))], DateTime(2026, 12, 10, 20, 30));
    expect(late.single.when, DateTime(2026, 12, 11, 6));
    expect(buildOutingReminders([{'date': 'x'}], now), isEmpty);
  });
}
