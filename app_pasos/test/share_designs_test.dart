import 'dart:math' as math;

import 'package:app_pasos/models/route.dart';
import 'package:app_pasos/models/route_card_template.dart';
import 'package:app_pasos/utils/share_route.dart';
import 'package:app_pasos/widgets/aura_card_builder.dart';
import 'package:app_pasos/widgets/aura_pro_templates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// Recta hacia el norte: un punto cada ~11 m (0.0001°).
List<LatLng> _line(int n) => [for (var i = 0; i < n; i++) LatLng(-12.1 + i * 0.0001, -77.03)];

void main() {
  group('trimEndsRange', () {
    test('oculta ~200 m de cada lado en una ruta larga', () {
      final pts = [for (final p in _line(300)) Coordinate(lat: p.latitude, lng: p.longitude)];
      final (start, end) = trimEndsRange(pts);
      final cum = cumulativeMeters(pts);
      expect(cum[start], greaterThanOrEqualTo(200));
      expect(cum.last - cum[end - 1], greaterThanOrEqualTo(200));
      expect(cum[start], lessThan(215));
    });

    test('ruta corta: oculta como máximo el 15 % por lado', () {
      final pts = [for (final p in _line(40)) Coordinate(lat: p.latitude, lng: p.longitude)];
      final (start, end) = trimEndsRange(pts);
      final cum = cumulativeMeters(pts);
      expect(cum[start], lessThanOrEqualTo(cum.last * 0.15 + 12));
      expect(end - start, greaterThan(pts.length ~/ 2));
    });

    test('muy pocos puntos: no recorta', () {
      final pts = [for (final p in _line(3)) Coordinate(lat: p.latitude, lng: p.longitude)];
      expect(trimEndsRange(pts), (0, 3));
    });
  });

  group('rollingPaces', () {
    test('ritmo constante de 5:00/km', () {
      final pts = [for (final p in _line(200)) Coordinate(lat: p.latitude, lng: p.longitude)];
      final cum = cumulativeMeters(pts);
      final t0 = DateTime(2026, 12, 1, 7);
      // 300 s por km → tiempo proporcional a la distancia.
      final times = [for (final m in cum) t0.add(Duration(milliseconds: (m * 300).round()))];
      final paces = rollingPaces(pts, times);
      for (final p in paces) {
        expect(p, closeTo(300, 1));
      }
    });

    test('sin horas alineadas: todo desconocido', () {
      final pts = [for (final p in _line(10)) Coordinate(lat: p.latitude, lng: p.longitude)];
      expect(rollingPaces(pts, const []), everyElement(0));
    });

    test('paceRange y paceColor: rápido rojo, lento azul', () {
      final paces = [for (var i = 0; i < 50; i++) 240.0 + i * 4]; // 4:00 → 7:16
      final range = paceRange(paces)!;
      expect(range.$1, lessThan(range.$2));
      expect(paceColor(range.$1, range), kPaceFastColor);
      expect(paceColor(range.$2, range), kPaceSlowColor);
      expect(formatSharePace(305), '5:05');
    });
  });

  group('AuraData', () {
    test('withHiddenEnds recorta coordenadas y ritmos alineados', () {
      final pts = _line(300);
      final t0 = DateTime(2026, 12, 1, 7);
      final data = AuraData.fromRun(
        distanceKm: 3.3,
        duration: const Duration(minutes: 18),
        routePoints: pts,
        routeTimes: [for (var i = 0; i < pts.length; i++) t0.add(Duration(seconds: i * 3))],
        cheers: const {
          'total': 12,
          'supporters': 4,
          'byType': {'turbo': 5, 'agua': 0},
          'topSupporters': [
            {'name': 'Ana', 'count': 6},
          ],
        },
      );
      expect(data.pointPaces.length, pts.length);
      expect(data.cheersByType, {'turbo': 5});
      expect(data.topSupporterName, 'Ana');
      final hidden = data.withHiddenEnds();
      expect(hidden.coordinates.length, lessThan(pts.length));
      expect(hidden.pointPaces.length, hidden.coordinates.length);
      expect(hidden.distanceKm, 3.3);
      expect(hidden.cheersTotal, 12);
    });
  });

  group('plantillas para compartir', () {
    final pts = [
      for (var i = 0; i < 400; i++)
        LatLng(-12.12 + 0.004 * math.sin(i / 60), -77.03 + 0.006 * math.cos(i / 45) + i * 0.00002),
    ];
    final t0 = DateTime(2026, 12, 1, 7);
    final data = AuraData.fromRun(
      distanceKm: 10.42,
      duration: const Duration(minutes: 54, seconds: 10),
      routePoints: pts,
      routeTimes: [for (var i = 0; i < pts.length; i++) t0.add(Duration(seconds: i * 8 + (i % 7) * 2))],
      title: 'Malecón al amanecer con amigos del club',
      date: DateTime(2026, 12, 14),
      elevationGain: 85,
      cheers: const {
        'total': 31,
        'supporters': 23,
        'byType': {'turbo': 12, 'aplausos': 9, 'agua': 4, 'voz': 6},
        'topSupporters': [
          {'name': 'María', 'count': 9},
        ],
      },
    );

    const types = [
      TemplateType.lineaArte,
      TemplateType.ritmoColor,
      TemplateType.stickerDatos,
      TemplateType.animos,
      TemplateType.textoLimpio,
      TemplateType.bandaDatos,
      TemplateType.soloRuta,
      TemplateType.etiqueta,
      TemplateType.editorial,
      TemplateType.suizo,
      TemplateType.marco,
      TemplateType.fichaTecnica,
    ];

    // Las clásicas antes se pintaban con px fijos y se cortaban en tarjetas
    // angostas (día "DOMI", km incompleto): ahora escalan con el ancho.
    for (final type in [TemplateType.cartografo, TemplateType.diario, TemplateType.timeline, TemplateType.cyberHud]) {
      for (final width in [140.0, 360.0]) {
        testWidgets('${type.displayName} a ${width.toInt()} px entra completa', (tester) async {
          tester.view.physicalSize = const Size(1080, 2400);
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(MaterialApp(
            home: Center(
              child: SizedBox(
                width: width,
                child: AuraCardBuilder(templateType: type, data: data, metricsConfig: const AuraMetricsConfig()),
              ),
            ),
          ));
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text('HybridPace'), findsOneWidget);
        });
      }
    }

    test('valor y unidad se separan para la tipografía', () {
      expect(shareSplitValue('5:12 /km'), ('5:12', '/km'));
      expect(shareSplitValue('54:10'), ('54:10', ''));
      expect(shareSplitValue('+85 m'), ('+85', 'm'));
    });

    test('los diseños sin fondo son transparentes', () {
      for (final t in [TemplateType.textoLimpio, TemplateType.bandaDatos, TemplateType.soloRuta, TemplateType.etiqueta]) {
        expect(t.isTransparent, isTrue);
        expect(t.supportsFormats, isTrue);
      }
      expect(TemplateType.editorial.isTransparent, isFalse);
    });

    for (final type in types) {
      for (final format in ShareFormat.values) {
        testWidgets('${type.displayName} en ${format.label} se dibuja sin errores', (tester) async {
          // Ventana de celular (la de prueba es 800×600 y no cabe 9:16).
          tester.view.physicalSize = const Size(1080, 2400);
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              home: Center(
                child: SizedBox(
                  width: 360,
                  child: AuraCardBuilder(
                    templateType: type,
                    data: data.withHiddenEnds(),
                    metricsConfig: const AuraMetricsConfig(),
                    aspectRatio: format.ratio,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          final size = tester.getSize(find.byType(AuraCardBuilder));
          expect(size.width / size.height, closeTo(format.ratio, 0.01));
          expect(find.text('HybridPace'), findsOneWidget);
        });
      }
    }
  });
}
