import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:app_pasos/screens/tracking/route_3d_screen.dart';
import 'package:app_pasos/services/route_3d_export.dart';

void main() {
  testWidgets('vista 3D: sin red usa la altitud del GPS y permite compartir', (tester) async {
    // flutter_test bloquea la red (las teselas responden 400): es el caso
    // "sin conexión", que debe mostrar la maqueta igual.
    final pts = [for (var i = 0; i <= 60; i++) LatLng(-12.10 + i * 0.0003, -77.03 + (i % 7) * 0.0001)];
    final alts = [for (var i = 0; i <= 60; i++) 50.0 + i];
    await tester.pumpWidget(MaterialApp(
      home: Route3DScreen(
        points: pts,
        altitudes: alts,
        stats: const Route3DStats(title: 'Prueba', distanceKm: 2, duration: Duration(minutes: 12)),
      ),
    ));
    expect(find.text('Construyendo el terreno en 3D…'), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('altitud del GPS'), findsOneWidget);
    expect(find.text('Compartir'), findsOneWidget);
    expect(find.text('Seguir'), findsOneWidget);
    // Por defecto la ruta va de un solo color; el chip alterna ritmo/pendiente.
    expect(find.text('Color: Uniforme'), findsOneWidget);
    await tester.tap(find.text('Color: Uniforme'));
    await tester.pump();
    expect(find.text('Color: Pendiente'), findsOneWidget, reason: 'sin tiempos se salta Ritmo');
    expect(find.text('Subida fuerte'), findsOneWidget);
    // Girar con un arrastre no debe romper nada.
    await tester.drag(find.byType(CustomPaint).first, const Offset(-80, 20));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Compartir'));
    // (El giro automático anima siempre: pumpAndSettle no terminaría.)
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Historia 9:16'), findsOneWidget);
    expect(find.text('Sticker transparente'), findsOneWidget);
    // Cerrar para que el Ticker no quede vivo.
    await tester.pumpWidget(const SizedBox());
  });
}
