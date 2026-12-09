import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:app_pasos/utils/spectator_name.dart';
import 'package:app_pasos/utils/terrain_3d.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

void main() {
  group('terreno 3D', () {
    test('terrarium: decodifica la altura del píxel', () {
      expect(decodeTerrarium(128, 0, 0), 0);
      expect(decodeTerrarium(128, 100, 128), closeTo(100.5, 1e-9));
      expect(decodeTerrarium(0, 0, 0), -32768);
    });

    test('Mercator: Lima cae en la tesela correcta', () {
      expect(lngToTileX(-77.0428, 14).floor(), 4685); // (−77,0428 + 180) / 360 · 2¹⁴ = 4685,7
      expect(latToTileY(-12.0464, 14).floor(), 8744);
    });

    test('recuadro cuadrado con margen que contiene la ruta', () {
      final b = squareBoundsFor(const [LatLng(-12.10, -77.05), LatLng(-12.12, -77.02)]);
      expect(b.widthMeters, closeTo(b.heightMeters, 1));
      expect(b.west < -77.05 && b.east > -77.02, isTrue);
      expect(b.south < -12.12 && b.north > -12.10, isTrue);
      // Ruta de un punto: mínimo 700 m de lado.
      expect(squareBoundsFor(const [LatLng(-12, -77)]).widthMeters, closeTo(700, 1));
    });

    test('zoom: nunca pide más teselas que el máximo', () {
      final b = squareBoundsFor(const [LatLng(-12.0, -77.0), LatLng(-12.3, -76.7)]);
      final z = pickZoom(b, maxZoom: 17, maxTiles: 25);
      final r = tileRange(b, z);
      expect((r.x1 - r.x0 + 1) * (r.y1 - r.y0 + 1), lessThanOrEqualTo(25));
    });

    test('altura bilineal dentro de la malla', () {
      final t = Terrain3D(
        n: 2,
        heights: Float64List.fromList([0, 10, 20, 30]), // NO, NE, SO, SE
        bounds: const TerrainBounds(0, 1, 0, 1),
      );
      expect(t.heightAt(1, 0), 0); // noroeste
      expect(t.heightAt(0, 1), 30); // sureste
      expect(t.heightAt(0.5, 0.5), closeTo(15, 1e-9));
    });
  });

  group('escena 3D', () {
    test('pendientes y desnivel', () {
      final cum = <double>[0, 50, 100, 150, 200];
      final up = <double>[0, 5, 10, 15, 20]; // 10 %
      expect(gradesAlong(cum, up).first, closeTo(0.1, 1e-9));
      expect(GradeColors.of(0.1), GradeColors.steepUp);
      expect(GradeColors.of(0.0), GradeColors.flat);
      expect(GradeColors.of(-0.03), GradeColors.down);
      // Oscilaciones menores al umbral no suman desnivel.
      expect(elevationGain([10, 11, 10, 12, 10, 11]), 0);
      expect(elevationGain([0, 5, 2, 10]), 13);
    });

    test('proyección: vista cenital conserva el norte arriba y lo lejano detrás', () {
      const top = Camera3D(yaw: 0, pitch: 0, zoom: 1);
      final north = project3D(0, 1, 0, cam: top, cx: 100, cy: 100, scale: 50);
      final south = project3D(0, -1, 0, cam: top, cx: 100, cy: 100, scale: 50);
      expect(north.$2 < south.$2, isTrue);
      const oblique = Camera3D(yaw: 0, pitch: 1.0);
      final far = project3D(0, 1, 0, cam: oblique, cx: 0, cy: 0, scale: 1);
      final near = project3D(0, -1, 0, cam: oblique, cx: 0, cy: 0, scale: 1);
      expect(far.$3 > near.$3, isTrue);
      // Más alto = más cerca de la cámara.
      final high = project3D(0, 0, 0.5, cam: oblique, cx: 0, cy: 0, scale: 1);
      expect(high.$3 < 0, isTrue);
    });

    test('Scene3D sin relieve usa la altitud del GPS', () {
      final pts = [for (var i = 0; i <= 50; i++) LatLng(-12.0 + i * 0.0002, -77.0)];
      final alts = [for (var i = 0; i <= 50; i++) 100.0 + i * 1.0];
      final terrain = Terrain3D(
        n: 8,
        heights: Float64List(64),
        bounds: squareBoundsFor(pts),
        realElevation: false,
      );
      final scene = Scene3D.build(terrain, pts, gpsAltitudes: alts);
      expect(scene.minAltitude, closeTo(102, 3));
      expect(scene.maxAltitude, closeTo(148, 3));
      expect(scene.gain, greaterThan(40));
      expect(scene.distanceMeters, closeTo(50 * 0.0002 * metersPerDegLat, 30));
      expect(scene.autoExaggeration, inInclusiveRange(1.3, 4.0));
      expect(scene.rx.every((x) => x.abs() <= 1), isTrue);
      expect(math.max(scene.ry.reduce(math.max), 0), lessThanOrEqualTo(1));
    });
  });

  test('cámara de vuelo: sigue al corredor (sin girar 360°)', () {
    // Ruta en "L": 1 km al norte y luego 1 km al este.
    final pts = [
      for (var i = 0; i <= 50; i++) LatLng(-12.0 + i * 0.00018, -77.0),
      for (var i = 1; i <= 50; i++) LatLng(-12.0 + 50 * 0.00018, -77.0 + i * 0.000184),
    ];
    final terrain = Terrain3D(n: 8, heights: Float64List(64), bounds: squareBoundsFor(pts), realElevation: false);
    final scene = Scene3D.build(terrain, pts);

    // Tramo norte: la cámara mira al norte (yaw ≈ 0) y el corredor queda al centro.
    final north = chaseCamera(scene, 0.2, exaggeration: 1);
    expect(north.yaw, closeTo(0, 0.05));
    expect(north.zoom, greaterThan(2));
    final i = (0.2 * (scene.rx.length - 1)).floor();
    final p = project3D(scene.rx[i], scene.ry[i], north.tz, cam: north, cx: 100, cy: 100, scale: 50);
    expect(p.$1, closeTo(100, 1e-6));
    expect(p.$2, closeTo(100, 1e-6));
    // Lo que tiene delante (más al norte) está más lejos de la cámara.
    final ahead = project3D(scene.rx[i], scene.ry[i] + 0.1, north.tz, cam: north, cx: 0, cy: 0, scale: 1);
    expect(ahead.$3, greaterThan(0));

    // Tramo este: yaw ≈ +90°.
    final east = chaseCamera(scene, 0.85, exaggeration: 1);
    expect(east.yaw, closeTo(math.pi / 2, 0.05));

    // Interpolación por el camino corto: de 170° a −170° pasa por 180°, no por 0°.
    final mid = Camera3D.lerp(const Camera3D(yaw: 170 * math.pi / 180), const Camera3D(yaw: -170 * math.pi / 180), 0.5);
    expect(mid.yaw.abs(), closeTo(math.pi, 1e-9));
  });

  test('nombre de espectador: espejo de backend/utils/spectatorName.js', () {
    expect(normalizeSpectatorName('  Ana   María '), 'Ana María');
    expect(normalizeSpectatorName('x' * 50)!.length, 30);
    for (final bad in [null, '', ' ', 'a', '!!', 'Invitado', 'undefined']) {
      expect(normalizeSpectatorName(bad), isNull, reason: '$bad');
    }
  });
}
