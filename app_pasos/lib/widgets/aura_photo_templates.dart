import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/route.dart';
import '../utils/share_route.dart';
import 'aura_cover_templates.dart';
import 'aura_share_templates.dart';

/// Portadas de los bocetos (docs/Bocetos de portadas — HybridPace.pdf).
///
/// Regla de oro: la foto manda. Todo vive en los bordes y ocupa poco de la
/// imagen, por eso también van encima de un video ([CoverStyle.hideBackground]).
///
/// - Carrera: Ruta-firma, Pulso de ritmo, Constelación, Línea de metro.
/// - Hecho en Perú: Boleto de combi, Recorte de periódico, Oferta de bodega.
/// - Tablero de auto.
///
/// Medidas en `u = ancho / 100`; se adaptan a 9:16, 4:5 y 1:1. En historia
/// (9:16) dejan libre la franja de arriba y de abajo que tapa Instagram.

const _shadow = [Shadow(color: Color(0x99000000), blurRadius: 8)];
const _ink = Colors.white;
const _soft = Color(0xD9FFFFFF);
const _paper = Color(0xFFF4EFE3);
const _paperInk = Color(0xFF2A2622);

extension on CoverContext {
  double get hu => h / u;
  bool get story => hu > 150;
  bool get square => hu < 112;

  /// Margen lateral.
  double get edge => 7 * u;

  /// Margen de arriba y de abajo (más alto en historia por la interfaz de IG).
  double get top => (story ? 13 : 7) * u;
  double get bottom => (story ? 12 : 7) * u;

  String get paceText => config.showPace && data.pace != '--' && data.pace.isNotEmpty ? '${data.pace} /km' : '';
  String get timeText => config.showTime && data.duration != '--' && data.duration.isNotEmpty ? data.duration : '';
  String get kmText => config.showDistance ? '$km km' : '';

  /// "21.1 km · 1:52:08 · 5:19 /km" con lo que esté activo.
  String dataLine({bool withKm = true}) =>
      [if (withKm) kmText, timeText, paceText].where((s) => s.isNotEmpty).join(' · ');
}

Widget _bg(CoverContext c) =>
    CoverPhotoLayer(style: c.style, fallback: const ColoredBox(color: Color(0xFF1E1D1B)));

Widget _mono(CoverContext c, String text,
        {Color color = _ink, double size = 2.4, FontWeight weight = FontWeight.w500, List<Shadow>? shadows, int maxLines = 1}) =>
    Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: c.f(size, color: color, weight: weight, family: kShareFontMono, shadows: shadows),
    );

Widget _brand(CoverContext c, {Color color = _soft, List<Shadow>? shadows = _shadow}) =>
    _mono(c, kShareBrand, color: color, size: 2.4, weight: FontWeight.w600, shadows: shadows);

// ═════════════════════════════ 01 · Ruta-firma ═════════════════════════════

/// Tu recorrido dibujado como un autógrafo con pluma, arriba a la derecha.
class PhotoRutaFirma extends StatelessWidget {
  final CoverContext c;
  const PhotoRutaFirma(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final line = c.dataLine(withKm: false);
    return Stack(
      fit: StackFit.expand,
      children: [
        _bg(c),
        Positioned(
          top: c.top,
          right: c.edge,
          width: 56 * u,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (c.showMap)
                SizedBox(
                  width: 56 * u,
                  height: (c.square ? 20 : 28) * u,
                  child: CustomPaint(
                    painter: SignaturePainter(points: c.data.coordinates, color: c.accent, stroke: 1.2 * u),
                  ),
                ),
              if (c.config.showDistance)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${c.km} km', style: c.f(11, color: _ink, height: 1.1, shadows: _shadow)),
                ),
              if (line.isNotEmpty) _mono(c, line, size: 2.6, shadows: _shadow),
            ],
          ),
        ),
        Positioned(left: c.edge, bottom: c.bottom, child: _brand(c)),
      ],
    );
  }
}

/// Trazo de pluma: el grosor cambia con la dirección (plumilla a 45°).
class SignaturePainter extends CustomPainter {
  final List<Coordinate> points;
  final Color color;
  final double stroke;

  SignaturePainter({required this.points, required this.color, required this.stroke});

  @override
  void paint(Canvas canvas, Size size) {
    final proj = projectRoute(points, size, padding: 0.05, strokeWidth: stroke * 1.6);
    if (proj == null) return;
    // Suaviza el ruido del GPS (media móvil de 5 puntos).
    final raw = proj.offsets;
    final pts = <Offset>[
      for (var i = 0; i < raw.length; i++)
        () {
          var sum = Offset.zero;
          var n = 0;
          for (var k = math.max(0, i - 2); k <= math.min(raw.length - 1, i + 2); k++) {
            sum += raw[k];
            n++;
          }
          return sum / n.toDouble();
        }(),
    ];

    final shadow = Paint()
      ..color = const Color(0x40000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke * 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, stroke);
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, shadow);

    final pen = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < pts.length; i++) {
      final d = pts[i] - pts[i - 1];
      if (d.distance == 0) continue;
      final w = stroke * (0.45 + 0.95 * math.sin(d.direction - math.pi / 4).abs());
      canvas.drawLine(pts[i - 1], pts[i], pen..strokeWidth = w);
    }
    canvas.drawCircle(pts.first, stroke * 1.1, Paint()..color = Colors.white);
    canvas.drawCircle(pts.last, stroke * 1.3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(SignaturePainter old) => old.points != points || old.color != color || old.stroke != stroke;
}

// ═════════════════════════════ 02 · Pulso de ritmo ═════════════════════════════

/// Un electrocardiograma a la altura de los pies: cada pico es un km y el más
/// alto, el km más rápido.
class PhotoPulsoRitmo extends StatelessWidget {
  final CoverContext c;
  const PhotoPulsoRitmo(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final splits = c.data.kmSplits;
    final fastest = fastestSplitIndex(splits);
    final cells = [c.kmText, c.timeText, c.paceText].where((s) => s.isNotEmpty).toList();
    return Stack(
      fit: StackFit.expand,
      children: [
        _bg(c),
        Positioned(
          left: 0,
          right: 0,
          bottom: c.bottom,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: (c.square ? 22 : 30) * u,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: PulsePainter(
                        splitSeconds: [for (final s in splits) s.seconds],
                        fastest: fastest,
                        color: _ink,
                        accent: c.accent,
                        stroke: 0.6 * u,
                      ),
                    ),
                    if (fastest != null)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 2 * u),
                        child: Align(
                          alignment: Alignment(((fastest + 0.5) / splits.length) * 2 - 1, -1),
                          child: Container(
                            color: c.accent,
                            padding: EdgeInsets.symmetric(horizontal: 1.4 * u, vertical: 0.6 * u),
                            child: _mono(
                              c,
                              'km ${splits[fastest].number} · ${formatSharePace(splits[fastest].seconds)}',
                              color: coverOnColor(c.accent),
                              size: 2.4,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(height: 2.4 * u),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: c.edge),
                child: Row(
                  children: [
                    for (var i = 0; i < cells.length; i++) ...[
                      if (i > 0) const Spacer(),
                      _mono(c, cells[i], size: 3.4, weight: FontWeight.w600, shadows: _shadow),
                    ],
                  ],
                ),
              ),
              SizedBox(height: 1.6 * u),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: c.edge),
                child: Align(alignment: Alignment.centerRight, child: _brand(c)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Línea de electrocardiograma de borde a borde. Sin parciales dibuja un
/// pulso parejo de 6 latidos.
class PulsePainter extends CustomPainter {
  final List<double> splitSeconds;
  final int? fastest;
  final Color color;
  final Color accent;
  final double stroke;

  PulsePainter({
    required this.splitSeconds,
    required this.fastest,
    required this.color,
    required this.accent,
    required this.stroke,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = splitSeconds.isEmpty ? 6 : splitSeconds.length;
    final base = size.height * 0.66;
    final cellW = size.width / n;
    final slow = splitSeconds.isEmpty ? 0.0 : splitSeconds.reduce(math.max);
    final fast = splitSeconds.isEmpty ? 0.0 : splitSeconds.reduce(math.min);

    double amp(int i) {
      if (splitSeconds.isEmpty || slow - fast < 0.5) return 0.7;
      return 0.3 + 0.7 * (slow - splitSeconds[i]) / (slow - fast);
    }

    // Forma de un latido en x ∈ [0, 1] de la celda: (x, y relativo a la base).
    List<Offset> beat(int i) {
      final a = amp(i);
      final x0 = i * cellW;
      final up = size.height * 0.6 * a;
      Offset p(double fx, double dy) => Offset(x0 + fx * cellW, base + dy);
      return [
        p(0, 0),
        p(0.34, 0),
        p(0.4, size.height * 0.06),
        p(0.5, -up),
        p(0.58, size.height * 0.22 * a),
        p(0.66, 0),
        p(0.78, -size.height * 0.05),
        p(0.88, 0),
        p(1, 0),
      ];
    }

    Paint pen(Color col, double w) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    final path = Path()..moveTo(0, base);
    for (var i = 0; i < n; i++) {
      for (final o in beat(i)) {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(path, pen(const Color(0x55000000), stroke * 2.5)..maskFilter = MaskFilter.blur(BlurStyle.normal, stroke));
    canvas.drawPath(path, pen(color, stroke));

    final f = fastest;
    if (f != null && f < n) {
      final pts = beat(f);
      final hi = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final o in pts.skip(1)) {
        hi.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(hi, pen(accent, stroke * 1.6));
    }
  }

  @override
  bool shouldRepaint(PulsePainter old) =>
      old.splitSeconds != splitSeconds || old.fastest != fastest || old.color != color || old.accent != accent || old.stroke != stroke;
}

// ═════════════════════════════ 03 · Constelación ═════════════════════════════

/// Estrellas de la constelación: posición de cada km sobre el trazado.
({List<Coordinate> stars, int? fastest, int count}) constellationStars(
  List<Coordinate> coords,
  List<double> kms,
  double distanceKm,
  List<ShareSplit> splits,
) {
  if (coords.length < 2 || kms.length != coords.length) return (stars: const [], fastest: null, count: 0);
  final last = kms.last;
  double step;
  if (distanceKm >= 3) {
    step = math.max(1, (distanceKm / 40).ceil()).toDouble();
  } else {
    step = math.max(0.1, distanceKm / 5);
  }
  final stars = <Coordinate>[coords.first];
  final kmOfStar = <double>[];
  var i = 0;
  for (var k = step; k < last - step * 0.3; k += step) {
    if (k <= kms.first) continue; // tramo oculto al inicio
    while (i < kms.length - 1 && kms[i] < k) {
      i++;
    }
    stars.add(coords[i]);
    kmOfStar.add(k);
  }
  stars.add(coords.last);
  int? fastest;
  final fi = fastestSplitIndex(splits);
  if (fi != null && step == 1) {
    final k = kmOfStar.indexOf(splits[fi].number.toDouble());
    if (k >= 0) fastest = k + 1;
  }
  return (stars: stars, fastest: fastest, count: kmOfStar.length + 1);
}

/// Cada km es una estrella; la ruta las une y el km más rápido brilla.
class PhotoConstelacion extends StatelessWidget {
  final CoverContext c;
  const PhotoConstelacion(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final d = c.data;
    final sky = constellationStars(d.coordinates, d.kmAlong, d.distanceKm, d.kmSplits);
    final line = [
      c.dataLine(),
      if (sky.count > 1) '${sky.count} estrellas',
    ].where((s) => s.isNotEmpty).join(' · ');
    return Stack(
      fit: StackFit.expand,
      children: [
        _bg(c),
        if (c.showMap && sky.stars.length >= 2)
          Positioned(
            top: c.top,
            left: c.edge,
            right: c.edge,
            height: (c.story ? 50 : (c.square ? 34 : 40)) * u,
            child: CustomPaint(
              painter: ConstellationPainter(
                stars: sky.stars,
                fastest: sky.fastest,
                accent: c.accent,
                u: u,
                labelStyle: c.f(3.6, color: _soft, family: kShareFontHand, shadows: _shadow),
              ),
            ),
          ),
        Positioned(
          left: c.edge,
          right: c.edge,
          bottom: c.bottom,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Constelación', style: c.f(4, color: _soft, family: kShareFontHand, shadows: _shadow)),
              Text(c.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: c.f(6.6, color: _ink, height: 1.1, shadows: _shadow)),
              SizedBox(height: 1.2 * u),
              Row(
                children: [
                  Expanded(child: _mono(c, line, size: 2.6, shadows: _shadow)),
                  SizedBox(width: 2 * u),
                  _brand(c),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class ConstellationPainter extends CustomPainter {
  final List<Coordinate> stars;
  final int? fastest;
  final Color accent;
  final double u;
  final TextStyle labelStyle;

  ConstellationPainter({
    required this.stars,
    required this.fastest,
    required this.accent,
    required this.u,
    required this.labelStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final proj = projectRoute(stars, size, padding: 0.1, strokeWidth: 2 * u);
    if (proj == null) return;
    final pts = proj.offsets;
    final idx = proj.index;

    // Líneas punteadas entre estrellas.
    final dash = Paint()
      ..color = const Color(0xB3FFFFFF)
      ..strokeWidth = 0.35 * u;
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      final len = (b - a).distance;
      if (len == 0) continue;
      final dir = (b - a) / len;
      for (var t = 0.0; t < len; t += 1.6 * u) {
        canvas.drawLine(a + dir * t, a + dir * math.min(len, t + 0.8 * u), dash);
      }
    }

    final glow = Paint()
      ..color = const Color(0x66FFFFFF)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 0.9 * u);
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i];
      final isEnd = i == 0 || i == pts.length - 1;
      if (fastest != null && idx[i] == fastest) {
        _sparkle(canvas, p, 2.8 * u, accent);
        continue;
      }
      canvas.drawCircle(p, (isEnd ? 1.4 : 1.0) * u, glow);
      canvas.drawCircle(p, (isEnd ? 0.95 : 0.7) * u, Paint()..color = Colors.white);
    }

    // Ruta circular: salida y meta casi en el mismo punto, una sola etiqueta.
    if ((pts.first - pts.last).distance < 16 * u) {
      _label(canvas, size, 'salida y meta', pts.first);
    } else {
      _label(canvas, size, 'salida', pts.first);
      _label(canvas, size, 'meta', pts.last);
    }
  }

  void _sparkle(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (var k = 0; k < 8; k++) {
      final a = -math.pi / 2 + k * math.pi / 4;
      final rr = k.isEven ? r : r * 0.32;
      final p = c + Offset(math.cos(a), math.sin(a)) * rr;
      k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _label(Canvas canvas, Size size, String text, Offset at) {
    final tp = TextPainter(text: TextSpan(text: text, style: labelStyle), textDirection: TextDirection.ltr)..layout();
    var o = at + Offset(-tp.width / 2, 1.8 * u);
    if (o.dy + tp.height > size.height) o = Offset(o.dx, at.dy - 1.8 * u - tp.height);
    o = Offset(o.dx.clamp(0, math.max(0, size.width - tp.width)).toDouble(), o.dy);
    tp.paint(canvas, o);
  }

  @override
  bool shouldRepaint(ConstellationPainter old) =>
      old.stars != stars || old.fastest != fastest || old.accent != accent || old.u != u;
}

// ═════════════════════════════ 04 · Línea de metro ═════════════════════════════

/// La carrera como línea de tren pegada al borde izquierdo: cada estación es
/// un km con su tiempo.
class PhotoLineaMetro extends StatelessWidget {
  final CoverContext c;
  const PhotoLineaMetro(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final d = c.data;
    final total = d.distanceKm;
    final hasClock = d.date.hour != 0 || d.date.minute != 0;
    String two(int v) => v.toString().padLeft(2, '0');
    final stops = metroStops(total, maxStops: c.story ? 4 : (c.square ? 2 : 3));
    final stations = <(double, String, String)>[
      (0, 'Salida', hasClock ? '${two(d.date.hour)}:${two(d.date.minute)}' : '0:00'),
      for (final k in stops)
        (
          k / total,
          'km $k',
          c.config.showTime && k <= d.kmSplits.length ? formatClock(d.kmSplits[k - 1].elapsed) : '',
        ),
      (1, c.config.showDistance ? 'Meta · ${c.km}' : 'Meta', c.timeText),
    ];
    final dot = 3.6 * u;
    final bar = 1.6 * u;
    return Stack(
      fit: StackFit.expand,
      children: [
        _bg(c),
        Positioned(
          left: c.edge,
          top: c.top,
          bottom: c.bottom + 3 * u,
          width: 50 * u,
          child: LayoutBuilder(builder: (context, box) {
            final span = box.maxHeight - dot;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: (dot - bar) / 2,
                  top: dot / 2,
                  bottom: dot / 2,
                  width: bar,
                  child: ColoredBox(color: c.accent),
                ),
                for (final (frac, name, time) in stations)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: frac * span,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: dot,
                          height: dot,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFF1A1A1A), width: 0.6 * u),
                          ),
                        ),
                        SizedBox(width: 2.4 * u),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: c.f(4.4, color: _ink, height: 0.95, shadows: _shadow)),
                              if (time.isNotEmpty) _mono(c, time, size: 2.4, color: _soft, shadows: _shadow),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          }),
        ),
        Positioned(
          top: c.top,
          right: c.edge,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(left: BorderSide(color: c.accent, width: 0.9 * u)),
            ),
            padding: EdgeInsets.symmetric(horizontal: 1.6 * u, vertical: 0.8 * u),
            child: _mono(c, metroLineName(total), color: const Color(0xFF111111), size: 2.6, weight: FontWeight.w700),
          ),
        ),
        Positioned(right: c.edge, bottom: c.bottom, child: _brand(c)),
      ],
    );
  }
}

// ═════════════════════════════ 05 · Boleto de combi ═════════════════════════════

/// El boletito de la micro con tu ruta, km y tiempo, chueco en una esquina.
class PhotoBoletoCombi extends StatelessWidget {
  final CoverContext c;
  const PhotoBoletoCombi(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final d = c.data;
    String two(int v) => v.toString().padLeft(2, '0');
    final date = '${two(d.date.day)}/${two(d.date.month)}/${two(d.date.year % 100)}';
    final line = [c.kmText, c.timeText].where((s) => s.isNotEmpty).join(' · ');
    final paper = Container(
      color: _paper,
      padding: EdgeInsets.fromLTRB(5 * u, 3 * u, 4 * u, 3 * u),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _mono(c, 'EMP. DE TRANSPORTES', color: _paperInk, size: 2.1),
          _brand(c, color: _paperInk, shadows: null),
          SizedBox(height: 0.6 * u),
          _mono(c, 'Ruta: ${c.title.toUpperCase()} · Lado: IDA', color: _paperInk, size: 2.1, maxLines: 2),
          SizedBox(height: 0.8 * u),
          Text('S/ 0.00', style: c.f(9, color: c.accent, family: kShareFontMarker, height: 1.05)),
          if (line.isNotEmpty) _mono(c, line, color: _paperInk, size: 2.7, weight: FontWeight.w700),
          if (c.paceText.isNotEmpty) _mono(c, c.paceText, color: _paperInk, size: 2.2),
          SizedBox(height: 0.6 * u),
          _mono(c, 'N° ${ticketNumber(d.distanceKm, d.date)} · $date', color: const Color(0xFF6B645B), size: 2.1),
          SizedBox(height: 0.6 * u),
          Text('Conserve su boleto', style: c.f(3.8, color: const Color(0xFF6B645B), family: kShareFontHand)),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        _bg(c),
        Positioned(
          left: c.edge - 1 * u,
          bottom: c.bottom,
          width: (c.square ? 48 : 54) * u,
          child: Transform.rotate(
            angle: -0.07,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Transform.translate(
                    offset: Offset(0.8 * u, 1 * u),
                    child: ClipPath(clipper: _PerforatedClipper(u), child: const ColoredBox(color: Color(0x40000000))),
                  ),
                ),
                ClipPath(clipper: _PerforatedClipper(u), child: paper),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Borde izquierdo con agujeritos, como recién arrancado del talonario.
class _PerforatedClipper extends CustomClipper<Path> {
  final double u;
  _PerforatedClipper(this.u);

  @override
  Path getClip(Size size) {
    final path = Path()..addRect(Offset.zero & size);
    final r = 0.7 * u;
    final holes = Path();
    for (var y = 2 * u; y < size.height - u; y += 2.4 * u) {
      holes.addOval(Rect.fromCircle(center: Offset(1.6 * u, y), radius: r));
    }
    return Path.combine(PathOperation.difference, path, holes);
  }

  @override
  bool shouldReclip(_PerforatedClipper old) => old.u != u;
}

// ═════════════════════════════ 07 · Recorte de periódico ═════════════════════════════

const _monthsLower = ['ene.', 'feb.', 'mar.', 'abr.', 'may.', 'jun.', 'jul.', 'ago.', 'set.', 'oct.', 'nov.', 'dic.'];
const _quotes = [
  'Ni el tráfico pudo seguirle el paso',
  'Testigos aseguran que no paró',
  'Fuentes confirman: sí hubo foto',
];

/// Titular divertido armado con tus datos en una tira de papel arriba; el
/// borde rasgado deja ver la foto.
class PhotoRecortePeriodico extends StatelessWidget {
  final CoverContext c;
  const PhotoRecortePeriodico(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final d = c.data;
    final custom = c.style.customTitle?.trim() ?? '';
    final headline = custom.isNotEmpty ? custom : newspaperHeadline(d.distanceKm, d.date);
    final quote = _quotes[int.parse(ticketNumber(d.distanceKm, d.date)) % _quotes.length];
    final sub = [c.timeText, c.paceText, '«$quote»'].where((s) => s.isNotEmpty).join(' · ');
    return Stack(
      fit: StackFit.expand,
      children: [
        _bg(c),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: ClipPath(
            clipper: _TornBottomClipper(u),
            child: Container(
              color: _paper,
              padding: EdgeInsets.fromLTRB(6 * u, (c.story ? 12 : 5) * u, 6 * u, 6 * u),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _mono(c, 'EL TROTE', color: _paperInk, size: 2.2, weight: FontWeight.w700),
                      const Spacer(),
                      _mono(c, '${d.date.day} de ${_monthsLower[d.date.month - 1]}', color: _paperInk, size: 2.2),
                      const Spacer(),
                      _mono(c, 'Gratis', color: _paperInk, size: 2.2),
                    ],
                  ),
                  SizedBox(height: 1 * u),
                  Container(height: 0.3 * u, color: _paperInk),
                  SizedBox(height: 1.6 * u),
                  Text(headline,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: c.f(c.square ? 6.2 : 7.4, color: _paperInk, weight: FontWeight.w400, height: 1.05)),
                  SizedBox(height: 1.4 * u),
                  _mono(c, sub, color: const Color(0xFF5A544C), size: 2.2, maxLines: 2),
                  SizedBox(height: 1 * u),
                  Align(alignment: Alignment.centerRight, child: _brand(c, color: const Color(0xFF8A8278), shadows: null)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Borde inferior rasgado (dientes irregulares pero siempre iguales).
class _TornBottomClipper extends CustomClipper<Path> {
  final double u;
  _TornBottomClipper(this.u);

  @override
  Path getClip(Size size) {
    final rnd = math.Random(7);
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - 2 * u);
    for (var x = size.width; x > 0; x -= (1.6 + rnd.nextDouble() * 2.2) * u) {
      path.lineTo(x, size.height - (0.3 + rnd.nextDouble() * 2.6) * u);
    }
    path
      ..lineTo(0, size.height - 1.5 * u)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(_TornBottomClipper old) => old.u != u;
}

// ═════════════════════════════ 08 · Oferta de bodega ═════════════════════════════

/// Tu carrera "en oferta": etiqueta colgada de un hilo desde el borde.
class PhotoOfertaBodega extends StatelessWidget {
  final CoverContext c;
  const PhotoOfertaBodega(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final on = coverOnColor(c.accent);
    final now = c.timeText.isNotEmpty ? c.timeText : c.paceText;
    final tagW = (c.square ? 30 : 34) * u;
    return Stack(
      fit: StackFit.expand,
      children: [
        _bg(c),
        Positioned(
          top: 0,
          right: c.edge + 3 * u,
          width: tagW,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 0.35 * u, height: c.top, color: const Color(0xE6FFFFFF)),
              Transform.rotate(
                angle: 0.12,
                alignment: Alignment.topCenter,
                child: Container(
                  width: tagW,
                  decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(1.2 * u)),
                  padding: EdgeInsets.fromLTRB(2.6 * u, 1.6 * u, 2.6 * u, 2.6 * u),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 2.4 * u,
                        height: 2.4 * u,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF1E1D1B),
                          border: Border.all(color: Colors.white, width: 0.5 * u),
                        ),
                      ),
                      SizedBox(height: 1 * u),
                      _mono(c, '¡OFERTA!', color: on, size: 2.6, weight: FontWeight.w700),
                      if (c.config.showDistance)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text.rich(TextSpan(children: [
                            TextSpan(text: c.km, style: c.f(10, color: on, height: 1.1)),
                            TextSpan(text: ' km', style: c.f(4.4, color: on)),
                          ])),
                        ),
                      Text('antes: sofá',
                          style: c.f(3.8, color: on, family: kShareFontHand).copyWith(
                                decoration: TextDecoration.lineThrough,
                                decorationColor: on,
                              )),
                      if (now.isNotEmpty) _mono(c, 'ahora: $now', color: on, size: 2.5, weight: FontWeight.w700),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: c.edge,
          right: c.edge,
          bottom: c.bottom,
          child: Row(
            children: [
              Expanded(child: _mono(c, '${c.title} · precio: puro sudor', size: 2.4, color: _soft, shadows: _shadow)),
              SizedBox(width: 2 * u),
              _brand(c),
            ],
          ),
        ),
      ],
    );
  }
}

// ═════════════════════════════ 12 · Tablero de auto ═════════════════════════════

/// Velocímetro con tu ritmo medio y odómetro con los km. Todo abajo.
class PhotoTableroAuto extends StatelessWidget {
  final CoverContext c;
  const PhotoTableroAuto(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final d = c.data;
    final pace = c.config.showPace ? parsePaceSeconds(d.pace) : null;
    final digits = (d.distanceKm * 10).round().clamp(0, 99999).toString().padLeft(4, '0');
    return Stack(
      fit: StackFit.expand,
      children: [
        _bg(c),
        Positioned(
          top: c.top,
          left: c.edge,
          right: c.edge,
          child: Row(
            children: [
              Expanded(child: _mono(c, 'MODO CARRETERA · ${c.title}', size: 2.4, color: _soft, shadows: _shadow)),
              SizedBox(width: 2 * u),
              _brand(c),
            ],
          ),
        ),
        Positioned(
          left: c.edge,
          right: c.edge,
          bottom: c.bottom,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (c.config.showDistance) ...[
                for (var i = 0; i < digits.length; i++)
                  Container(
                    width: 5.6 * u,
                    height: 7.6 * u,
                    margin: EdgeInsets.only(right: 0.6 * u),
                    alignment: Alignment.center,
                    color: i == digits.length - 1 ? c.accent : Colors.white,
                    child: Text(digits[i],
                        style: c.f(4.8,
                            color: i == digits.length - 1 ? coverOnColor(c.accent) : const Color(0xFF111111),
                            family: kShareFontMono)),
                  ),
                SizedBox(width: 1 * u),
                _mono(c, 'km', size: 2.6, shadows: _shadow),
              ],
              const Spacer(),
              SizedBox(
                width: 36 * u,
                height: 25 * u,
                child: CustomPaint(
                  painter: GaugePainter(
                    pace: pace,
                    accent: c.accent,
                    u: u,
                    labelStyle: c.f(2.2, color: _soft, family: kShareFontMono, weight: FontWeight.w500, shadows: _shadow),
                    valueStyle: c.f(4.4, color: _ink, family: kShareFontMono, shadows: _shadow),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Medio círculo: lento a la izquierda, rápido (zona de acento) a la derecha.
class GaugePainter extends CustomPainter {
  final double? pace;
  final Color accent;
  final double u;
  final TextStyle labelStyle;
  final TextStyle valueStyle;

  GaugePainter({required this.pace, required this.accent, required this.u, required this.labelStyle, required this.valueStyle});

  @override
  void paint(Canvas canvas, Size size) {
    final (slow, fast) = gaugeRange(pace);
    final labelH = 6.5 * u;
    final r = math.min(size.width / 2, size.height - labelH) - 1 * u;
    final center = Offset(size.width / 2, size.height - labelH);
    final rect = Rect.fromCircle(center: center, radius: r);
    Paint arc(Color col, double w) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;

    canvas.drawArc(rect, math.pi, math.pi, false, arc(const Color(0x40000000), 2 * u)..maskFilter = MaskFilter.blur(BlurStyle.normal, u));
    canvas.drawArc(rect, math.pi, math.pi * 2 / 3, false, arc(Colors.white, 0.8 * u));
    canvas.drawArc(rect, math.pi * 5 / 3, math.pi / 3, false, arc(accent, 1.6 * u));
    // Marcas cada 30 s.
    final ticks = ((slow - fast) / 30).round();
    for (var i = 0; i <= ticks; i++) {
      final a = math.pi + math.pi * i / ticks;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center + dir * (r - 2.2 * u), center + dir * (r - 1 * u), Paint()
        ..color = Colors.white
        ..strokeWidth = 0.4 * u);
    }

    final p = pace;
    String txt;
    if (p != null) {
      final t = ((slow - p) / (slow - fast)).clamp(0.0, 1.0);
      final a = math.pi + math.pi * t;
      canvas.drawLine(center, center + Offset(math.cos(a), math.sin(a)) * (r - 3 * u), Paint()
        ..color = accent
        ..strokeWidth = 0.7 * u
        ..strokeCap = StrokeCap.round);
      txt = formatSharePace(p);
    } else {
      txt = '--';
    }
    canvas.drawCircle(center, 1.3 * u, Paint()..color = Colors.white);

    void text(String s, TextStyle st, Offset at, {double alignX = 0.5}) {
      final tp = TextPainter(text: TextSpan(text: s, style: st), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, at - Offset(tp.width * alignX, 0));
    }

    // El valor va debajo del eje: la aguja no lo tapa.
    final value = TextPainter(text: TextSpan(text: txt, style: valueStyle), textDirection: TextDirection.ltr)..layout();
    value.paint(canvas, center + Offset(-value.width / 2, 1.8 * u));
    text(formatSharePace(slow), labelStyle, Offset(center.dx - r, center.dy + 0.6 * u), alignX: 0);
    text(formatSharePace(fast), labelStyle, Offset(center.dx + r, center.dy + 0.6 * u), alignX: 1);
  }

  @override
  bool shouldRepaint(GaugePainter old) => old.pace != pace || old.accent != accent || old.u != u;
}
