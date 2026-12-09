import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Estado de ánimo del avatar del coach (lo decide el backend: `mood`).
enum CoachMood { happy, cheer, curious, proud, calm, worried, sleepy }

CoachMood coachMoodFrom(String? s) => CoachMood.values.firstWhere((m) => m.name == s, orElse: () => CoachMood.happy);

enum CoachAccessory { headband, cap, none }

/// Apariencia del avatar. El diseño final aún está por definir: este es un
/// personaje dibujado (sin assets) que cada usuario puede personalizar.
/// Para cambiarlo por Rive/Lottie/imagen basta con reemplazar [CoachAvatar]
/// manteniendo `mood` y `size`.
class CoachAvatarStyle {
  final String name;
  final Color color;
  final CoachAccessory accessory;
  const CoachAvatarStyle({this.name = 'Coach', this.color = const Color(0xFFFF6B35), this.accessory = CoachAccessory.headband});

  static const palette = [Color(0xFFFF6B35), Color(0xFF3B82F6), Color(0xFF10B981), Color(0xFFA855F7), Color(0xFFF59E0B), Color(0xFFEC4899)];

  CoachAvatarStyle copyWith({String? name, Color? color, CoachAccessory? accessory}) =>
      CoachAvatarStyle(name: name ?? this.name, color: color ?? this.color, accessory: accessory ?? this.accessory);

  static const _kName = 'coach_avatar_name';
  static const _kColor = 'coach_avatar_color';
  static const _kAcc = 'coach_avatar_accessory';

  static Future<CoachAvatarStyle> load() async {
    final p = await SharedPreferences.getInstance();
    final c = p.getInt(_kColor);
    return CoachAvatarStyle(
      name: (p.getString(_kName) ?? '').trim().isEmpty ? 'Coach' : p.getString(_kName)!.trim(),
      color: c == null ? const Color(0xFFFF6B35) : Color(c),
      accessory: CoachAccessory.values.firstWhere((a) => a.name == p.getString(_kAcc), orElse: () => CoachAccessory.headband),
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kName, name);
    await p.setInt(_kColor, color.toARGB32());
    await p.setString(_kAcc, accessory.name);
  }
}

/// Avatar animado: respira (sube y baja), parpadea y cambia de cara según el
/// ánimo. Con [animate] en false queda quieto (tests, listas largas).
class CoachAvatar extends StatefulWidget {
  final CoachMood mood;
  final double size;
  final CoachAvatarStyle style;
  final bool animate;
  const CoachAvatar({super.key, this.mood = CoachMood.happy, this.size = 72, this.style = const CoachAvatarStyle(), this.animate = true});

  @override
  State<CoachAvatar> createState() => _CoachAvatarState();
}

class _CoachAvatarState extends State<CoachAvatar> with TickerProviderStateMixin {
  late final AnimationController _bob = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  late final AnimationController _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 160));
  Timer? _blinkTimer;
  final _rnd = math.Random();

  @override
  void initState() {
    super.initState();
    if (widget.animate) _start();
  }

  void _start() {
    _bob.repeat();
    _scheduleBlink();
  }

  void _scheduleBlink() {
    _blinkTimer?.cancel();
    _blinkTimer = Timer(Duration(milliseconds: 2200 + _rnd.nextInt(2600)), () async {
      if (!mounted) return;
      await _blink.forward(from: 0);
      if (!mounted) return;
      await _blink.reverse();
      if (mounted) _scheduleBlink();
    });
  }

  @override
  void didUpdateWidget(CoachAvatar old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_bob.isAnimating) _start();
    if (!widget.animate) {
      _bob.stop();
      _blinkTimer?.cancel();
    }
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _bob.dispose();
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${widget.style.name}, tu coach',
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: Listenable.merge([_bob, _blink]),
          builder: (_, __) => CustomPaint(
            painter: CoachAvatarPainter(mood: widget.mood, style: widget.style, phase: _bob.value, blink: _blink.value),
          ),
        ),
      ),
    );
  }
}

class CoachAvatarPainter extends CustomPainter {
  final CoachMood mood;
  final CoachAvatarStyle style;
  final double phase; // 0..1 ciclo de respiración
  final double blink; // 0 abierto … 1 cerrado

  CoachAvatarPainter({required this.mood, required this.style, this.phase = 0, this.blink = 0});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final t = phase * 2 * math.pi;
    final energetic = mood == CoachMood.cheer || mood == CoachMood.proud;
    final bob = math.sin(t) * s * (energetic ? 0.045 : mood == CoachMood.sleepy ? 0.015 : 0.03);
    final squash = 1 + math.sin(t) * (energetic ? 0.03 : 0.015);

    // Sombra en el piso: más chica cuando el cuerpo sube.
    final shadowW = s * 0.5 * (1 - bob / s);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(s / 2, s * 0.94), width: shadowW, height: s * 0.07),
      Paint()..color = Colors.black.withValues(alpha: 0.28),
    );

    canvas.save();
    canvas.translate(0, -bob);
    final c = Offset(s / 2, s * 0.53);
    final bodyW = s * 0.74 / squash;
    final bodyH = s * 0.7 * squash;
    final body = Rect.fromCenter(center: c, width: bodyW, height: bodyH);
    final base = style.color;
    final dark = Color.lerp(base, Colors.black, 0.35)!;
    final light = Color.lerp(base, Colors.white, 0.35)!;

    // Brazos (detrás del cuerpo). En "cheer" saludan arriba.
    final armPaint = Paint()..color = dark;
    final wave = math.sin(t * 2) * 0.35;
    for (final side in [-1.0, 1.0]) {
      canvas.save();
      final shoulder = Offset(c.dx + side * bodyW * 0.44, c.dy + bodyH * 0.05);
      canvas.translate(shoulder.dx, shoulder.dy);
      final up = energetic && (mood == CoachMood.cheer || side > 0);
      final angle = up ? side * (-2.3 + (side > 0 ? wave : -wave)) : side * (0.5 + math.sin(t) * 0.08);
      canvas.rotate(angle);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(-s * 0.05, 0, s * 0.1, s * 0.22), Radius.circular(s * 0.05)),
        armPaint,
      );
      canvas.restore();
    }

    // Cuerpo con degradado.
    canvas.drawOval(
      body,
      Paint()
        ..shader = RadialGradient(center: const Alignment(-0.35, -0.45), radius: 0.95, colors: [light, base, dark], stops: const [0, 0.55, 1])
            .createShader(body),
    );
    // Brillo.
    canvas.drawOval(
      Rect.fromCenter(center: Offset(c.dx - bodyW * 0.22, c.dy - bodyH * 0.28), width: bodyW * 0.22, height: bodyH * 0.12),
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );

    _accessory(canvas, body, s, dark);
    _face(canvas, body, s, t);
    canvas.restore();

    _extras(canvas, s, t, bob);
  }

  void _accessory(Canvas canvas, Rect body, double s, Color dark) {
    final accent = Colors.white;
    switch (style.accessory) {
      case CoachAccessory.headband:
        final y = body.top + body.height * 0.2;
        canvas.save();
        canvas.clipPath(Path()..addOval(body));
        canvas.drawRect(Rect.fromLTRB(body.left, y - s * 0.045, body.right, y + s * 0.045), Paint()..color = accent.withValues(alpha: 0.92));
        canvas.drawRect(Rect.fromLTRB(body.left, y - s * 0.01, body.right, y + s * 0.01), Paint()..color = const Color(0xFFEF4444).withValues(alpha: 0.85));
        canvas.restore();
        // Cintas del nudo.
        final knot = Offset(body.right - body.width * 0.06, y);
        final tail = Paint()
          ..color = accent.withValues(alpha: 0.92)
          ..strokeWidth = s * 0.035
          ..strokeCap = StrokeCap.round;
        final sway = math.sin(phase * 4 * math.pi) * s * 0.02;
        canvas.drawLine(knot, knot + Offset(s * 0.11, s * 0.05 + sway), tail);
        canvas.drawLine(knot, knot + Offset(s * 0.08, s * 0.11 + sway), tail);
      case CoachAccessory.cap:
        final capRect = Rect.fromLTRB(body.left + body.width * 0.08, body.top - body.height * 0.06, body.right - body.width * 0.08, body.top + body.height * 0.42);
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(body.left - s, body.top - s, body.right + s, body.top + body.height * 0.24));
        canvas.drawOval(capRect, Paint()..color = const Color(0xFF1F2937));
        canvas.restore();
        final brim = RRect.fromRectAndRadius(
          Rect.fromLTWH(body.center.dx - body.width * 0.05, body.top + body.height * 0.19, body.width * 0.6, s * 0.06),
          Radius.circular(s * 0.03),
        );
        canvas.drawRRect(brim, Paint()..color = const Color(0xFF111827));
        canvas.drawCircle(Offset(body.center.dx, capRect.top + s * 0.02), s * 0.025, Paint()..color = style.color);
      case CoachAccessory.none:
        break;
    }
  }

  void _face(Canvas canvas, Rect body, double s, double t) {
    final eyeY = body.top + body.height * 0.45;
    final dx = body.width * 0.18;
    final eyeW = s * 0.11;
    final eyeH = s * 0.14;
    final ink = Paint()..color = const Color(0xFF111827);
    final stroke = Paint()
      ..color = const Color(0xFF111827)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.03
      ..strokeCap = StrokeCap.round;

    final closedHappy = mood == CoachMood.cheer || mood == CoachMood.proud;
    for (final side in [-1.0, 1.0]) {
      final e = Offset(body.center.dx + side * dx, eyeY);
      if (closedHappy) {
        // Ojos felices "^ ^".
        final p = Path()
          ..moveTo(e.dx - eyeW / 2, e.dy + eyeH * 0.1)
          ..quadraticBezierTo(e.dx, e.dy - eyeH * 0.5, e.dx + eyeW / 2, e.dy + eyeH * 0.1);
        canvas.drawPath(p, stroke);
        continue;
      }
      if (mood == CoachMood.sleepy) {
        canvas.drawLine(Offset(e.dx - eyeW / 2, e.dy + eyeH * 0.1), Offset(e.dx + eyeW / 2, e.dy + eyeH * 0.1), stroke);
        continue;
      }
      final open = (1 - blink).clamp(0.08, 1.0);
      final eye = Rect.fromCenter(center: e, width: eyeW, height: eyeH * open);
      canvas.drawOval(eye, Paint()..color = Colors.white);
      // Pupila: mira arriba a la derecha si tiene curiosidad.
      final look = mood == CoachMood.curious ? Offset(s * 0.015, -s * 0.02) : Offset(math.sin(t) * s * 0.008, 0);
      canvas.save();
      canvas.clipPath(Path()..addOval(eye));
      canvas.drawCircle(e + look + Offset(0, eyeH * 0.08), eyeW * 0.33, ink);
      canvas.drawCircle(e + look + Offset(-eyeW * 0.1, -eyeH * 0.04), eyeW * 0.1, Paint()..color = Colors.white);
      canvas.restore();
      // Cejas.
      if (mood == CoachMood.worried) {
        // Preocupado: el extremo interior de la ceja sube.
        canvas.drawLine(Offset(e.dx - side * eyeW * 0.6, eyeY - eyeH * 0.98), Offset(e.dx + side * eyeW * 0.5, eyeY - eyeH * 0.72), stroke);
      } else if (mood == CoachMood.curious && side > 0) {
        canvas.drawArc(Rect.fromCenter(center: Offset(e.dx, eyeY - eyeH * 0.85), width: eyeW * 1.2, height: eyeH * 0.5), math.pi * 1.1, math.pi * 0.8, false, stroke);
      }
    }

    // Mejillas.
    if (mood == CoachMood.happy || mood == CoachMood.cheer || mood == CoachMood.proud) {
      final cheek = Paint()..color = const Color(0xFFFF8FA3).withValues(alpha: 0.55);
      for (final side in [-1.0, 1.0]) {
        canvas.drawOval(Rect.fromCenter(center: Offset(body.center.dx + side * dx * 1.65, eyeY + eyeH * 0.65), width: s * 0.09, height: s * 0.05), cheek);
      }
    }

    // Boca.
    final m = Offset(body.center.dx, eyeY + eyeH * 0.95);
    final w = s * 0.16;
    switch (mood) {
      case CoachMood.cheer:
        final p = Path()
          ..moveTo(m.dx - w / 2, m.dy - s * 0.01)
          ..quadraticBezierTo(m.dx, m.dy + s * 0.16, m.dx + w / 2, m.dy - s * 0.01)
          ..close();
        canvas.drawPath(p, ink);
        canvas.save();
        canvas.clipPath(p);
        canvas.drawCircle(Offset(m.dx, m.dy + s * 0.09), s * 0.05, Paint()..color = const Color(0xFFFF6B81));
        canvas.restore();
      case CoachMood.happy:
      case CoachMood.proud:
        final p = Path()
          ..moveTo(m.dx - w / 2, m.dy)
          ..quadraticBezierTo(m.dx, m.dy + s * (mood == CoachMood.proud ? 0.1 : 0.08), m.dx + w / 2, m.dy);
        canvas.drawPath(p, stroke);
      case CoachMood.calm:
        final p = Path()
          ..moveTo(m.dx - w * 0.3, m.dy)
          ..quadraticBezierTo(m.dx, m.dy + s * 0.04, m.dx + w * 0.3, m.dy);
        canvas.drawPath(p, stroke);
      case CoachMood.worried:
        final p = Path()
          ..moveTo(m.dx - w * 0.35, m.dy + s * 0.03)
          ..quadraticBezierTo(m.dx, m.dy - s * 0.02, m.dx + w * 0.35, m.dy + s * 0.03);
        canvas.drawPath(p, stroke);
      case CoachMood.curious:
        canvas.drawOval(Rect.fromCenter(center: m.translate(s * 0.02, s * 0.015), width: s * 0.06, height: s * 0.07), ink);
      case CoachMood.sleepy:
        canvas.drawOval(Rect.fromCenter(center: m.translate(0, s * 0.015), width: s * 0.05, height: s * 0.04), ink);
    }
  }

  void _extras(Canvas canvas, double s, double t, double bob) {
    TextPainter tp(String txt, double fs, Color color) => TextPainter(
          text: TextSpan(text: txt, style: TextStyle(fontSize: fs, color: color, fontWeight: FontWeight.w900)),
          textDirection: TextDirection.ltr,
        )..layout();
    switch (mood) {
      case CoachMood.sleepy:
        final k = (phase * 2) % 1;
        tp('z', s * (0.12 + k * 0.06), Colors.white.withValues(alpha: 1 - k)).paint(canvas, Offset(s * (0.74 + k * 0.08), s * (0.2 - k * 0.15)));
      case CoachMood.worried:
        final drop = Path()
          ..moveTo(s * 0.8, s * 0.24)
          ..quadraticBezierTo(s * 0.86, s * 0.34, s * 0.8, s * 0.36)
          ..quadraticBezierTo(s * 0.74, s * 0.34, s * 0.8, s * 0.24);
        canvas.drawPath(drop, Paint()..color = const Color(0xFF7DD3FC));
      case CoachMood.proud:
      case CoachMood.cheer:
        final tw = (math.sin(t * 2) + 1) / 2;
        final star = Paint()..color = const Color(0xFFFDE047).withValues(alpha: 0.4 + tw * 0.6);
        for (final o in [Offset(s * 0.12, s * 0.2), Offset(s * 0.88, s * 0.14)]) {
          final r = s * (0.025 + tw * 0.02);
          final p = Path()
            ..moveTo(o.dx, o.dy - r * 2)
            ..lineTo(o.dx + r * 0.5, o.dy - r * 0.5)
            ..lineTo(o.dx + r * 2, o.dy)
            ..lineTo(o.dx + r * 0.5, o.dy + r * 0.5)
            ..lineTo(o.dx, o.dy + r * 2)
            ..lineTo(o.dx - r * 0.5, o.dy + r * 0.5)
            ..lineTo(o.dx - r * 2, o.dy)
            ..lineTo(o.dx - r * 0.5, o.dy - r * 0.5)
            ..close();
          canvas.drawPath(p, star);
        }
      case CoachMood.curious:
        tp('?', s * 0.16, Colors.white.withValues(alpha: 0.85)).paint(canvas, Offset(s * 0.8, s * 0.06 - bob));
      default:
        break;
    }
  }

  @override
  bool shouldRepaint(CoachAvatarPainter old) => old.phase != phase || old.blink != blink || old.mood != mood || old.style != style;
}

/// Hoja para personalizar el avatar: nombre, color y accesorio.
Future<CoachAvatarStyle?> showCoachAvatarCustomizer(BuildContext context, CoachAvatarStyle current) {
  return showModalBottomSheet<CoachAvatarStyle>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF141A28),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => _Customizer(initial: current),
  );
}

class _Customizer extends StatefulWidget {
  final CoachAvatarStyle initial;
  const _Customizer({required this.initial});

  @override
  State<_Customizer> createState() => _CustomizerState();
}

class _CustomizerState extends State<_Customizer> {
  late CoachAvatarStyle _s = widget.initial;
  late final _name = TextEditingController(text: widget.initial.name);
  CoachMood _preview = CoachMood.happy;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          onTap: () => setState(() => _preview = CoachMood.values[(_preview.index + 1) % CoachMood.values.length]),
          child: CoachAvatar(size: 120, mood: _preview, style: _s),
        ),
        const Text('Toca el avatar para ver sus caras', style: TextStyle(color: Color(0xFF98A2B3), fontSize: 12)),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          maxLength: 16,
          decoration: const InputDecoration(labelText: 'Nombre de tu coach', counterText: ''),
          onChanged: (v) => setState(() => _s = _s.copyWith(name: v.trim().isEmpty ? 'Coach' : v.trim())),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 10, children: [
          for (final c in CoachAvatarStyle.palette)
            GestureDetector(
              onTap: () => setState(() => _s = _s.copyWith(color: c)),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(color: _s.color.toARGB32() == c.toARGB32() ? Colors.white : Colors.transparent, width: 3),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 12),
        SegmentedButton<CoachAccessory>(
          segments: const [
            ButtonSegment(value: CoachAccessory.headband, label: Text('Vincha')),
            ButtonSegment(value: CoachAccessory.cap, label: Text('Gorra')),
            ButtonSegment(value: CoachAccessory.none, label: Text('Nada')),
          ],
          selected: {_s.accessory},
          onSelectionChanged: (v) => setState(() => _s = _s.copyWith(accessory: v.first)),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () async {
              await _s.save();
              if (context.mounted) Navigator.pop(context, _s);
            },
            child: const Text('Guardar'),
          ),
        ),
      ]),
    );
  }
}
