import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:app_pasos/utils/terrain_3d.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

Scene3D _scene(List<LatLng> pts, {List<DateTime?>? times}) {
  final terrain = Terrain3D(n: 8, heights: Float64List(64), bounds: squareBoundsFor(pts), realElevation: false);
  return Scene3D.build(terrain, pts, times: times);
}

double _angleDiff(double a, double b) {
  var d = (a - b) % (2 * math.pi);
  if (d > math.pi) d -= 2 * math.pi;
  if (d < -math.pi) d += 2 * math.pi;
  return d.abs();
}

void main() {
  // 5 km hacia el norte por la costa con el zigzag típico del GPS (±6 m).
  final zigzag = [for (var i = 0; i <= 500; i++) LatLng(-12.10 + i * 0.00009, -77.05 + (i.isEven ? 0.00006 : -0.00006))];

  test('posición por distancia: interpola entre puntos GPS', () {
    final s = _scene([const LatLng(-12, -77), const LatLng(-11.99, -77)]);
    final half = routePointAt(s, s.distanceMeters / 2);
    expect(half.x, closeTo((s.rx[0] + s.rx[1]) / 2, 1e-6));
    expect(half.y, closeTo((s.ry[0] + s.ry[1]) / 2, 1e-6));
    expect(routePointAt(s, -5).y, s.ry[0]);
    expect(routePointAt(s, 1e9).y, s.ry[1]);
  });

  test('el zigzag del GPS no hace bambolear la cámara', () {
    final s = _scene(zigzag);
    final yaws = [for (var p = 0.05; p <= 0.95; p += 0.01) chaseCamera(s, p, exaggeration: 1).yaw];
    for (final y in yaws) {
      expect(_angleDiff(y, 0), lessThan(0.03), reason: 'siempre mirando al norte');
    }
  });

  test('de cerca: se ven unos cientos de metros, no toda la maqueta', () {
    final s = _scene(zigzag);
    final cam = chaseCamera(s, 0.5, exaggeration: 1, viewMeters: 500);
    // Ancho visible (pantalla vertical) ≈ 2,5 / zoom unidades.
    final visibleMeters = 2.5 / cam.zoom / s.metersToUnit;
    expect(visibleMeters, closeTo(500, 1));
    expect(cam.zoom, greaterThan(const Camera3D().zoom * 3));
  });

  test('el giro de la cámara está limitado (sin latigazos)', () {
    const cur = Camera3D(yaw: 0, zoom: 5);
    const want = Camera3D(yaw: math.pi / 2, zoom: 5);
    final next = followCamera(cur, want, 0.1, maxYawRate: 0.8);
    expect(next.yaw, closeTo(0.08, 1e-9));
    // Llega por el camino corto: de 170° a −170° no da la vuelta entera.
    final wrap = followCamera(const Camera3D(yaw: 170 * math.pi / 180), const Camera3D(yaw: -170 * math.pi / 180), 0.1);
    expect(wrap.yaw, greaterThan(170 * math.pi / 180));
    // Y converge.
    var c = cur;
    for (var i = 0; i < 400; i++) {
      c = followCamera(c, want, 1 / 60);
    }
    expect(cameraConverged(c, want), isTrue);
  });

  test('vuelo: más largo = un poco más de tiempo y de altura', () {
    expect(flightPlanFor(3000).seconds, 12);
    expect(flightPlanFor(42195).seconds, 30);
    expect(flightPlanFor(10000).viewMeters, 800);
    expect(flightPlanFor(42195).viewMeters, 2500);
  });

  test('colores: uniforme por defecto, ritmo solo con tiempos', () {
    final start = DateTime(2026, 12, 1, 7);
    // Recta al norte, un punto cada 10 m: primera mitad a 5:00/km y
    // segunda a 7:00/km.
    final straight = [for (var i = 0; i <= 500; i++) LatLng(-12.10 + i * 10 / 110574, -77.05)];
    final times = <DateTime?>[];
    var t = start;
    for (var i = 0; i < straight.length; i++) {
      times.add(t);
      t = t.add(Duration(milliseconds: i < 250 ? 3000 : 4200));
    }
    final s = _scene(straight, times: times);
    expect(s.colorsFor(RouteColorMode.uniform), isNull);
    expect(s.colorsFor(RouteColorMode.grade), same(s.routeColors));
    final pace = s.colorsFor(RouteColorMode.pace)!;
    expect(pace.first, PaceColors.of(0), reason: 'lo rápido en verde');
    expect(pace.last, PaceColors.of(1), reason: 'lo lento en rojo');
    final (fast, slow) = s.paceRange!;
    expect(fast, closeTo(5.0, 0.4));
    expect(slow, closeTo(7.0, 0.4));

    final noTimes = _scene(zigzag);
    expect(noTimes.routePaceColors, isNull);
    expect(RouteColorMode.uniform.next(hasPace: false), RouteColorMode.grade);
    expect(RouteColorMode.uniform.next(hasPace: true), RouteColorMode.pace);
    expect(RouteColorMode.grade.next(hasPace: true), RouteColorMode.uniform);
    expect(PaceColors.of(0.5), isA<Color>());
  });
}
