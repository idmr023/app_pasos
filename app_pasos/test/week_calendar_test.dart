import 'package:app_pasos/screens/run_features/week_calendar_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _week(String monday, {bool empty = false}) {
  final start = DateTime.parse('${monday}T12:00:00Z');
  final days = [
    for (var i = 0; i < 7; i++)
      <String, dynamic>{
        'date': start.add(Duration(days: i)).toIso8601String().substring(0, 10),
        'rest': i == 6,
        'items': <Map<String, dynamic>>[],
      },
  ];
  if (!empty) {
    (days[0]['items'] as List).add({
      'kind': 'gym', 'status': 'done', 'title': 'Pierna', 'km': 0, 'durationSec': 3900, 'at': '${monday}T23:00:00Z',
      'ref': {'type': 'workout', 'id': 'w1'},
      'exercises': [{'name': 'Sentadilla', 'sets': 4, 'reps': '8', 'weightKg': 60}],
    });
    (days[1]['items'] as List).add({
      'kind': 'run', 'status': 'done', 'title': 'Rodaje', 'km': 8, 'durationSec': 2880, 'at': null, 'ref': {'type': 'plan'},
    });
    (days[5]['items'] as List).add({
      'kind': 'run', 'status': 'planned', 'title': 'Tirada larga', 'km': 18, 'durationSec': 0, 'at': null, 'ref': {'type': 'plan'},
    });
  }
  return {
    'today': '2026-12-17',
    'days': days,
    'totals': {'done': empty ? 0 : 2, 'pending': empty ? 0 : 1, 'gym': empty ? 0 : 1, 'runKm': empty ? 0 : 8, 'minutes': empty ? 0 : 113},
  };
}

void main() {
  final now = DateTime(2026, 12, 17);

  testWidgets('muestra gimnasio, carreras y pendientes de la semana', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: WeekCalendarScreen(now: now, load: (w) async => _week(w))));
    await tester.pumpAndSettle();
    expect(find.text('14 dic – 20 dic'), findsOneWidget);
    expect(find.text('Pierna'), findsOneWidget);
    expect(find.text('Rodaje'), findsOneWidget);
    expect(find.text('Pendiente · 18.0 km'), findsOneWidget);
    expect(find.text('Descanso'), findsOneWidget);
    expect(find.textContaining('1 h 53 min'), findsOneWidget);

    await tester.tap(find.text('Pierna'));
    await tester.pumpAndSettle();
    expect(find.text('Sentadilla'), findsOneWidget);
    expect(find.text('4 series · 8 reps · 60 kg'), findsOneWidget);
  });

  testWidgets('cambia de semana y vuelve a hoy', (tester) async {
    final asked = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: WeekCalendarScreen(now: now, load: (w) async {
        asked.add(w);
        return _week(w, empty: true);
      }),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sin entrenamientos esta semana'), findsOneWidget);
    expect(find.text('Hoy'), findsNothing);
    await tester.tap(find.byTooltip('Semana siguiente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hoy'));
    await tester.pumpAndSettle();
    expect(asked, ['2026-12-14', '2026-12-21', '2026-12-14']);
  });

  testWidgets('cabe en 320 px con letra al 200 %', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)), child: child!),
      home: WeekCalendarScreen(now: now, load: (w) async => _week(w)),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
