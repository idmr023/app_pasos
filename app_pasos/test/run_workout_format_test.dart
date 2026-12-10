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
}
