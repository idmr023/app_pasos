import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:app_pasos/screens/tracking/route_3d_screen.dart';
import 'package:app_pasos/services/route_3d_export.dart';
import 'package:app_pasos/utils/contour_bands.dart';
import 'package:app_pasos/utils/terrain_3d.dart';
import 'package:app_pasos/widgets/exploded_route_view.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

/// Cono sintético alrededor de Lima y una ruta que sube la ladera.
(Scene3D, ContourBands) _fixture() {
  const n = 48;
  const bounds = TerrainBounds(-77.04, -77.02, -12.11, -12.09);
  final heights = Float64List(n * n);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final d = math.sqrt(math.pow(x / (n - 1) - .5, 2) + math.pow(y / (n - 1) - .5, 2));
      heights[y * n + x] = 210 - 140 * d;
    }
  }
  final terrain = Terrain3D(n: n, heights: heights, bounds: bounds, realElevation: true);
  // De la esquina suroeste hacia la cumbre y un poco más allá.
  final route = [
    for (var i = 0; i <= 40; i++) LatLng(-12.108 + i * 0.0002, -77.038 + i * 0.0002),
  ];
  final scene = Scene3D.build(terrain, route);
  return (scene, ContourBands.fromGrid(heights, n));
}

const _stats = Route3DStats(title: 'Subida al cerro', distanceKm: 1.25, duration: Duration(minutes: 8));

Future<void> _pumpView(WidgetTester tester, Widget view) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
  await tester.pump(const Duration(milliseconds: 16));
}

void main() {
  testWidgets('capas: tarjetas, desarmar/armar, giro y recorrido', (tester) async {
    final (scene, bands) = _fixture();
    expect(bands.count, greaterThan(2));
    await _pumpView(tester, ExplodedRouteView(scene: scene, bands: bands, stats: _stats));

    expect(find.text('DISTANCIA'), findsOneWidget);
    expect(find.textContaining('Salida'), findsWidgets);
    expect(find.text('Desarmar'), findsOneWidget);

    // A los 350 ms se desarma sola.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Armar'), findsOneWidget);

    await tester.tap(find.text('Armar'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Desarmar'), findsOneWidget);

    // Girar con un arrastre no debe romper nada.
    await tester.drag(find.byKey(const ValueKey('exploded-viewport')), const Offset(-80, 30));
    await tester.pump(const Duration(milliseconds: 100));

    // Tocar "B" (cumbre) mueve el recorrido.
    expect(find.text('Desliza para recorrer'), findsOneWidget);
    await tester.tap(find.text('B'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining(RegExp(r'^km ')), findsWidgets);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('capas en vertical (celular): tarjetas debajo del mapa', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (scene, bands) = _fixture();
    await _pumpView(tester, ExplodedRouteView(scene: scene, bands: bands, stats: _stats));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('DISTANCIA'), findsOneWidget);
    await tester.tap(find.text('A'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining(RegExp(r'^km ')), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('capas en vivo: pin "Tú" e insignia EN VIVO', (tester) async {
    final (scene, bands) = _fixture();
    await _pumpView(
      tester,
      ExplodedRouteView(scene: scene, bands: bands, stats: _stats, live: true, nowLabel: 'Tú', startAssembled: false),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('EN VIVO'), findsOneWidget);
    expect(find.textContaining('Tú · 1.25 km'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('capas compacta: sin tarjetas, con Ampliar', (tester) async {
    final (scene, bands) = _fixture();
    var expanded = false;
    await _pumpView(
      tester,
      SizedBox(
        height: 300,
        child: ExplodedRouteView(scene: scene, bands: bands, stats: _stats, compact: true, onExpand: () => expanded = true),
      ),
    );
    expect(find.text('DISTANCIA'), findsNothing);
    expect(find.text('Separación'), findsNothing);
    await tester.tap(find.text('Ampliar'));
    expect(expanded, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('capas sin relieve: maqueta plana con aviso', (tester) async {
    final (scene, _) = _fixture();
    await _pumpView(tester, ExplodedRouteView(scene: scene, bands: ContourBands.flat(base: 100), stats: _stats));
    expect(find.textContaining('la maqueta queda plana'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Route3DScreen: "Vista por capas" y vuelta al terreno', (tester) async {
    final pts = [for (var i = 0; i <= 60; i++) LatLng(-12.10 + i * 0.0003, -77.03 + (i % 7) * 0.0001)];
    final alts = [for (var i = 0; i <= 60; i++) 50.0 + i];
    await tester.pumpWidget(MaterialApp(
      home: Route3DScreen(points: pts, altitudes: alts, stats: _stats, initialMode: Route3DViewMode.layers),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 100));
    // Sin red: terreno plano → capas sin curvas, con aviso.
    expect(find.text('Desarmar'), findsOneWidget);
    expect(find.textContaining('la maqueta queda plana'), findsOneWidget);
    await tester.tap(find.byTooltip('Volver al 3D'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Seguir'), findsOneWidget);
    await tester.tap(find.byTooltip('Vista por capas'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Separación'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
