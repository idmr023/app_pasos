import 'package:app_pasos/screens/panel/club_dashboard_screen.dart';
import 'package:app_pasos/screens/panel/club_live_map_screen.dart';
import 'package:app_pasos/screens/tracking/run_compare_screen.dart';
import 'package:flutter_test/flutter_test.dart';

Map runner(String code, List<List<double>> trail, {bool full = true, String name = 'Ana Flores'}) => {
  'code': code,
  'title': 'Fondo',
  'runner': {'name': name},
  'distanceKm': 5.2,
  'pace': 5.75,
  'elapsedSec': 1800,
  'stale': false,
  'position': trail.isEmpty ? null : trail.last,
  'full': full,
  'trail': trail,
};

void main() {
  group('mapa en vivo', () {
    test('full reemplaza, incremental agrega, quien terminó se quita', () {
      var m = mergeLiveRunners({}, [
        runner('AAA', [
          [-12.1, -77.0],
          [-12.11, -77.0],
        ]),
        runner('BBB', [
          [-12.2, -77.1],
        ]),
      ]);
      expect(m['AAA']!.trail.length, 2);
      expect(m['AAA']!.name, 'Ana Flores');

      m = mergeLiveRunners(m, [
        runner('AAA', [
          [-12.12, -77.0],
        ], full: false),
      ]);
      expect(m.keys, ['AAA'], reason: 'BBB terminó');
      expect(m['AAA']!.trail.length, 3);
      expect(m['AAA']!.position!.latitude, -12.12);

      // Sin puntos nuevos conserva la última posición.
      m = mergeLiveRunners(m, [runner('AAA', [], full: false)]);
      expect(m['AAA']!.position!.latitude, -12.12);

      m = mergeLiveRunners(m, [
        runner('AAA', [
          [-12.0, -77.0],
        ]),
      ]);
      expect(m['AAA']!.trail.length, 1, reason: 'full reemplaza');
    });

    test('recorte del recorrido a kMaxLiveTrail', () {
      var m = mergeLiveRunners({}, [
        runner('AAA', [for (var i = 0; i < kMaxLiveTrail; i++) <double>[-12, -77 + i / 1e5]]),
      ]);
      m = mergeLiveRunners(m, [
        runner('AAA', [
          [-13.0, -78.0],
        ], full: false),
      ]);
      expect(m['AAA']!.trail.length, kMaxLiveTrail);
      expect(m['AAA']!.trail.last.latitude, -13.0);
    });

    test('iniciales y color estable', () {
      expect(initialsOf('María Huamán Rojas'), 'MH');
      expect(initialsOf('beto'), 'B');
      expect(initialsOf('  '), '?');
      expect(runnerColor('ABC123'), runnerColor('ABC123'));
    });
  });

  group('dashboard', () {
    test('cambio porcentual', () {
      expect(pctChange(120, 100), '+20 %');
      expect(pctChange(80, 100), '-20 %');
      expect(pctChange(5, 0), isNull);
      expect(pctChange(null, 4), isNull);
    });

    test('última carrera', () {
      final now = DateTime(2026, 12, 16, 10);
      expect(lastRunLabel(null), 'nunca');
      expect(lastRunLabel(now.subtract(const Duration(hours: 2)).toUtc().toIso8601String(), now: now), 'hoy');
      expect(lastRunLabel(now.subtract(const Duration(days: 3)).toUtc().toIso8601String(), now: now), 'hace 3 d');
      expect(lastRunLabel(now.subtract(const Duration(days: 30)).toUtc().toIso8601String(), now: now), 'hace 4 sem');
    });
  });

  group('comparar carreras', () {
    test('diferencia con signo', () {
      expect(fmtGap(12), '+0:12');
      expect(fmtGap(-65), '−1:05');
      expect(fmtGap(0.3), '0:00');
    });

    test('km más rápido por fila (ignora parciales)', () {
      final runs = [
        {
          'splits': [
            {'km': 1, 'sec': 300},
            {'km': 2, 'sec': 290},
          ],
        },
        {
          'splits': [
            {'km': 1, 'sec': 295},
            {'km': 2, 'sec': 100, 'partial': true},
          ],
        },
      ];
      expect(fastestAt(runs, 1), 1);
      expect(fastestAt(runs, 2), 0);
      expect(fastestAt(runs, 3), isNull);
    });
  });
}
