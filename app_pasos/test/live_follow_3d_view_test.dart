import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:app_pasos/models/live_route_snapshot.dart';
import 'package:app_pasos/utils/terrain_3d.dart';
import 'package:app_pasos/widgets/live_follow_3d_view.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

final _pts = [for (var i = 0; i <= 40; i++) LatLng(-12.10 + i * 0.0002, -77.03 + (i % 5) * 0.0001)];

Scene3D _scene(List<LatLng> pts) {
  const n = 16;
  final terrain = Terrain3D(
    n: n,
    heights: Float64List(n * n),
    bounds: squareBoundsFor(pts, padding: 0.6, minSpanMeters: 1500),
    realElevation: false,
  );
  return Scene3D.build(terrain, pts, gpsAltitudes: [for (var i = 0; i < pts.length; i++) 100.0 + i]);
}

LiveRouteSnapshot _snap({required bool live, bool runner = true}) => LiveRouteSnapshot(
      points: _pts,
      altitudes: const [],
      distanceKm: 0.9,
      elapsed: const Duration(minutes: 6),
      isLive: live,
      title: 'Prueba',
      isRunnerSelf: runner,
    );

Future<void> _pump(WidgetTester tester, Widget w) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: w)));
  await tester.pump(const Duration(milliseconds: 16));
}

void main() {
  testWidgets('en vivo: chips, pin "Tú"; tocar apaga el seguimiento y "Seguir" lo reactiva', (tester) async {
    await _pump(tester, LiveFollow3DView(scene: _scene(_pts), snapshot: _snap(live: true)));
    expect(find.text('0.90 km'), findsOneWidget);
    expect(find.text('Tú'), findsOneWidget);
    expect(find.textContaining('AWS Terrain Tiles'), findsOneWidget);
    expect(find.textContaining('altitud del GPS'), findsOneWidget);
    expect(find.text('Seguir'), findsNothing);

    await tester.drag(find.byKey(const ValueKey('follow3d-viewport')), const Offset(-60, 20));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Seguir'), findsOneWidget);

    await tester.tap(find.text('Seguir'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Seguir'), findsNothing);

    // Llega un punto nuevo: la cámara converge y se detiene.
    final more = [..._pts, const LatLng(-12.0915, -77.0298)];
    await _pump(tester, LiveFollow3DView(scene: _scene(more), snapshot: _snap(live: true)));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('espectador dice "Ahora"; compacto sin chips y con Ampliar', (tester) async {
    var expanded = false;
    await _pump(
      tester,
      SizedBox(
        height: 300,
        child: LiveFollow3DView(
          scene: _scene(_pts),
          snapshot: _snap(live: true, runner: false),
          compact: true,
          onExpand: () => expanded = true,
        ),
      ),
    );
    expect(find.text('Ahora'), findsOneWidget);
    expect(find.text('0.90 km'), findsNothing);
    await tester.tap(find.text('Ampliar'));
    expect(expanded, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('carrera terminada: vista general, sin pin ni tickers vivos', (tester) async {
    await _pump(tester, LiveFollow3DView(scene: _scene(_pts), snapshot: _snap(live: false)));
    expect(find.text('Tú'), findsNothing);
    expect(find.text('Seguir'), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
