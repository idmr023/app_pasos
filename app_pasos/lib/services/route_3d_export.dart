import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:app_pasos/utils/run_analysis.dart';
import 'package:app_pasos/utils/terrain_3d.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

/// Datos de la carrera para los textos de la imagen.
class Route3DStats {
  final String title;
  final DateTime? date;
  final double distanceKm;
  final Duration duration;

  const Route3DStats({required this.title, this.date, required this.distanceKm, required this.duration});

  double get paceMinPerKm => distanceKm > 0.01 ? duration.inMilliseconds / 60000 / distanceKm : 0;
}

enum Route3DExport {
  /// 1080×1920 con fondo, ideal para historias de Instagram/WhatsApp.
  story,

  /// 1080×1350 con fondo transparente: se pega sobre una foto propia.
  sticker,
}

/// Dibuja la escena 3D + textos fuera de pantalla y devuelve un PNG.
/// No depende de widgets montados: sirve aunque la vista no esté visible.
Future<Uint8List> renderRoute3DImage({
  required Scene3D scene,
  required Camera3D camera,
  required double exaggeration,
  required bool satellite,
  RouteColorMode colorMode = RouteColorMode.uniform,
  required Route3DStats stats,
  Route3DExport kind = Route3DExport.story,
}) async {
  final story = kind == Route3DExport.story;
  final w = 1080.0, h = story ? 1920.0 : 1350.0;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, w, h));

  if (story) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, h),
          const [Color(0xFF0B1022), Color(0xFF151A3A), Color(0xFF2A1430)],
          const [0, 0.55, 1],
        ),
    );
    // Halo naranja detrás de la maqueta.
    canvas.drawCircle(
      Offset(w / 2, h * 0.47),
      w * 0.55,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w / 2, h * 0.47),
          w * 0.55,
          [const Color(0xFFFF6B35).withValues(alpha: 0.28), const Color(0x00FF6B35)],
        ),
    );
  }

  // ── Encabezado ──
  final top = story ? 150.0 : 40.0;
  _text(canvas, 'HybridPace · RECORRIDO 3D', Offset(w / 2, top), 30, const Color(0xFFFF8A5B), weight: FontWeight.w800, letter: 4);
  _text(canvas, stats.title, Offset(w / 2, top + 52), story ? 62 : 54, Colors.white, weight: FontWeight.w900, maxWidth: w - 120);
  if (stats.date != null) {
    _text(canvas, _dateLabel(stats.date!), Offset(w / 2, top + (story ? 140 : 128)), 32, Colors.white70);
  }

  // ── Maqueta 3D ──
  final sceneRect = story ? Rect.fromLTWH(0, 330, w, 1050) : Rect.fromLTWH(0, 200, w, 860);
  canvas.save();
  canvas.translate(sceneRect.left, sceneRect.top);
  Route3DPainter(
    scene: scene,
    camera: camera,
    exaggeration: exaggeration,
    satellite: satellite,
    colorMode: colorMode,
    centerYFactor: 0.5,
  ).paint(canvas, sceneRect.size);
  canvas.restore();

  // ── Métricas ──
  final statsY = story ? 1420.0 : 1095.0;
  final items = <(String, String)>[
    (stats.distanceKm.toStringAsFixed(2), 'km'),
    (formatRunDuration(stats.duration), 'tiempo'),
    (stats.paceMinPerKm > 0 ? formatPace(stats.paceMinPerKm) : '--', 'min/km'),
    ('+${scene.gain.round()}', 'm desnivel'),
  ];
  final colW = (w - 80) / items.length;
  for (var i = 0; i < items.length; i++) {
    final cx = 40 + colW * i + colW / 2;
    _text(canvas, items[i].$1, Offset(cx, statsY), 64, Colors.white, weight: FontWeight.w900, shadow: !story);
    _text(canvas, items[i].$2.toUpperCase(), Offset(cx, statsY + 82), 26, Colors.white70, letter: 2, shadow: !story);
  }

  // ── Perfil de elevación ──
  if (story) {
    _elevationProfile(canvas, scene, Rect.fromLTWH(80, 1590, w - 160, 170));
    _text(
      canvas,
      'Altitud ${scene.minAltitude.round()}–${scene.maxAltitude.round()} m',
      Offset(w / 2, 1775),
      26,
      Colors.white60,
    );
  }

  _text(canvas, scene.terrain.realElevation ? TerrainLoader.attribution : 'Relieve según el GPS',
      Offset(w / 2, h - (story ? 70 : 40)), 20, Colors.white38, shadow: !story);

  final picture = rec.endRecording();
  final image = await picture.toImage(w.round(), h.round());
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void _elevationProfile(Canvas canvas, Scene3D scene, Rect r) {
  final hs = scene.routeHeightsAbs;
  final cum = scene.routeCumMeters;
  if (hs.length < 2 || cum.last <= 0) return;
  final lo = hs.reduce(math.min), hi = hs.reduce(math.max);
  final range = math.max(10.0, hi - lo);
  Offset at(int i) => Offset(
        r.left + r.width * cum[i] / cum.last,
        r.bottom - r.height * ((hs[i] - lo) / range) * 0.9 - r.height * 0.05,
      );
  final area = Path()..moveTo(r.left, r.bottom);
  for (var i = 0; i < hs.length; i++) {
    final p = at(i);
    area.lineTo(p.dx, p.dy);
  }
  area
    ..lineTo(r.right, r.bottom)
    ..close();
  canvas.drawPath(
    area,
    Paint()
      ..shader = ui.Gradient.linear(
        r.topCenter,
        r.bottomCenter,
        [const Color(0xFFFF6B35).withValues(alpha: 0.75), const Color(0xFFFF6B35).withValues(alpha: 0.05)],
      ),
  );
  final line = Paint()
    ..strokeWidth = 5
    ..strokeCap = StrokeCap.round;
  for (var i = 1; i < hs.length; i++) {
    line.color = scene.routeColors[i - 1];
    canvas.drawLine(at(i - 1), at(i), line);
  }
}

void _text(
  Canvas canvas,
  String text,
  Offset center,
  double size,
  Color color, {
  FontWeight weight = FontWeight.w600,
  double letter = 0,
  double? maxWidth,
  bool shadow = false,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontWeight: weight,
        letterSpacing: letter,
        shadows: shadow ? const [Shadow(color: Colors.black87, blurRadius: 8)] : null,
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
    maxLines: 2,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth ?? 1000);
  tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy));
}

const _months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

String _dateLabel(DateTime d) {
  final l = d.toLocal();
  return '${l.day} ${_months[l.month - 1]} ${l.year} · ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}
