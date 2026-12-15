import 'package:app_pasos/screens/gym/routine_import_screen.dart';
import 'package:app_pasos/screens/training/run_workouts_screen.dart';
import 'package:app_pasos/utils/run_workout_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('rutinas de correr: resumen y estimación', () {
    final series = [
      RunStep(kind: 'warmup', durationMin: 15, target: 'suave'),
      RunStep(kind: 'interval', repeat: 6, distanceKm: 0.8, target: '4:30', restDurationMin: 2, restTarget: 'trote'),
      RunStep(kind: 'cooldown', durationMin: 10, target: 'suave'),
    ];

    test('resume igual que el backend', () {
      expect(summarizeRunSteps(series), '15 min calentamiento @ suave · 6 × 800 m @ 4:30 (rec 2 min trote) · 10 min enfriamiento @ suave');
      expect(summarizeRunSteps([RunStep(kind: 'run', distanceKm: 8, target: 'suave')]), '8 km @ suave');
      expect(summarizeRunSteps([RunStep(kind: 'run', distanceKm: 10.55)]), '10,55 km');
      expect(summarizeRunSteps([RunStep(kind: 'interval', repeat: 10, durationMin: 0.5, restDistanceKm: 0.2)]), '10 × 30 s (rec 200 m)');
    });

    test('estima km y minutos (series: 5 recuperaciones, no 6)', () {
      final e = estimateRunSteps(series);
      // 15+10 min a 6:30 ≈ 3,85 km; 6×0,8 = 4,8 km a 4:30 = 21,6 min; 5×2 min a 6:30 ≈ 1,54 km
      expect(e.km, closeTo(10.2, 0.05));
      expect(e.min, 57);
      expect(estimateRunSteps([RunStep(distanceKm: 8)], easyPace: 6).min, 48);
    });

    test('ritmos y JSON', () {
      expect(paceToMin('4:30'), 4.5);
      expect(paceToMin('suave'), isNull);
      expect(fmtPaceMinKm(5.25), '5:15');
      expect(fmtPaceMinKm(null), '—');
      final j = series[1].toJson();
      expect(j['repeat'], 6);
      expect(j['restDurationMin'], 2);
      final back = RunStep.fromJson({'kind': 'run', 'repeat': 4, 'distanceKm': '5,5'});
      expect(back.repeat, 4);
      expect(back.distanceKm, 5.5);
      expect(back.toJson()['repeat'], 1, reason: 'solo las series repiten');
      expect(back.toJson().containsKey('restDurationMin'), isFalse);
      expect(RunStep(kind: 'run').isValid, isFalse);
    });
  });

  test('resolveApiUrl completa las imágenes locales del backend', () {
    expect(resolveApiUrl('https://x.com/a.gif'), 'https://x.com/a.gif');
    expect(resolveApiUrl(''), '');
    final u = resolveApiUrl('/api/gym/exercise-image/abc');
    expect(u, endsWith('/api/gym/exercise-image/abc'));
    expect(u, isNot(contains('/api/api/')));
    expect(u, startsWith('http'));
  });

  testWidgets('editor: la plantilla «Series» arma los pasos y el resumen', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: RunWorkoutEditorScreen()));
    expect(find.text('8 km @ suave'), findsWidgets);
    await tester.tap(find.text('Series'));
    await tester.pump();
    expect(find.text('Series 6×800'), findsOneWidget);
    expect(find.textContaining('6 × 800 m @ 4:30 (rec 2 min trote)'), findsWidgets);
    expect(find.text('≈ 10.2 km · 57 min'), findsOneWidget);
    // Quitar el calentamiento
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pump();
    expect(find.textContaining('calentamiento'), findsNothing);
  });

  group('deportes', () {
    test('natación: metros, estilo, material y sales cada', () {
      final steps = [
        RunStep(kind: 'warmup', distanceKm: 0.3, stroke: 'free'),
        RunStep(kind: 'interval', repeat: 8, distanceKm: 0.1, stroke: 'free', target: '1:45', sendOffSec: 120, equipment: ['pull']),
        RunStep(kind: 'drill', distanceKm: 0.2, stroke: 'kick', equipment: ['board']),
        RunStep(kind: 'cooldown', distanceKm: 1.5),
      ];
      // Igual que el backend (tests/runWorkoutSports.test.js).
      expect(
        summarizeRunSteps(steps, sport: 'swim'),
        '300 m calentamiento libre · 8 × 100 m libre con pull @ 1:45 (cada 2:00) · 200 m técnica patada con tabla · 1500 m enfriamiento',
      );
      final est = estimateRunSteps([
        RunStep(kind: 'warmup', distanceKm: 0.4),
        RunStep(kind: 'interval', repeat: 8, distanceKm: 0.1, target: '1:45', sendOffSec: 120),
      ], sport: 'swim');
      expect(est.km, 1.2);
      expect(est.min, 24);
    });

    test('bici por km/h y trail con desnivel', () {
      expect(estimateRunSteps([RunStep(distanceKm: 30, target: '30 km/h')], sport: 'ride').min, 60);
      expect(estimateRunSteps([RunStep(durationMin: 60)], sport: 'ride').km, 25);
      expect(estimateRunSteps([RunStep(distanceKm: 10, elevationGainM: 500)], easyPace: 6, sport: 'trail').min, 113);
      expect(summarizeRunSteps([RunStep(distanceKm: 12, elevationGainM: 600)], sport: 'trail'), '12 km D+ 600 m');
      expect(speedOf('Z2 28,5 km/h'), 28.5);
    });

    test('ritmo en la unidad de cada deporte', () {
      expect(fmtSportPace(2.4, 'ride'), '25 km/h');
      expect(fmtSportPace(20, 'swim'), '2:00/100 m');
      expect(fmtSportPace(5.5, 'run'), '5:30/km');
    });

    test('toJson guarda solo los campos del deporte', () {
      final j = RunStep(kind: 'interval', repeat: 4, distanceKm: 0.05, stroke: 'fly', equipment: ['fins'], sendOffSec: 70).toJson();
      expect(j['stroke'], 'fly');
      expect(j['equipment'], ['fins']);
      expect(j['sendOffSec'], 70);
      final back = RunStep.fromJson(j);
      expect(back.sendOffSec, 70);
      expect(back.equipment, ['fins']);
      expect(RunStep(distanceKm: 5).toJson().containsKey('stroke'), isFalse);
    });

    testWidgets('editor: al elegir Natación arranca con series en metros', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: RunWorkoutEditorScreen()));
      await tester.tap(find.text('Natación'));
      await tester.pumpAndSettle();
      expect(find.text('Nado 8×100'), findsOneWidget);
      expect(find.textContaining('8 × 100 m libre @ 1:50 (cada 2:10)'), findsWidgets);
      expect(find.text('25 m'), findsOneWidget);
      expect(find.text('≈ 1500 m · 31 min'), findsOneWidget);
    });
  });
}
