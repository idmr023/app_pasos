import 'package:app_pasos/screens/run_features/outings/club_outings_screen.dart';
import 'package:app_pasos/screens/run_features/outings/outing_detail_screen.dart';
import 'package:app_pasos/screens/run_features/outings/outing_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ventanas de check-in (iguales al backend)', () {
    final start = DateTime(2026, 12, 15, 6);
    test('corredor: de 1 h antes a 3 h después', () {
      expect(outingCheckinOpen(start, start.subtract(const Duration(minutes: 61))), isFalse);
      expect(outingCheckinOpen(start, start.subtract(const Duration(minutes: 60))), isTrue);
      expect(outingCheckinOpen(start, start.add(const Duration(hours: 3))), isTrue);
      expect(outingCheckinOpen(start, start.add(const Duration(hours: 3, minutes: 1))), isFalse);
    });
    test('organizador: hasta 7 días después', () {
      expect(outingRollCallOpen(start, start.add(const Duration(days: 6))), isTrue);
      expect(outingRollCallOpen(start, start.add(const Duration(days: 8))), isFalse);
    });
  });

  test('ruta y ubicación desde JSON', () {
    expect(routeFromJson([
      [-12.1, -77.0],
      [-12.2, -77.1],
      [1],
    ]).length, 2);
    expect(routeFromJson(null), isEmpty);
    expect(locationFromJson({'lat': -12.1, 'lng': -77}), isNotNull);
    expect(locationFromJson({'lat': -12.1}), isNull);
  });

  testWidgets('OutingTile muestra cupo, grupo propio y cancelada', (tester) async {
    final date = DateTime.now().add(const Duration(days: 2)).toUtc().toIso8601String();
    Future<void> pump(Map o) => tester.pumpWidget(
      MaterialApp(home: Scaffold(body: OutingTile(o: o, onTap: () {}))),
    );
    await pump({
      'title': 'Rodaje martes',
      'date': date,
      'meetingPoint': 'Parque Kennedy',
      'capacity': 20,
      'attendees': 14,
      'checkins': 0,
      'distanceKm': 8,
      'paceGroups': ['5:30', '6:30'],
      'going': true,
      'myPaceGroup': '5:30',
      'recurring': true,
    });
    expect(find.text('Rodaje martes'), findsOneWidget);
    expect(find.textContaining('14/20 van'), findsOneWidget);
    expect(find.textContaining('8.0 km'), findsOneWidget);
    expect(find.text('Voy · 5:30'), findsOneWidget);
    expect(find.byIcon(Icons.repeat), findsOneWidget);

    await pump({'title': 'Fondo', 'date': date, 'attendees': 3, 'cancelled': true});
    expect(find.text('Cancelada'), findsOneWidget);
  });
}
