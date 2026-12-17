import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'aura_cover_templates.dart';
import 'aura_share_templates.dart';

/// Diseños "pro" para compartir: más sobrios, con retícula y tipografía
/// cuidada (Inter Tight + JetBrains Mono empaquetadas).
///
/// - Sin fondo (PNG transparente para pegar sobre una foto en Instagram):
///   Texto limpio, Banda de datos, Solo ruta y Etiqueta.
/// - Con tu foto: Editorial, Suizo, Marco y Ficha técnica.
///
/// - Clásicas (Cartógrafo, Diario, Línea de tiempo, Cyber HUD): antes se
///   pintaban con medidas fijas en px y se cortaban en tarjetas angostas.
///
/// Igual que el resto de portadas usan `u = ancho / 100` y se adaptan al alto
/// (9:16, 4:5 y 1:1). Cada diseño lleva la marca una sola vez.

const _shadow = [Shadow(color: Color(0x8C000000), blurRadius: 10)];

/// Separa "5:12 /km" → ("5:12", "/km"); "54:10" → ("54:10", "").
(String, String) shareSplitValue(String v) {
  final i = v.lastIndexOf(' ');
  if (i <= 0) return (v, '');
  return (v.substring(0, i), v.substring(i + 1));
}

extension on CoverContext {
  /// Alto en unidades `u`: 177 en 9:16, 125 en 4:5, 100 en 1:1.
  double get hu => h / u;
  bool get compact => hu < 112;
}

Widget _mono(CoverContext c, String text, {required Color color, double size = 2.4, List<Shadow>? shadows, int maxLines = 1}) =>
    Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: c.f(size, color: color, weight: FontWeight.w500, family: kShareFontMono, shadows: shadows),
    );

Widget _brandMark(CoverContext c, Color color, {List<Shadow>? shadows}) =>
    _mono(c, kShareBrand, color: color, size: 2.5, shadows: shadows);

/// Valor con la unidad más pequeña y en mono.
Widget _value(CoverContext c, String v,
    {required double size, required Color ink, required Color unit, List<Shadow>? shadows, Alignment align = Alignment.centerLeft}) {
  final (main, suffix) = shareSplitValue(v);
  return FittedBox(
    fit: BoxFit.scaleDown,
    alignment: align,
    child: Text.rich(
      TextSpan(children: [
        TextSpan(text: main, style: c.f(size, color: ink, weight: FontWeight.w700, height: 1.0, shadows: shadows)),
        if (suffix.isNotEmpty)
          TextSpan(
            text: ' $suffix',
            style: c.f(size * 0.42, color: unit, weight: FontWeight.w500, family: kShareFontMono, shadows: shadows),
          ),
      ]),
    ),
  );
}

/// Número de km gigante + "km".
Widget _km(CoverContext c, {required double size, required Color ink, required Color unit, List<Shadow>? shadows}) {
  return FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(c.km, style: c.f(size, color: ink, weight: FontWeight.w800, height: 0.9, spacing: -size * 0.03, shadows: shadows)),
        SizedBox(width: 1.4 * c.u),
        Text('km', style: c.f(size * 0.26, color: unit, weight: FontWeight.w600, family: kShareFontMono, shadows: shadows)),
      ],
    ),
  );
}

Widget _route(CoverContext c, {required Color color, required double stroke, Color? glow, double padding = 0.06}) {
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

Widget _hairline(CoverContext c, Color color, {double t = 0.25}) => Container(height: t * c.u, color: color);

/// Celda etiqueta + valor.
Widget _cell(CoverContext c, (String, String) s,
    {required Color ink, required Color soft, required double size, List<Shadow>? shadows}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      _mono(c, s.$1, color: soft, size: 2.2, shadows: shadows),
      SizedBox(height: 0.9 * c.u),
      _value(c, s.$2, size: size, ink: ink, unit: soft, shadows: shadows),
    ],
  );
}

// ═════════════════════════════ SIN FONDO ═════════════════════════════

/// 1. Texto limpio: título, km gigante y una tabla de datos. Sin fondo.
class ShareTextoLimpio extends StatelessWidget {
  final CoverContext c;
  const ShareTextoLimpio(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0xCCFFFFFF);
    final stats = c.stats().take(c.compact ? 3 : 4).toList();
    return Padding(
      padding: EdgeInsets.all(8 * u),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(),
          _mono(c, c.title.toUpperCase(), color: soft, size: 2.8, shadows: _shadow),
          SizedBox(height: 1.6 * u),
          if (c.config.showDistance) ...[
            _km(c, size: c.compact ? 22 : 30, ink: ink, unit: soft, shadows: _shadow),
            SizedBox(height: 4 * u),
          ],
          for (final s in stats) ...[
            _hairline(c, const Color(0x99FFFFFF)),
            Padding(
              padding: EdgeInsets.symmetric(vertical: 1.6 * u),
              child: Row(
                children: [
                  _mono(c, s.$1, color: soft, size: 2.5, shadows: _shadow),
                  const Spacer(),
                  _value(c, s.$2, size: 5.2, ink: ink, unit: soft, shadows: _shadow, align: Alignment.centerRight),
                ],
              ),
            ),
          ],
          _hairline(c, const Color(0x99FFFFFF)),
          SizedBox(height: 2.4 * u),
          Row(
            children: [
              _mono(c, c.date, color: soft, shadows: _shadow),
              const Spacer(),
              _brandMark(c, soft, shadows: _shadow),
            ],
          ),
        ],
      ),
    );
  }
}

/// 2. Banda de datos: título y una fila de datos al pie. Sin fondo.
class ShareBandaDatos extends StatelessWidget {
  final CoverContext c;
  const ShareBandaDatos(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0xCCFFFFFF);
    final stats = c.stats(includeDistance: true).take(4).toList();
    return Padding(
      padding: EdgeInsets.all(7 * u),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(),
          Text(c.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: c.f(5.6, color: ink, weight: FontWeight.w800, height: 1.05, shadows: _shadow)),
          SizedBox(height: 1 * u),
          _mono(c, '${coverWeekday(c.data.date)} · ${c.date}', color: soft, shadows: _shadow),
          SizedBox(height: 3 * u),
          _hairline(c, ink, t: 0.35),
          SizedBox(height: 2.6 * u),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                if (i > 0) SizedBox(width: 3 * u),
                Expanded(child: _cell(c, stats[i], ink: ink, soft: soft, size: 5.2, shadows: _shadow)),
              ],
            ],
          ),
          SizedBox(height: 2.6 * u),
          _hairline(c, const Color(0x66FFFFFF)),
          SizedBox(height: 2 * u),
          Row(
            children: [
              if (c.showMap)
                SizedBox(
                  width: 12 * u,
                  height: 6 * u,
                  child: _route(c, color: ink, stroke: 0.5, padding: 0.02),
                ),
              const Spacer(),
              _brandMark(c, soft, shadows: _shadow),
            ],
          ),
        ],
      ),
    );
  }
}

/// 3. Solo ruta: el trazado y un pie mínimo. Sin fondo.
class ShareSoloRuta extends StatelessWidget {
  final CoverContext c;
  const ShareSoloRuta(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0xCCFFFFFF);
    final line = [
      if (c.config.showPace && c.data.pace != '--') '${c.data.pace} /km',
      if (c.config.showTime && c.data.duration != '--') c.data.duration,
    ].join('  ·  ');
    return Center(
      child: Padding(
        padding: EdgeInsets.all(8 * u),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (c.showMap) ...[
              SizedBox(
                width: 72 * u,
                height: math.min(60 * u, c.h * 0.5),
                child: _route(c, color: ink, stroke: 1.2, glow: const Color(0x40000000), padding: 0.04),
              ),
              SizedBox(height: 5 * u),
            ],
            if (c.config.showDistance)
              _km(c, size: 11, ink: ink, unit: soft, shadows: _shadow),
            if (line.isNotEmpty) ...[
              SizedBox(height: 1.4 * u),
              _mono(c, line, color: soft, size: 2.8, shadows: _shadow),
            ],
            SizedBox(height: 2.4 * u),
            _brandMark(c, soft, shadows: _shadow),
          ],
        ),
      ),
    );
  }
}

/// 4. Etiqueta: ficha compacta oscura en el centro; el resto, transparente.
class ShareEtiqueta extends StatelessWidget {
  final CoverContext c;
  const ShareEtiqueta(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0x99FFFFFF);
    final stats = c.stats().take(3).toList();
    return Center(
      child: Container(
        width: 80 * u,
        padding: EdgeInsets.all(5 * u),
        decoration: BoxDecoration(
          color: const Color(0xF00B0B0F),
          borderRadius: BorderRadius.circular(1.2 * u),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(width: 1.4 * u, height: 1.4 * u, color: c.accent),
                SizedBox(width: 1.6 * u),
                Expanded(child: _mono(c, c.title.toUpperCase(), color: soft)),
                SizedBox(width: 2 * u),
                _mono(c, c.date, color: soft),
              ],
            ),
            SizedBox(height: 3 * u),
            if (c.config.showDistance) ...[
              _km(c, size: 15, ink: ink, unit: c.accent),
              SizedBox(height: 3 * u),
            ],
            _hairline(c, const Color(0x33FFFFFF)),
            SizedBox(height: 2.6 * u),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < stats.length; i++) ...[
                  if (i > 0) SizedBox(width: 3 * u),
                  Expanded(child: _cell(c, stats[i], ink: ink, soft: soft, size: 4.4)),
                ],
              ],
            ),
            SizedBox(height: 3 * u),
            Row(
              children: [
                if (c.showMap)
                  SizedBox(width: 14 * u, height: 7 * u, child: _route(c, color: c.accent, stroke: 0.5, padding: 0.02)),
                const Spacer(),
                _brandMark(c, soft),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ═════════════════════════════ CON TU FOTO ═════════════════════════════

/// Fondo sin foto: grafito con la ruta en marca de agua.
Widget _graphiteFallback(CoverContext c) {
  return Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: Color(0xFF111114)),
      if (c.showMap)
        Padding(
          padding: EdgeInsets.all(6 * c.u),
          child: _route(c, color: const Color(0x1FFFFFFF), stroke: 2.2, padding: 0.02),
        ),
    ],
  );
}

/// 5. Editorial: foto a sangre, cabecera fina y datos de revista al pie.
class ShareEditorial extends StatelessWidget {
  final CoverContext c;
  const ShareEditorial(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0xB3FFFFFF);
    final stats = c.stats(includeDistance: true).take(4).toList();
    return Stack(
      fit: StackFit.expand,
      children: [
        CoverPhotoLayer(style: c.style, fallback: _graphiteFallback(c)),
        // Velo al pie para leer los datos sobre cualquier foto.
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.18, 0.45, 1],
                colors: [Color(0x66000000), Color(0x00000000), Color(0x00000000), Color(0xD9000000)],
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
                  _brandMark(c, ink),
                  const Spacer(),
                  _mono(c, c.date.toUpperCase(), color: ink, size: 2.5),
                ],
              ),
              SizedBox(height: 1.4 * u),
              _hairline(c, soft),
              const Spacer(),
              Container(width: 9 * u, height: 0.8 * u, color: c.accent),
              SizedBox(height: 2.2 * u),
              Text(c.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: c.f(c.compact ? 6.6 : 8.4, color: ink, weight: FontWeight.w800, height: 1.0, spacing: -0.2)),
              SizedBox(height: 4 * u),
              for (var r = 0; r < stats.length; r += 2) ...[
                _hairline(c, const Color(0x66FFFFFF)),
                SizedBox(height: 2 * u),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _cell(c, stats[r], ink: ink, soft: soft, size: 6.4)),
                    SizedBox(width: 4 * u),
                    Expanded(
                      child: r + 1 < stats.length
                          ? _cell(c, stats[r + 1], ink: ink, soft: soft, size: 6.4)
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
                SizedBox(height: 2.4 * u),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 6. Suizo: papel claro, retícula, km gigante y un cuadro de acento.
class ShareSuizo extends StatelessWidget {
  final CoverContext c;
  const ShareSuizo(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Color(0xFF111111);
    const soft = Color(0x99111111);
    final stats = c.stats().take(3).toList();
    final hasPhoto = c.style.hasPhoto;
    return ColoredBox(
      color: const Color(0xFFF2F1EC),
      child: Padding(
        padding: EdgeInsets.all(6 * u),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _brandMark(c, ink),
                const Spacer(),
                _mono(c, '${coverWeekday(c.data.date)} ${c.date}', color: ink),
              ],
            ),
            SizedBox(height: 2 * u),
            _hairline(c, ink, t: 0.5),
            SizedBox(height: 3 * u),
            Expanded(
              child: hasPhoto
                  ? ClipRect(child: CoverPhotoLayer(style: c.style, fallback: const SizedBox.shrink()))
                  : (c.showMap ? _route(c, color: ink, stroke: 1.1, padding: 0.05) : const SizedBox.shrink()),
            ),
            SizedBox(height: 3 * u),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: c.config.showDistance
                      ? _km(c, size: c.compact ? 18 : 26, ink: ink, unit: soft)
                      : Text(c.title,
                          maxLines: 2, style: c.f(7, color: ink, weight: FontWeight.w800, height: 1.0)),
                ),
                SizedBox(width: 3 * u),
                Container(width: 7 * u, height: 7 * u, color: c.accent),
              ],
            ),
            if (c.config.showDistance) ...[
              SizedBox(height: 1.2 * u),
              _mono(c, c.title.toUpperCase(), color: soft, size: 2.5),
            ],
            SizedBox(height: 3 * u),
            _hairline(c, ink, t: 0.4),
            if (stats.isNotEmpty)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < stats.length; i++) ...[
                      if (i > 0) Container(width: 0.25 * u, color: const Color(0x33111111)),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(i == 0 ? 0 : 2.4 * u, 2.2 * u, 1 * u, 0),
                          child: _cell(c, stats[i], ink: ink, soft: soft, size: 4.8),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 7. Marco: foto enmarcada en blanco con la ficha impresa debajo.
class ShareMarco extends StatelessWidget {
  final CoverContext c;
  const ShareMarco(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Color(0xFF141414);
    const soft = Color(0x8C141414);
    final hasPhoto = c.style.hasPhoto;
    final stats = c.stats(includeDistance: true).take(c.compact ? 3 : 4).toList();
    return ColoredBox(
      color: const Color(0xFFFAFAF7),
      child: Padding(
        padding: EdgeInsets.fromLTRB(5 * u, 5 * u, 5 * u, 4 * u),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CoverPhotoLayer(
                      style: c.style,
                      fallback: ColoredBox(
                        color: const Color(0xFF15161A),
                        child: c.showMap
                            ? Padding(
                                padding: EdgeInsets.all(6 * u),
                                child: _route(c, color: c.accent, stroke: 1.1, padding: 0.04),
                              )
                            : null,
                      ),
                    ),
                    if (hasPhoto && c.showMap)
                      Positioned(
                        right: 3 * u,
                        bottom: 3 * u,
                        width: 18 * u,
                        height: 18 * u,
                        child: _route(c, color: Colors.white, stroke: 0.6, glow: const Color(0x66000000), padding: 0.02),
                      ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 4 * u),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text(c.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: c.f(4.8, color: ink, weight: FontWeight.w800, height: 1.0)),
                ),
                SizedBox(width: 2 * u),
                _mono(c, c.date, color: soft),
              ],
            ),
            SizedBox(height: 2.6 * u),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < stats.length; i++) ...[
                  if (i > 0) SizedBox(width: 3 * u),
                  Expanded(child: _cell(c, stats[i], ink: ink, soft: soft, size: 4.6)),
                ],
              ],
            ),
            SizedBox(height: 3 * u),
            Row(
              children: [
                Container(width: 1.4 * u, height: 1.4 * u, color: c.accent),
                const Spacer(),
                _brandMark(c, soft),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 8. Ficha técnica: ruta en recuadro y datos en retícula de celdas.
class ShareFichaTecnica extends StatelessWidget {
  final CoverContext c;
  const ShareFichaTecnica(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0x99FFFFFF);
    const line = Color(0x40FFFFFF);
    final stats = c.stats(includeDistance: true).take(c.compact ? 4 : 6).toList();
    final border = BorderSide(color: line, width: 0.25 * u);
    Widget statCell((String, String)? s) => Expanded(
          child: Container(
            padding: EdgeInsets.all(2.4 * u),
            decoration: BoxDecoration(border: Border(top: border, left: border)),
            child: s == null ? const SizedBox.shrink() : _cell(c, s, ink: ink, soft: soft, size: 5.6),
          ),
        );
    return Stack(
      fit: StackFit.expand,
      children: [
        CoverPhotoLayer(style: c.style, fallback: const ColoredBox(color: Color(0xFF0B0B0F))),
        if (c.style.hasPhoto) const ColoredBox(color: Color(0x8C000000)),
        Padding(
          padding: EdgeInsets.all(6 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(width: 1.4 * u, height: 1.4 * u, color: c.accent),
                  SizedBox(width: 1.6 * u),
                  Expanded(child: _mono(c, c.title.toUpperCase(), color: ink, size: 2.6)),
                  SizedBox(width: 2 * u),
                  _mono(c, c.date, color: soft, size: 2.6),
                ],
              ),
              SizedBox(height: 3 * u),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(border: Border.fromBorderSide(border)),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (c.showMap)
                        Padding(
                          padding: EdgeInsets.all(4 * u),
                          child: _route(c, color: c.accent, stroke: 0.9, padding: 0.04),
                        ),
                      Positioned(left: 2 * u, top: 1.6 * u, child: _mono(c, 'RUTA', color: soft, size: 2)),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 3 * u),
              if (stats.isNotEmpty)
                Container(
                  decoration: BoxDecoration(border: Border(right: border, bottom: border)),
                  child: Column(
                    children: [
                      for (var r = 0; r < stats.length; r += 2)
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              statCell(stats[r]),
                              statCell(r + 1 < stats.length ? stats[r + 1] : null),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              SizedBox(height: 3 * u),
              Align(alignment: Alignment.centerRight, child: _brandMark(c, soft)),
            ],
          ),
        ),
      ],
    );
  }
}

// ═════════════════════════════ CLÁSICAS ═════════════════════════════

/// Mapa 3D descargado (si hay) a sangre; si no, color de fondo con la ruta.
Widget _mapOrRoute(CoverContext c, ui.Image? map, {required Color bg, required Color route, double top = 14}) {
  if (map != null && c.config.showMap) {
    return RawImage(image: map, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
  }
  return Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: bg),
      if (c.showMap)
        Padding(
          padding: EdgeInsets.fromLTRB(8 * c.u, top * c.u, 8 * c.u, c.h * 0.4),
          child: _route(c, color: route, stroke: 1, padding: 0.04),
        ),
    ],
  );
}

String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// El Cartógrafo: el mapa a sangre y los datos flotando al pie.
class ShareCartografo extends StatelessWidget {
  final CoverContext c;
  final ui.Image? map;
  const ShareCartografo(this.c, {super.key, this.map});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0xB3FFFFFF);
    final stats = c.stats().take(c.compact ? 3 : 4).toList();
    return Stack(
      fit: StackFit.expand,
      children: [
        _mapOrRoute(c, map, bg: const Color(0xFF0A0A1A), route: c.accent),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.5, 1],
              colors: [Color(0x00000000), Color(0xCC000000)],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.all(7 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(),
              _mono(c, c.title.toUpperCase(), color: soft, size: 2.6, shadows: _shadow),
              SizedBox(height: 1.4 * u),
              if (c.config.showDistance) ...[
                _km(c, size: c.compact ? 16 : 20, ink: ink, unit: c.accent, shadows: _shadow),
                SizedBox(height: 3.4 * u),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < stats.length; i++) ...[
                    if (i > 0) SizedBox(width: 3 * u),
                    Expanded(child: _cell(c, stats[i], ink: ink, soft: soft, size: 4.6, shadows: _shadow)),
                  ],
                ],
              ),
              SizedBox(height: 3 * u),
              Row(
                children: [
                  _mono(c, c.date, color: soft, shadows: _shadow),
                  const Spacer(),
                  _brandMark(c, soft, shadows: _shadow),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// El Diario: estética de revista, día de la semana gigante (nunca se corta).
class ShareDiario extends StatelessWidget {
  final CoverContext c;
  final ui.Image? map;
  const ShareDiario(this.c, {super.key, this.map});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0xA6FFFFFF);
    final stats = c.stats().take(c.compact ? 2 : 4).toList();
    return Stack(
      fit: StackFit.expand,
      children: [
        _mapOrRoute(c, map, bg: const Color(0xFF111827), route: const Color(0x33FFFFFF), top: 46),
        const ColoredBox(color: Color(0x99000000)),
        Padding(
          padding: EdgeInsets.all(7 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _mono(c, 'VOL. ${c.data.date.month.toString().padLeft(2, '0')} — RUNNING', color: soft),
                  const Spacer(),
                  _mono(c, c.date, color: soft),
                ],
              ),
              SizedBox(height: 3 * u),
              // FittedBox: "MIÉRCOLES" entra completo en cualquier ancho.
              SizedBox(
                width: double.infinity,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(coverWeekday(c.data.date),
                      maxLines: 1, style: c.f(17, color: ink, weight: FontWeight.w400, height: 1.0, spacing: -0.3)),
                ),
              ),
              SizedBox(height: 2.4 * u),
              _hairline(c, const Color(0x66FFFFFF)),
              SizedBox(height: 3 * u),
              Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: c.f(4.4, color: soft, weight: FontWeight.w500)),
              const Spacer(),
              if (c.config.showDistance) ...[
                _km(c, size: c.compact ? 18 : 24, ink: ink, unit: soft),
                SizedBox(height: 3 * u),
              ],
              for (final s in stats) ...[
                _hairline(c, const Color(0x40FFFFFF)),
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 1.5 * u),
                  child: Row(
                    children: [
                      _mono(c, s.$1, color: soft),
                      const Spacer(),
                      _value(c, s.$2, size: 4.4, ink: ink, unit: soft, align: Alignment.centerRight),
                    ],
                  ),
                ),
              ],
              SizedBox(height: 2.4 * u),
              Align(alignment: Alignment.centerRight, child: _brandMark(c, soft)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Línea de tiempo: la carrera contada en hitos sobre una línea vertical.
class ShareTimeline extends StatelessWidget {
  final CoverContext c;
  const ShareTimeline(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    const ink = Colors.white;
    const soft = Color(0x99FFFFFF);
    final d = c.data;
    final hasClock = d.date.hour != 0 || d.date.minute != 0;
    final events = <(String, String, String)>[
      (hasClock ? _hhmm(d.date) : c.date, 'INICIO', 'Salida'),
      if (c.config.showPace && d.pace != '--') ('${d.pace} /km', 'RITMO MEDIO', 'Sostenido de principio a fin'),
      if (c.config.showElevation && d.elevationGain > 0) ('+${d.elevationGain} m', 'DESNIVEL', 'Subida acumulada'),
      if (c.config.showTime && d.duration != '--') (d.duration, 'META', 'Entrenamiento completado'),
    ];
    if (events.length < 2) events.add(('${c.km} km', 'META', 'Entrenamiento completado'));
    final shown = c.compact ? events.take(3).toList() : events;
    final dot = 3.2 * u;
    return ColoredBox(
      color: const Color(0xFF0A0A0C),
      child: Padding(
        padding: EdgeInsets.all(7 * u),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _mono(c, 'CARRERA · ${c.date}', color: c.accent),
            SizedBox(height: 1.6 * u),
            Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.f(4.4, color: soft, weight: FontWeight.w600)),
            if (c.config.showDistance) ...[
              SizedBox(height: 1 * u),
              _km(c, size: c.compact ? 14 : 18, ink: ink, unit: c.accent),
            ],
            SizedBox(height: 5 * u),
            Expanded(
              child: Stack(
                children: [
                  Positioned(
                    left: dot / 2 - 0.2 * u,
                    top: dot / 2,
                    bottom: dot / 2,
                    child: Container(width: 0.4 * u, color: c.accent.withValues(alpha: 0.45)),
                  ),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (value, title, desc) in shown)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: dot,
                              height: dot,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0A0A0C),
                                shape: BoxShape.circle,
                                border: Border.all(color: c.accent, width: 0.7 * u),
                              ),
                            ),
                            SizedBox(width: 4 * u),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _mono(c, title, color: c.accent, size: 2.3),
                                  SizedBox(height: 0.6 * u),
                                  _value(c, value, size: 6, ink: ink, unit: soft),
                                  SizedBox(height: 0.4 * u),
                                  Text(desc,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: c.f(2.8, color: soft, weight: FontWeight.w400)),
                                ],
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(height: 4 * u),
            Align(alignment: Alignment.centerRight, child: _brandMark(c, soft)),
          ],
        ),
      ),
    );
  }
}

/// Esquinas en corchete y mira central del Cyber HUD (medidas en `u`).
class _HudFramePainter extends CustomPainter {
  final double u;
  final Color line;
  _HudFramePainter(this.u, this.line);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = line
      ..strokeWidth = 0.4 * u
      ..style = PaintingStyle.stroke;
    final m = 4 * u;
    final k = 6 * u;
    final w = size.width, h = size.height;
    canvas.drawPath(Path()..moveTo(m, m + k)..lineTo(m, m)..lineTo(m + k, m), p);
    canvas.drawPath(Path()..moveTo(w - m - k, m)..lineTo(w - m, m)..lineTo(w - m, m + k), p);
    canvas.drawPath(Path()..moveTo(m, h - m - k)..lineTo(m, h - m)..lineTo(m + k, h - m), p);
    canvas.drawPath(Path()..moveTo(w - m - k, h - m)..lineTo(w - m, h - m)..lineTo(w - m, h - m - k), p);
  }

  @override
  bool shouldRepaint(_HudFramePainter old) => old.u != u || old.line != line;
}

/// Cyber HUD: interfaz sci-fi en verde fósforo, ahora en mono y a escala.
class ShareCyberHud extends StatelessWidget {
  final CoverContext c;
  const ShareCyberHud(this.c, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = c.u;
    final green = c.accent;
    const pink = Color(0xFFFF0055);
    const ink = Colors.white;
    final soft = green.withValues(alpha: 0.7);
    final stats = c.stats().take(c.compact ? 2 : 4).toList();
    final glow = [Shadow(color: green, blurRadius: 3 * u)];
    final border = BorderSide(color: green.withValues(alpha: 0.35), width: 0.25 * u);
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF050811)),
        CustomPaint(painter: _HudFramePainter(u, green.withValues(alpha: 0.6))),
        if (c.showMap)
          Padding(
            padding: EdgeInsets.fromLTRB(12 * u, 16 * u, 12 * u, c.h * 0.48),
            child: _route(c, color: green.withValues(alpha: 0.85), glow: green.withValues(alpha: 0.35), stroke: 0.6, padding: 0.04),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(8 * u, 7 * u, 8 * u, 7 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(width: 1.6 * u, height: 1.6 * u, color: green),
                  SizedBox(width: 1.6 * u),
                  Expanded(child: _mono(c, '[ HYBRIDPACE // HUD ]', color: green, size: 2.4)),
                  _mono(c, '[ ${c.date} ]', color: pink, size: 2.4),
                ],
              ),
              const Spacer(),
              if (c.config.showDistance) ...[
                _mono(c, 'TARGET_DISTANCE', color: const Color(0x80FFFFFF), size: 2.2),
                SizedBox(height: 1 * u),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(c.data.distanceKm.toStringAsFixed(2),
                          style: c.f(c.compact ? 13 : 16, color: ink, weight: FontWeight.w700, family: kShareFontMono, shadows: glow)),
                      SizedBox(width: 2 * u),
                      Text('KM', style: c.f(4.4, color: green, weight: FontWeight.w700, family: kShareFontMono)),
                    ],
                  ),
                ),
                SizedBox(height: 2.4 * u),
                // Avance hacia una maratón (42,195 km).
                Container(
                  height: 0.8 * u,
                  color: const Color(0x1AFFFFFF),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: (c.data.distanceKm / 42.195).clamp(0.04, 1.0),
                    child: Container(color: green),
                  ),
                ),
                SizedBox(height: 4 * u),
              ],
              for (var r = 0; r < stats.length; r += 2)
                Padding(
                  padding: EdgeInsets.only(bottom: 2 * u),
                  child: Row(
                    children: [
                      for (final i in [r, r + 1]) ...[
                        if (i > r) SizedBox(width: 2 * u),
                        Expanded(
                          child: i < stats.length
                              ? Container(
                                  padding: EdgeInsets.all(2.4 * u),
                                  decoration: BoxDecoration(
                                    color: const Color(0xE60D1322),
                                    border: Border.fromBorderSide(border),
                                  ),
                                  child: _cell(c, stats[i], ink: ink, soft: soft, size: 4.6),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              SizedBox(height: 1.6 * u),
              Row(
                children: [
                  _mono(c, 'SYS.OK', color: green.withValues(alpha: 0.5), size: 2.2),
                  const Spacer(),
                  _brandMark(c, const Color(0x66FFFFFF)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
