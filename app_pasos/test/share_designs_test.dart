import 'dart:math' as math;

import 'package:app_pasos/models/cover_style.dart';
import 'package:app_pasos/models/route.dart';
import 'package:app_pasos/models/wallet.dart';
import 'package:app_pasos/models/route_card_template.dart';
import 'package:app_pasos/utils/share_route.dart';
import 'package:app_pasos/widgets/aura_card_builder.dart';
import 'package:app_pasos/widgets/aura_photo_templates.dart';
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
      TemplateType.rutaFirma,
      TemplateType.pulsoRitmo,
      TemplateType.constelacion,
      TemplateType.lineaMetro,
      TemplateType.boletoCombi,
      TemplateType.recortePeriodico,
      TemplateType.ofertaBodega,
      TemplateType.tableroAuto,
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

  group('bocetos: datos por km', () {
    final pts = _line(1000); // ~11 km en recta
    final t0 = DateTime(2026, 12, 1, 6, 30);
    // 5:00/km salvo el km 4, que va a 4:00/km.
    final cum = cumulativeMeters([for (final p in pts) Coordinate(lat: p.latitude, lng: p.longitude)]);
    final times = <DateTime>[];
    for (final m in cum) {
      final km = m / 1000;
      final secs = km <= 3 ? km * 300 : (km <= 4 ? 900 + (km - 3) * 240 : 1140 + (km - 4) * 300);
      times.add(t0.add(Duration(milliseconds: (secs * 1000).round())));
    }
    final data = AuraData.fromRun(
      distanceKm: cum.last / 1000,
      duration: Duration(seconds: (times.last.difference(t0).inSeconds)),
      routePoints: pts,
      routeTimes: times,
    );

    test('parciales por km y el más rápido', () {
      expect(data.kmSplits.length, (cum.last / 1000).floor());
      expect(data.kmSplits[0].seconds, closeTo(300, 2));
      expect(fastestSplitIndex(data.kmSplits), 3);
      expect(data.kmSplits[3].seconds, closeTo(240, 2));
      expect(data.kmSplits[4].elapsed.inSeconds, closeTo(1440, 2));
    });

    test('ocultar inicio y fin no corre los km', () {
      final hidden = data.withHiddenEnds();
      expect(hidden.kmAlong.length, hidden.coordinates.length);
      expect(hidden.kmAlong.first, greaterThan(0.15));
      expect(hidden.kmAlong.last, lessThan(data.distanceKm - 0.15));
      expect(hidden.kmSplits.length, data.kmSplits.length);
    });

    test('sin horas no hay parciales', () {
      final noTimes = AuraData.fromRun(distanceKm: 10, duration: const Duration(minutes: 50), routePoints: pts);
      expect(noTimes.kmSplits, isEmpty);
      expect(kmSplitsFromTimes(const [0, 1, 2], [t0, null, null]), isEmpty);
    });

    test('estaciones del metro: paso redondo y nada pegado a la meta', () {
      expect(metroStops(21.1), [5, 10, 15, 20].where((k) => 21.1 - k >= 2).toList());
      expect(metroStops(10, maxStops: 4), [2, 4, 6, 8]);
      expect(metroStops(42.2, maxStops: 4), [10, 20, 30, 40].where((k) => 42.2 - k >= 4).toList());
      expect(metroStops(1.2), isEmpty);
      expect(metroLineName(21.1), 'LÍNEA 21K');
      expect(metroLineName(42.2), 'LÍNEA 42K');
      expect(metroLineName(7.4), 'LÍNEA 7K');
      expect(formatClock(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
      expect(formatClock(const Duration(minutes: 26, seconds: 10)), '26:10');
    });

    test('titular del periódico según hora y distancia', () {
      expect(newspaperHeadline(10.2, DateTime(2026, 12, 16, 5, 40)), 'Madruga y suma 10K antes del desayuno');
      expect(newspaperHeadline(21.1, DateTime(2026, 12, 16, 7)), contains('21K'));
      expect(newspaperHeadline(42.2, DateTime(2026, 12, 16, 7)), contains('42K'));
      expect(newspaperHeadline(5.3, DateTime(2026, 12, 13)), 'Cambia el sofá del domingo por 5,3K');
      expect(ticketNumber(10, DateTime(2026, 12, 16, 7)), hasLength(6));
      expect(ticketNumber(10, DateTime(2026, 12, 16, 7)), ticketNumber(10, DateTime(2026, 12, 16, 7)));
    });

    test('velocímetro: escala por defecto y corrida en bici', () {
      expect(parsePaceSeconds('5:12'), 312);
      expect(parsePaceSeconds('--'), isNull);
      expect(gaugeRange(312), (420, 240));
      final (slow, fast) = gaugeRange(130); // 2:10 /km
      expect(fast, lessThanOrEqualTo(130));
      expect(slow - fast, 180);
    });

    test('constelación: una estrella por km más salida', () {
      final sky = constellationStars(data.coordinates, data.kmAlong, data.distanceKm, data.kmSplits);
      expect(sky.stars.length, data.distanceKm.floor() + 1 + (data.distanceKm % 1 > 0.3 ? 1 : 0));
      expect(sky.fastest, 4); // km 4
    });
  });

  group('video', () {
    test('recorte centrado, par y con la proporción pedida', () {
      final r = videoCropRect(const Size(1920, 1080), 9 / 16);
      expect(r.height, 1080);
      expect(r.width, 606);
      expect(r.x, 656);
      expect(r.y, 0);
      final v = videoCropRect(const Size(1080, 1920), 4 / 5);
      expect((v.width, v.height, v.x), (1080, 1350, 0));
      expect(v.y, 284);
      for (final x in [r.x, r.y, r.width, r.height, v.y]) {
        expect(x.isEven, isTrue);
      }
      expect(videoOutputSize(9 / 16), const Size(1080, 1920));
      expect(videoOutputSize(1), const Size(1080, 1080));
    });
  });

  group('grupos de la galería', () {
    test('cada diseño está en algún grupo de estilo', () {
      for (final t in TemplateType.values) {
        final style = t.groups.difference({ShareGroup.sinFondo, ShareGroup.clasicas, ShareGroup.video, ShareGroup.conFoto});
        expect(style.isNotEmpty || t.isTransparent || !t.isCover, isTrue, reason: t.displayName);
        expect(t.groups, isNotEmpty, reason: t.displayName);
      }
    });

    test('sobre video solo van diseños con formatos y gratis', () {
      for (final t in ShareGroup.video.types) {
        expect(t.supportsFormats, isTrue, reason: t.displayName);
        expect(premiumCoverItems.containsKey(t), isFalse, reason: t.displayName);
      }
      expect(ShareGroup.peru.types, {TemplateType.boletoCombi, TemplateType.recortePeriodico, TemplateType.ofertaBodega});
    });

    testWidgets('con fondo oculto el diseño no pinta la foto', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final data = AuraData.fromRun(distanceKm: 5, duration: const Duration(minutes: 27), routePoints: _line(500));
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            child: AuraCardBuilder(
              templateType: TemplateType.lineaMetro,
              data: data,
              metricsConfig: const AuraMetricsConfig(),
              style: const CoverStyle(hideBackground: true),
            ),
          ),
        ),
      ));
      expect(find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFF1E1D1B)), findsNothing);
      expect(find.text('HybridPace'), findsOneWidget);
    });
  });
}
