import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/power_up.dart';
import '../models/route.dart';
import '../utils/share_route.dart';
import 'aura_cover_templates.dart';

/// Diseños para compartir (fase A-1, docs/IMPLEMENTACIONES_FUTURAS.md):
/// Línea de Arte, Ritmo en Color, Sticker de Datos y Ánimos del Público.
///
/// Viven dentro del generador de portadas (`CoverEditorScreen`) como un
/// `TemplateType` más. Igual que las portadas v4 usan la unidad `u = ancho/100`
/// y además se adaptan al alto: se ven bien en 9:16, 4:5 y 1:1. Por defecto
/// usan las fuentes empaquetadas (funcionan sin internet).

/// Familias empaquetadas en pubspec.yaml.
const kShareFontSans = 'InterTight';
const kShareFontMono = 'JetBrainsMono';

/// Fuentes a mano y de papel (bocetos de portadas).
const kShareFontMarker = 'PermanentMarker';
const kShareFontHand = 'Caveat';
const kShareFontSerif = 'DMSerifDisplay';

/// Fuentes empaquetadas en la app (no se descargan de Google Fonts).
const kSharePackagedFonts = {kShareFontSans, kShareFontMono, kShareFontMarker, kShareFontHand, kShareFontSerif};

/// Marca discreta que llevan todos los diseños para compartir.
const kShareBrand = 'HybridPace';

const _textShadow = [Shadow(color: Color(0x99000000), blurRadius: 6)];

Widget _brand(CoverContext c, Color color) => Text(
      kShareBrand,
      style: c.f(2.6, color: color, weight: FontWeight.w500, family: kShareFontMono),
    );

/// Fila de hasta [max] métricas (etiqueta + valor).
class _StatRow extends StatelessWidget {
  final CoverContext c;
  final Color ink;
  final Color soft;
  final bool includeDistance;
  final bool center;
  final List<Shadow>? shadows;

  const _StatRow(this.c, {required this.ink, required this.soft, this.includeDistance = false, this.center = false, this.shadows});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final stats = c.stats(includeDistance: includeDistance).take(3).toList();
    if (stats.isEmpty) return const SizedBox.shrink();
    Widget cell((String, String) s) => Column(
          crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(s.$1, style: c.f(2.4, color: soft, weight: FontWeight.w500, family: kShareFontMono, shadows: shadows)),
            SizedBox(height: 0.8 * u),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(s.$2, style: c.f(5.6, color: ink, weight: FontWeight.w700, shadows: shadows)),
            ),
          ],
        );
    if (center) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in stats) Padding(padding: EdgeInsets.symmetric(horizontal: 3 * u), child: cell(s)),
          ],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final s in stats) Expanded(child: cell(s))],
    );
  }
}

Widget _routePaint(CoverContext c, {required Color color, Color? glow, required double stroke, double padding = 0.06}) {
  return CustomPaint(
    painter: CoverRoutePainter(
      points: c.data.coordinates,
      color: color,
      glowColor: glow,
      strokeWidth: stroke * c.u,
      padding: padding,
      showEndpoints: false,
    ),
    child: const SizedBox.expand(),
  );
}

/// Número grande de km con su unidad.
Widget _bigKm(CoverContext c, {required Color ink, required Color unit, double size = 26, List<Shadow>? shadows}) {
  return FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(c.km, style: c.f(size, color: ink, weight: FontWeight.w800, height: 0.95, spacing: -0.6, shadows: shadows)),
        SizedBox(width: 1.6 * c.u),
        Padding(
          padding: EdgeInsets.only(bottom: size * 0.12 * c.u),
          child: Text('KM', style: c.f(size * 0.24, color: unit, weight: FontWeight.w800, shadows: shadows)),
        ),
      ],
    ),
  );
}

// ───────────────────────── 1. Línea de Arte ─────────────────────────

/// Solo el trazado, grueso, sobre un degradado del color de acento: la ruta
/// como logotipo. Debajo, los datos en tipografía grande.
class ShareLineaArte extends StatelessWidget {
  final CoverContext c;
  const ShareLineaArte(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final photo = c.style.hasPhoto;
    final ink = photo ? Colors.white : coverOnColor(c.accent);
    final soft = ink.withValues(alpha: 0.62);
    final dark = Color.lerp(c.accent, Colors.black, 0.55)!;
    return Stack(
      fit: StackFit.expand,
      children: [
        CoverPhotoLayer(
          style: c.style,
          fallback: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [c.accent, dark],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.all(7 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(c.title.toUpperCase(),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: c.f(3.6, color: ink, weight: FontWeight.w800)),
                  ),
                  SizedBox(width: 2 * u),
                  Text(c.date, style: c.f(2.6, color: soft, weight: FontWeight.w500, family: kShareFontMono)),
                ],
              ),
              Expanded(
                child: c.showMap
                    ? Padding(
                        padding: EdgeInsets.symmetric(vertical: 3 * u),
                        child: _routePaint(c, color: ink, stroke: 2.4),
                      )
                    : const SizedBox.shrink(),
              ),
              if (c.config.showDistance) ...[
                _bigKm(c, ink: ink, unit: soft),
                SizedBox(height: 3 * u),
              ],
              _StatRow(c, ink: ink, soft: soft),
              SizedBox(height: 3 * u),
              Align(alignment: Alignment.centerRight, child: _brand(c, soft)),
            ],
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── 2. Ritmo en Color ─────────────────────────

/// Pinta cada tramo de la ruta con el color de su ritmo (lento → rápido).
class PaceRoutePainter extends CustomPainter {
  final List<Coordinate> points;
  final List<double> paces;
  final (double, double) range;
  final double strokeWidth;
  final double padding;

  PaceRoutePainter({
    required this.points,
    required this.paces,
    required this.range,
    required this.strokeWidth,
    this.padding = 0.06,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (paces.length != points.length) return;
    final proj = projectRoute(points, size, padding: padding, strokeWidth: strokeWidth);
    if (proj == null) return;
    final o = proj.offsets;

    // Sombra para que se lea sobre cualquier fondo.
    final under = Path()..moveTo(o.first.dx, o.first.dy);
    for (var i = 1; i < o.length; i++) {
      under.lineTo(o[i].dx, o[i].dy);
    }
    canvas.drawPath(
      under,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 1.9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    var color = kPaceMidColor;
    for (var i = 1; i < o.length; i++) {
      final p = paces[proj.index[i]];
      if (p > 0) color = paceColor(p, range);
      canvas.drawLine(o[i - 1], o[i], paint..color = color);
    }
  }

  @override
  bool shouldRepaint(PaceRoutePainter old) =>
      old.points != points || old.paces != paces || old.range != range || old.strokeWidth != strokeWidth;
}

class ShareRitmoColor extends StatelessWidget {
  final CoverContext c;
  const ShareRitmoColor(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    final soft = ink.withValues(alpha: 0.6);
    final d = c.data;
    final range = d.pointPaces.length == d.coordinates.length ? paceRange(d.pointPaces) : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        CoverPhotoLayer(style: c.style, fallback: const ColoredBox(color: Color(0xFF0B0B0F))),
        Padding(
          padding: EdgeInsets.all(7 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.f(4.4, color: ink, weight: FontWeight.w800)),
              SizedBox(height: 0.6 * u),
              Text(c.date, style: c.f(2.6, color: soft, weight: FontWeight.w500, family: kShareFontMono)),
              Expanded(
                child: c.showMap
                    ? Padding(
                        padding: EdgeInsets.symmetric(vertical: 3 * u),
                        child: range == null
                            ? _routePaint(c, color: c.accent, stroke: 1.6)
                            : CustomPaint(
                                painter: PaceRoutePainter(
                                  points: d.coordinates,
                                  paces: d.pointPaces,
                                  range: range,
                                  strokeWidth: 1.6 * u,
                                ),
                                child: const SizedBox.expand(),
                              ),
                      )
                    : const SizedBox.shrink(),
              ),
              if (range != null && c.showMap) ...[
                Container(
                  height: 1.1 * u,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(0.6 * u),
                    gradient: const LinearGradient(colors: [kPaceSlowColor, kPaceMidColor, kPaceFastColor]),
                  ),
                ),
                SizedBox(height: 1.2 * u),
                Row(
                  children: [
                    Text('LENTO ${formatSharePace(range.$2)}',
                        style: c.f(2.4, color: soft, weight: FontWeight.w500, family: kShareFontMono)),
                    const Spacer(),
                    Text('${formatSharePace(range.$1)} RÁPIDO',
                        style: c.f(2.4, color: soft, weight: FontWeight.w500, family: kShareFontMono)),
                  ],
                ),
                SizedBox(height: 4 * u),
              ],
              if (c.config.showDistance) ...[
                _bigKm(c, ink: ink, unit: c.accent, size: 20),
                SizedBox(height: 3 * u),
              ],
              _StatRow(c, ink: ink, soft: soft),
              SizedBox(height: 3 * u),
              Align(alignment: Alignment.centerRight, child: _brand(c, soft)),
            ],
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── 3. Sticker de Datos ─────────────────────────

/// Fondo transparente: distancia, ritmo y tiempo (y el trazado) para pegar
/// encima de una foto propia. La foto de fondo del editor no se usa aquí.
class ShareStickerDatos extends StatelessWidget {
  final CoverContext c;
  const ShareStickerDatos(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0xDDFFFFFF);
    final mapH = math.min(30 * u, c.h * 0.26);
    return Center(
      child: Padding(
        padding: EdgeInsets.all(7 * u),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (c.showMap) ...[
              SizedBox(
                width: 56 * u,
                height: mapH,
                child: CustomPaint(
                  painter: CoverRoutePainter(
                    points: c.data.coordinates,
                    color: ink,
                    glowColor: Colors.black.withValues(alpha: 0.5),
                    strokeWidth: 1.4 * u,
                    padding: 0.04,
                    showEndpoints: false,
                  ),
                ),
              ),
              SizedBox(height: 4 * u),
            ],
            if (c.config.showDistance) ...[
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(c.km,
                    style: c.f(24, color: ink, weight: FontWeight.w800, height: 0.95, spacing: -0.6, shadows: _textShadow)),
              ),
              Text('KILÓMETROS',
                  style: c.f(3, color: c.accent, weight: FontWeight.w700, family: kShareFontMono, shadows: _textShadow)),
              SizedBox(height: 4 * u),
            ],
            _StatRow(c, ink: ink, soft: soft, center: true, shadows: _textShadow),
            SizedBox(height: 3 * u),
            Text(kShareBrand,
                style: c.f(2.6, color: soft, weight: FontWeight.w500, family: kShareFontMono, shadows: _textShadow)),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 4. Ánimos del Público ─────────────────────────

/// La carrera + cuántas personas te animaron en vivo y con qué power-ups.
class ShareAnimos extends StatelessWidget {
  final CoverContext c;
  const ShareAnimos(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    final soft = ink.withValues(alpha: 0.65);
    final d = c.data;
    final people = d.cheersSupporters > 0;
    final n = people ? d.cheersSupporters : d.cheersTotal;
    final unit = people ? (n == 1 ? 'persona' : 'personas') : (n == 1 ? 'ánimo' : 'ánimos');
    final types = [
      for (final t in PowerUpType.all)
        if ((d.cheersByType[t.id] ?? 0) > 0) (t.emoji, d.cheersByType[t.id]!),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        CoverPhotoLayer(
          style: c.style,
          fallback: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [const Color(0xFF120804), Color.lerp(c.accent, Colors.black, 0.35)!],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.all(7 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('EN VIVO', style: c.f(2.8, color: c.accent, weight: FontWeight.w700, family: kShareFontMono)),
                  const Spacer(),
                  Text(c.date, style: c.f(2.6, color: soft, weight: FontWeight.w500, family: kShareFontMono)),
                ],
              ),
              Expanded(
                child: c.showMap
                    ? Padding(
                        padding: EdgeInsets.symmetric(vertical: 3 * u),
                        child: _routePaint(c, color: ink.withValues(alpha: 0.9), glow: c.accent, stroke: 1),
                      )
                    : const SizedBox.shrink(),
              ),
              Text('Te animaron', style: c.f(5, color: soft, weight: FontWeight.w600)),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$n', style: c.f(22, color: ink, weight: FontWeight.w800, height: 0.95)),
                  SizedBox(width: 2 * u),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: 2.4 * u),
                      child: Text('$unit 🔥', style: c.f(5.5, color: ink, weight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
              if (people && d.cheersTotal > n)
                Text('${d.cheersTotal} ánimos en total', style: c.f(3.2, color: soft, weight: FontWeight.w500)),
              if (types.isNotEmpty) ...[
                SizedBox(height: 2.4 * u),
                Wrap(
                  spacing: 3.5 * u,
                  runSpacing: 1 * u,
                  children: [
                    for (final (emoji, count) in types)
                      Text('$emoji $count', style: c.f(4.4, color: ink, weight: FontWeight.w700)),
                  ],
                ),
              ],
              if ((d.topSupporterName ?? '').isNotEmpty) ...[
                SizedBox(height: 1.6 * u),
                Text('Fan n.º 1: ${d.topSupporterName} · ${d.topSupporterCount}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: c.f(3.2, color: soft, weight: FontWeight.w500)),
              ],
              SizedBox(height: 3.5 * u),
              Container(height: 0.3 * u, color: c.accent),
              SizedBox(height: 3 * u),
              _StatRow(c, ink: ink, soft: soft, includeDistance: true),
              SizedBox(height: 3 * u),
              Align(alignment: Alignment.centerRight, child: _brand(c, soft)),
            ],
          ),
        ),
      ],
    );
  }
}
