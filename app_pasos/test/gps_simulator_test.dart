import 'dart:math' as math;

import 'package:app_pasos/utils/distance_accumulator.dart';
import 'package:app_pasos/utils/gps_simulator.dart';
import 'package:app_pasos/utils/gpx.dart';
import 'package:flutter_test/flutter_test.dart';

/// Simula [seconds] de recorrido con un fix cada 3 s y devuelve los km que
/// cuenta el acumulador real de la app.
({double km, double trueKm}) run(SimulatedPace pace, int seconds, {List<GpxPoint>? path, int seed = 1}) {
  final sim = GpsSimulator(
    pace: pace,
    path: path ?? GpsSimulator.loopAround(GpsSimulator.defaultStart),
    loop: path == null,
    random: math.Random(seed),
  );
  final acc = DistanceAccumulator();
  var t = DateTime(2026, 1, 1, 7);
  for (var s = 0; s <= seconds; s += 3) {
    final p = sim.next(t, s == 0 ? 0 : 3);
    acc.add(
      lat: p.latitude,
      lng: p.longitude,
      accuracy: p.accuracy,
      timestamp: p.timestamp,
      speed: p.speed,
    );
    t = t.add(const Duration(seconds: 3));
  }
  return (km: acc.km, trueKm: sim.traveledMeters / 1000);
}

void main() {
  test('el rectángulo de prueba mide ~1,3 km y vuelve al inicio', () {
    final loop = GpsSimulator.loopAround(GpsSimulator.defaultStart);
    final route = GpxRoute('loop', loop);
    expect(route.totalMeters, closeTo(1300, 15));
    expect(loop.first.lat, loop.last.lat);
  });

  for (final pace in SimulatedPace.values) {
    test('${pace.name}: los km simulados se suman (±10 %)', () {
      final r = run(pace, 10 * 60); // 10 minutos
      expect(r.trueKm, greaterThan(0.5));
      expect(r.km, closeTo(r.trueKm, r.trueKm * 0.10));
    });
  }

  test('caminata de 12 min ≈ 1 km', () {
    final r = run(SimulatedPace.caminar, 12 * 60, seed: 7);
    expect(r.km, inInclusiveRange(0.9, 1.15));
  });

  test('con ruta GPX la sigue y se detiene al final (sin dar vueltas)', () {
    const start = GpxPoint(-12.0464, -77.0428);
    final path = [start, const GpxPoint(-12.0464, -77.0382)]; // ~500 m al este
    final r = run(SimulatedPace.rapido, 5 * 60, path: path);
    expect(r.km, closeTo(0.5, 0.06));
  });

  test('las etiquetas muestran solo el ritmo (min/km)', () {
    expect(SimulatedPace.caminar.label, 'Caminata · ritmo 11:54 /km');
    expect(SimulatedPace.trotar.label, 'Trote · ritmo 5:57 /km');
    expect(SimulatedPace.correr.label, 'Carrera · ritmo 4:38 /km');
    expect(SimulatedPace.rapido.label, startsWith('Prueba rápida · ritmo 2:05 /km'));
    expect(SimulatedPace.values.map((p) => p.label), everyElement(isNot(contains('km/h'))));
  });

  test('las posiciones simuladas tienen precisión que sí suma km', () {
    final sim = GpsSimulator(
      pace: SimulatedPace.trotar,
      path: GpsSimulator.loopAround(GpsSimulator.defaultStart),
      random: math.Random(3),
    );
    for (var i = 0; i < 200; i++) {
      final p = sim.next(DateTime.now(), 3);
      expect(p.accuracy, inInclusiveRange(4, 12));
      expect(p.isMocked, isTrue);
    }
  });
}
