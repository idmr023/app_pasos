import 'package:app_pasos/screens/coach/coach_common.dart';
import 'package:app_pasos/screens/coach/marathon_coach_screen.dart';
import 'package:app_pasos/screens/coach/runner_profile_screen.dart';
import 'package:app_pasos/screens/coach/weekly_checkin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w)));

void main() {
  group('coach_common', () {
    test('mondayKey devuelve el lunes de la semana', () {
      expect(mondayKey(DateTime(2027, 4, 2)), '2027-03-29'); // viernes
      expect(mondayKey(DateTime(2027, 3, 29)), '2027-03-29'); // lunes
      expect(mondayKey(DateTime(2027, 4, 4)), '2027-03-29'); // domingo
      expect(mondayKey(DateTime(2027, 1, 1)), '2026-12-28'); // cruza de año
    });

    test('ritmos y marcas', () {
      expect(isPace('7:30'), isTrue);
      expect(isPace('7:75'), isFalse);
      expect(isPace('siete'), isFalse);
      expect(isTimeMark('2:23:02'), isTrue);
      expect(isTimeMark('25:30'), isTrue);
      expect(isTimeMark('5:50/km'), isTrue);
      expect(isTimeMark('2h23'), isFalse);
    });

    test('veredictos, riesgo y dolor', () {
      expect(verdictStyle('bajar').$1, 'BAJAR');
      expect(verdictStyle('no-entrenar').$1, 'NO ENTRENAR');
      expect(verdictStyle(null).$1, 'SIN CHECK-IN');
      expect(riskLabelEs('high'), 'alto');
      expect(sessionTypeEs('quality'), 'calidad');
      expect(dayKindLabel('long'), 'Fondo largo');
      expect(painColor(4), painColor(9));
      expect(painColor(0) == painColor(4), isFalse);
    });
  });

  group('perfil', () {
    test('normalizeProfile limpia metadatos y rellena listas', () {
      final p = normalizeProfile({
        '_id': 'x',
        'user': 'u',
        '__v': 0,
        'city': 'Lima',
        'injuries': [
          {'zone': 'Rodilla', 'side': 'derecha'}
        ],
        'lessons': ['No salir rápido'],
      });
      expect(p.containsKey('_id'), isFalse);
      expect(p.containsKey('user'), isFalse);
      expect(p['marks'], isEmpty);
      expect(p['goal'], isA<Map>());
      expect((p['injuries'] as List).first['zone'], 'Rodilla');
      expect(p['lessons'], ['No salir rápido']);
    });

    test('semana tipo por defecto y títulos de lesión', () {
      final t = defaultWeekTemplate();
      expect(t.length, 7);
      expect(t[6]['kind'], 'long');
      expect(t[2]['kind'], 'quality');
      expect(injuryTitle({'zone': 'Rodilla', 'side': 'derecha'}), 'Rodilla derecha');
      expect(injuryTitle({'zone': 'Tobillo', 'side': 'na'}), 'Tobillo');
      expect(injuryStatusLabel('resolved'), 'Superada');
    });
  });

  group('widgets', () {
    testWidgets('GoalHeader muestra carrera y semanas restantes', (tester) async {
      final race = DateTime.now().add(const Duration(days: 70));
      await tester.pumpWidget(_wrap(GoalHeader(profile: {
        'goal': {'raceName': 'Maratón de prueba', 'raceDate': race.toIso8601String(), 'targetMin': '5:00', 'targetMax': '5:15'}
      }, plan: null)));
      expect(find.text('Maratón de prueba'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.textContaining('5:00–5:15'), findsOneWidget);
    });

    testWidgets('GoalHeader sin perfil invita a completarlo', (tester) async {
      await tester.pumpWidget(_wrap(const GoalHeader(profile: null, plan: null)));
      expect(find.textContaining('completa tu perfil'), findsOneWidget);
    });

    testWidgets('RunningLogChart dibuja con 2+ semanas', (tester) async {
      await tester.pumpWidget(_wrap(const RunningLogChart(checkins: [
        {
          'weekStart': '2027-01-04',
          'sleepAvg': 5,
          'pains': [
            {'label': 'Rodilla', 'level': 2}
          ]
        },
        {
          'weekStart': '2027-01-11',
          'sleepAvg': 6,
          'pains': [
            {'label': 'Rodilla', 'level': 1}
          ]
        },
      ])));
      expect(find.text('Dolor y sueño'), findsOneWidget);
      expect(find.text('Rodilla'), findsOneWidget);
    });

    testWidgets('CoachReplyCard muestra la respuesta del coach', (tester) async {
      await tester.pumpWidget(_wrap(const CoachReplyCard(verdict: 'seguir', reply: '1. SEGUIR: carga en rango.\n2. Cambios de la semana: Ninguno.\n3. Vigila: no salgas rápido.')));
      expect(find.textContaining('SEGUIR'), findsWidgets);
    });
  });
}
