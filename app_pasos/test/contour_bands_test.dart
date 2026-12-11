import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:app_pasos/utils/contour_bands.dart';

Float64List _grid(int n, double Function(double ux, double uy) f) {
  final g = Float64List(n * n);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      g[y * n + x] = f(x / (n - 1), y / (n - 1));
    }
  }
  return g;
}

/// Área de la región (suma con signo de los anillos, en valor absoluto).
double _regionArea(List<List<Offset>> rings) =>
    rings.fold<double>(0, (a, r) => a + ContourBands.ringArea(r)).abs();

void main() {
  test('cono: un anillo por nivel con el área del círculo', () {
    const n = 64;
    // Altura 100 en el centro, baja 200 m por unidad de radio.
    final g = _grid(n, (x, y) => 100 - 200 * math.sqrt(math.pow(x - .5, 2) + math.pow(y - .5, 2)));
    final b = ContourBands.fromGrid(g, n, smoothPasses: 0);
    expect(b.count, greaterThan(3));
    expect(b.count, lessThanOrEqualTo(12));
    for (var k = 0; k < b.count; k++) {
      final r = (100 - b.levels[k]) / 200;
      if (r > 0.5) {
        continue; // el círculo se sale del recuadro
      }
      expect(b.rings[k].length, 1, reason: 'nivel ${b.levels[k]}');
      final area = _regionArea(b.rings[k]);
      expect(area, closeTo(math.pi * r * r, math.pi * r * r * 0.03 + 1e-4));
    }
    expect(b.bandAtUnit(.5, .5), b.count);
    expect(b.bandAtUnit(0, 0), 0);
  });

  test('rampa que sigue fuera del recuadro: cierra sobre el borde, área exacta', () {
    const n = 32;
    final g = _grid(n, (x, y) => 100 * x); // sube de oeste a este
    for (final level in [10.0, 37.5, 90.0]) {
      final rings = ContourBands.isoRings(g, n, level);
      expect(rings.length, 1);
      expect(_regionArea(rings), closeTo(1 - level / 100, 1e-9));
      for (final p in rings.first) {
        expect(p.dx, inInclusiveRange(0, 1));
        expect(p.dy, inInclusiveRange(0, 1));
      }
    }
  });

  test('cráter: la banda alta es un anillo con hueco', () {
    const n = 64;
    // Borde del cráter en radio 0,3; fondo y afuera más bajos.
    final g = _grid(n, (x, y) {
      final d = math.sqrt(math.pow(x - .5, 2) + math.pow(y - .5, 2));
      return 100 - 400 * (d - 0.3).abs();
    });
    final rings = ContourBands.isoRings(g, n, 60); // |d − 0,3| ≤ 0,1
    expect(rings.length, 2);
    final expected = math.pi * (0.4 * 0.4 - 0.2 * 0.2);
    expect(_regionArea(rings), closeTo(expected, expected * 0.03));
  });

  test('pasos redondos y niveles', () {
    expect(ContourBands.pickStep(140, 212), 10);
    expect(ContourBands.levelsFor(140, 212, 10), [150, 160, 170, 180, 190, 200, 210]);
    expect(ContourBands.pickStep(0, 8), 1);
    expect(ContourBands.pickStep(0, 20), 2);
    expect(ContourBands.pickStep(0, 1200), 100);
    expect(ContourBands.pickStep(0, 1400), 200);
    expect(ContourBands.levelsFor(10, 30, 10), [20]); // estrictamente entre
  });

  test('terreno plano: sin bandas', () {
    final b = ContourBands.fromGrid(Float64List(16 * 16), 16);
    expect(b.count, 0);
    expect(b.bandAtUnit(.3, .7), 0);
    final f = ContourBands.flat(base: 150);
    expect(f.count, 0);
    expect(f.heightAtUnit(.5, .5), 150);
  });

  test('ruido: todo anillo cierra dentro del recuadro y el área cuadra', () {
    const n = 40;
    final rnd = math.Random(7);
    final g = Float64List.fromList(List.generate(n * n, (_) => rnd.nextDouble() * 50));
    for (final level in [10.0, 25.0, 40.0]) {
      final rings = ContourBands.isoRings(g, n, level);
      expect(rings, isNotEmpty);
      for (final r in rings) {
        expect(r.length, greaterThanOrEqualTo(3));
        for (final p in r) {
          expect(p.dx, inInclusiveRange(0, 1));
          expect(p.dy, inInclusiveRange(0, 1));
        }
      }
      // Fracción de muestras ≥ nivel ≈ área de la región.
      var hits = 0;
      const s = 200;
      for (var i = 0; i < s; i++) {
        for (var j = 0; j < s; j++) {
          if (ContourBands.sampleGridUnit(g, n, (i + .5) / s, (j + .5) / s) >= level) hits++;
        }
      }
      expect(_regionArea(rings), closeTo(hits / (s * s), 0.05));
    }
  });
}
