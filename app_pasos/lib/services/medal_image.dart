import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Medalla de récord personal para compartir (1080×1350, PNG). Se dibuja con
/// Canvas puro: no depende de ningún widget en pantalla.
Future<Uint8List> renderMedalImage({
  required String label, // "5K"
  required String time, // "24:51"
  required String pace, // "4:58 /km"
  required String date,
  String? improvement, // "−0:42 vs tu récord anterior"
}) async {
  const w = 1080.0;
  const h = 1350.0;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec, const Rect.fromLTWH(0, 0, w, h));

  c.drawRect(
    const Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.linear(const Offset(0, 0), const Offset(w, h), [
        const Color(0xFF0A0E18),
        const Color(0xFF1B2440),
        const Color(0xFF3B1E54),
      ], [0, 0.6, 1]),
  );

  // Rayos
  final center = const Offset(w / 2, 560);
  final rays = Paint()..color = const Color(0x22F59E0B);
  for (var i = 0; i < 24; i++) {
    final a = i * math.pi / 12;
    final path = Path()
      ..moveTo(center.dx, center.dy)
      ..lineTo(center.dx + 900 * math.cos(a - 0.06), center.dy + 900 * math.sin(a - 0.06))
      ..lineTo(center.dx + 900 * math.cos(a + 0.06), center.dy + 900 * math.sin(a + 0.06))
      ..close();
    c.drawPath(path, rays);
  }

  // Cinta
  final ribbon = Paint()..color = const Color(0xFF3B82F6);
  c.drawPath(
    Path()
      ..moveTo(w / 2 - 170, 120)
      ..lineTo(w / 2 - 40, 120)
      ..lineTo(w / 2 + 40, 360)
      ..lineTo(w / 2 - 90, 360)
      ..close(),
    ribbon,
  );
  c.drawPath(
    Path()
      ..moveTo(w / 2 + 170, 120)
      ..lineTo(w / 2 + 40, 120)
      ..lineTo(w / 2 - 40, 360)
      ..lineTo(w / 2 + 90, 360)
      ..close(),
    Paint()..color = const Color(0xFFFF6B35),
  );

  // Medalla
  c.drawCircle(center, 250, Paint()..color = const Color(0xFFB7791F));
  c.drawCircle(
    center,
    232,
    Paint()
      ..shader = ui.Gradient.radial(center.translate(-60, -80), 300, [
        const Color(0xFFFFE08A),
        const Color(0xFFF59E0B),
        const Color(0xFFB45309),
      ], [0, 0.55, 1]),
  );
  c.drawCircle(
    center,
    190,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..color = const Color(0x88FFFFFF),
  );

  void text(String s, double y, double size, Color color, {FontWeight weight = FontWeight.w800, double maxW = w - 120}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: size, color: color, fontWeight: weight, letterSpacing: 0.4),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: maxW);
    tp.paint(c, Offset((w - tp.width) / 2, y));
  }

  text('PR', center.dy - 150, 56, const Color(0xFF7C2D12));
  text(label, center.dy - 95, 150, const Color(0xFF451A03), maxW: 400);
  text('RÉCORD PERSONAL', 870, 44, const Color(0xFFF59E0B));
  text(time, 935, 150, const Color(0xFFF8FAFC));
  text(pace, 1105, 48, const Color(0xFF98A2B3), weight: FontWeight.w600);
  if (improvement != null) text(improvement, 1170, 40, const Color(0xFF10B981), weight: FontWeight.w700);
  text('$date · HybridPace', 1265, 34, const Color(0xFF5C6675), weight: FontWeight.w600);

  final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
