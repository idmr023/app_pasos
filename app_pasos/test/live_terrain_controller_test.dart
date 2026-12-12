import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:app_pasos/models/live_route_snapshot.dart';
import 'package:app_pasos/models/tracking_view_mode.dart';
import 'package:app_pasos/services/live_terrain_controller.dart';
import 'package:app_pasos/utils/terrain_3d.dart';
import 'package:app_pasos/widgets/tracking_viewport.dart';

/// Sin red (como en flutter_test): terreno plano en el recuadro holgado.
Future<Terrain3D> _flatLoader(List<LatLng> route, {required bool withTexture}) async {
  const n = 16;
  return Terrain3D(
    n: n,
    heights: Float64List(n * n),
    bounds: squareBoundsFor(route, padding: 0.6, minSpanMeters: 1500),
    realElevation: false,
  );
}

/// Relieve real sintético (cono) para ver bandas.
Future<Terrain3D> _coneLoader(List<LatLng> route, {required bool withTexture}) async {
  const n = 32;
  final h = Float64List(n * n);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      h[y * n + x] = 200 - 100 * math.sqrt(math.pow(x / (n - 1) - .5, 2) + math.pow(y / (n - 1) - .5, 2));
    }
  }
  return Terrain3D(n: n, heights: h, bounds: squareBoundsFor(route, padding: 0.6, minSpanMeters: 1500));
}

List<LatLng> _route(int count, {double dLat = 0.0001}) =>
    [for (var i = 0; i < count; i++) LatLng(-12.10 + i * dLat, -77.03)];

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('con menos de 2 puntos espera; con 2 o más arma la escena', () async {
    final c = LiveTerrainController(loader: _flatLoader);
    c.update(_route(1), [null]);
    await _settle();
    expect(c.waiting, isTrue);
    expect(c.scene, isNull);
    expect(c.loadCount, 0);

    c.update(_route(3), [null, null, null]);
    await _settle();
    expect(c.scene, isNotNull);
    expect(c.bands!.count, 0); // sin relieve: maqueta plana
    expect(c.terrain!.realElevation, isFalse);
    c.dispose();
  });

  test('relieve real: bandas calculadas una vez por terreno', () async {
    final c = LiveTerrainController(loader: _coneLoader);
    c.update(_route(5), List.filled(5, null));
    await _settle();
    final bands = c.bands;
    expect(bands!.count, greaterThan(0));
    c.update(_route(6), List.filled(6, null));
    await _settle();
    expect(identical(c.bands, bands), isTrue);
    c.dispose();
  });

  test('un punto lejano dispara la recarga del terreno', () async {
    final c = LiveTerrainController(loader: _flatLoader, throttle: Duration.zero);
    c.update(_route(3), List.filled(3, null));
    await _settle();
    expect(c.loadCount, 1);
    // Unos metros más: sigue dentro del recuadro.
    c.update(_route(4), List.filled(4, null));
    await _settle();
    expect(c.loadCount, 1);
    // 5 km al norte: fuera del 80 % interior.
    final far = [..._route(4), const LatLng(-12.055, -77.03)];
    c.update(far, List.filled(far.length, null));
    await _settle();
    expect(c.loadCount, 2);
    expect(c.terrain!.bounds.north, greaterThan(-12.055));
    c.dispose();
  });

  test('throttle: reconstruye como máximo cada 2 s', () async {
    var now = DateTime(2026, 1, 1, 7);
    final c = LiveTerrainController(loader: _flatLoader, now: () => now);
    c.update(_route(3), List.filled(3, null));
    await _settle();
    final first = c.scene;
    expect(first, isNotNull);

    // Misma firma: no hay nada que rehacer.
    c.update(_route(3), List.filled(3, null));
    expect(identical(c.scene, first), isTrue);

    // Punto nuevo antes de 2 s: se aplaza.
    now = now.add(const Duration(milliseconds: 500));
    c.update(_route(4), List.filled(4, null));
    expect(identical(c.scene, first), isTrue);

    // Pasado el plazo, el siguiente update reconstruye.
    now = now.add(const Duration(milliseconds: 1600));
    c.update(_route(5), List.filled(5, null));
    expect(identical(c.scene, first), isFalse);
    expect(c.scene!.rx.length, 5);
    c.dispose();
  });

  testWidgets('viewport: 2D muestra el mapa; 3D y Seguir usan la misma escena', (tester) async {
    final c = LiveTerrainController(loader: _flatLoader);
    final snap = LiveRouteSnapshot(
      points: _route(10),
      altitudes: List.filled(10, 100),
      distanceKm: 0.11,
      elapsed: const Duration(minutes: 1),
      isLive: true,
      title: 'Prueba',
      isRunnerSelf: true,
    );
    Widget app(TrackingViewMode mode) => MaterialApp(
          home: Scaffold(
            body: TrackingViewport(mode: mode, snapshot: snap, controller: c, map2d: const Text('MAPA 2D')),
          ),
        );
    await tester.pumpWidget(app(TrackingViewMode.map2d));
    expect(find.text('MAPA 2D'), findsOneWidget);

    await tester.pumpWidget(app(TrackingViewMode.terrain3d));
    expect(find.text('MAPA 2D'), findsNothing);
    await tester.pump(const Duration(milliseconds: 16)); // post-frame → update
    await tester.runAsync(_settle);
    await tester.pump(const Duration(milliseconds: 100));
    // "3D": maqueta completa, sin seguir (aparece el botón para seguir).
    expect(find.text('0.11 km'), findsOneWidget);
    expect(find.text('Seguir'), findsOneWidget);
    expect(find.text('Tú'), findsOneWidget);
    // "Seguir": misma escena, la cámara va detrás del corredor.
    await tester.pumpWidget(app(TrackingViewMode.follow3d));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Seguir'), findsNothing);
    expect(find.text('Color: Uniforme'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
