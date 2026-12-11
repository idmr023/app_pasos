import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/services/route_3d_export.dart';
import 'package:app_pasos/utils/contour_bands.dart';
import 'package:app_pasos/utils/run_analysis.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

/// Vista 3D "por capas" (vista explotada): el relieve cortado en bandas de
/// curvas de nivel que se separan en 3D, con la ruta encima de cada banda y
/// tarjetas de datos flotando. Todo son widgets reales con `Transform` en
/// perspectiva (no HTML-in-Canvas), así que las tarjetas se tocan aunque
/// estén giradas. Ver `docs/ROUTE_3D.md`.
class ExplodedRouteView extends StatefulWidget {
  final Scene3D scene;

  /// Del `LiveTerrainController` o calculadas una vez para la carrera.
  final ContourBands bands;
  final Route3DStats stats;

  /// Pin "Ahora"/"Tú" con anillo pulsante + insignia EN VIVO.
  final bool live;

  /// 'Ahora' (espectador) o 'Tú' (corredor).
  final String nowLabel;

  /// Sin tarjetas ni barra (mapa embebido del corredor).
  final bool compact;

  /// Abre plana y se "desarma" sola a los 350 ms.
  final bool startAssembled;

  /// Botón "Ampliar" en modo compacto.
  final VoidCallback? onExpand;

  const ExplodedRouteView({
    super.key,
    required this.scene,
    required this.bands,
    required this.stats,
    this.live = false,
    this.nowLabel = 'Ahora',
    this.compact = false,
    this.startAssembled = true,
    this.onExpand,
  });

  @override
  State<ExplodedRouteView> createState() => _ExplodedRouteViewState();
}

/// Paletas de la base a la cumbre.
const _snowPalette = <Color>[
  Color(0xFF2E3B55), Color(0xFF55688A), Color(0xFF8DA0BD), Color(0xFFBCCADB), Color(0xFFDDE5EF), Color(0xFFF6F8FB),
];
const _summerPalette = <Color>[
  Color(0xFF4F7A55), Color(0xFF80AC7C), Color(0xFF9EC082), Color(0xFFC2CE94), Color(0xFFCEC4A0),
  Color(0xFFBEB8AC), Color(0xFFC6C3BE), Color(0xFFE4E4E2), Color(0xFFF8F9FA),
];

const double _s = 340; // lado del mapa en coordenadas de página
const _cardHeights = [100.0, 118.0, 72.0];
const _explodedYaw = -0.55, _explodedTilt = 0.98;
const _attribution = 'Relieve: AWS Terrain Tiles · Imágenes © Esri';

class _Layer {
  final String id;
  final double z, order;
  final Rect rect;
  final Widget child;
  const _Layer(this.id, this.z, this.order, this.rect, this.child);
}

class _Pin {
  final String letter, name;
  final int index;
  const _Pin(this.letter, this.name, this.index);
}

class _ExplodedRouteViewState extends State<ExplodedRouteView> with TickerProviderStateMixin {
  // Estado actual y objetivo: t = cuánto está desarmada (0–1).
  double _t = 0, _yaw = 0, _tilt = 0, _zoom = 1;
  double _tT = 0, _yawT = 0, _tiltT = 0, _zoomT = 1;
  double _yaw0 = 0, _zoom0 = 1;

  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  late final AnimationController _pulse;
  Timer? _autoExplode;

  bool _summer = false;
  int? _scrub; // índice de la ruta que el usuario recorre en el perfil
  int? _highlight; // 0 = A, 1 = B, 2 = C

  // Geometría cacheada por escena/bandas (no depende de la cámara ni la paleta).
  List<Path> _bandPaths = const [];
  Map<int, Path> _routeOutline = const {};
  Map<int, Map<Color, Path>> _routeColored = const {};

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
    if (widget.live) _pulse.repeat();
    _buildBands();
    _buildRoute();
    if (widget.startAssembled) {
      _autoExplode = Timer(const Duration(milliseconds: 350), () {
        if (mounted) _setExploded(true);
      });
    } else {
      _t = _tT = 1;
      _yaw = _yawT = _explodedYaw;
      _tilt = _tiltT = _explodedTilt;
    }
  }

  @override
  void didUpdateWidget(ExplodedRouteView old) {
    super.didUpdateWidget(old);
    if (!identical(old.bands, widget.bands)) {
      _buildBands();
      _buildRoute();
    } else if (!identical(old.scene, widget.scene)) {
      _buildRoute();
    }
    if (_scrub != null && _scrub! >= widget.scene.rx.length) _scrub = null;
    if (widget.live != old.live) {
      if (widget.live) {
        _pulse.repeat();
      } else {
        _pulse.stop();
      }
    }
  }

  @override
  void dispose() {
    _autoExplode?.cancel();
    _ticker.dispose();
    _pulse.dispose();
    super.dispose();
  }

  // ───────────── Geometría ─────────────

  static Offset _unitOf(Scene3D s, int i) => Offset((s.rx[i] + 1) / 2, (1 - s.ry[i]) / 2);

  void _buildBands() {
    final b = widget.bands;
    _bandPaths = [
      for (var k = 1; k <= b.count; k++) _ringsPath(b.rings[k - 1]),
    ];
  }

  static Path _ringsPath(List<List<Offset>> rings) {
    final p = Path()..fillType = PathFillType.evenOdd;
    for (final ring in rings) {
      if (ring.length < 3) continue;
      Offset pt(int i) => ring[i % ring.length] * _s;
      Offset mid(Offset a, Offset b) => Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final start = mid(pt(ring.length - 1), pt(0));
      p.moveTo(start.dx, start.dy);
      for (var i = 0; i < ring.length; i++) {
        final c = pt(i), m = mid(pt(i), pt(i + 1));
        p.quadraticBezierTo(c.dx, c.dy, m.dx, m.dy);
      }
      p.close();
    }
    return p;
  }

  /// Cada tramo i → i+1 va en la banda de su punto medio: la ruta "sube los
  /// escalones" y se corta entre capas al separarlas.
  void _buildRoute() {
    final s = widget.scene;
    final outline = <int, Path>{};
    final colored = <int, Map<Color, Path>>{};
    int? lastBand;
    Color? lastColor;
    for (var i = 0; i + 1 < s.rx.length; i++) {
      final a = _unitOf(s, i), b = _unitOf(s, i + 1);
      final band = widget.bands.bandAtUnit((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final color = i < s.routeColors.length ? s.routeColors[i] : GradeColors.flat;
      final pa = a * _s, pb = b * _s;
      final o = outline.putIfAbsent(band, Path.new);
      final c = colored.putIfAbsent(band, () => {}).putIfAbsent(color, Path.new);
      if (band != lastBand) o.moveTo(pa.dx, pa.dy);
      o.lineTo(pb.dx, pb.dy);
      if (band != lastBand || color != lastColor) c.moveTo(pa.dx, pa.dy);
      c.lineTo(pb.dx, pb.dy);
      lastBand = band;
      lastColor = color;
    }
    _routeOutline = outline;
    _routeColored = colored;
  }

  Color _bandColor(int k) {
    final pal = _summer ? _summerPalette : _snowPalette;
    final kk = widget.bands.count;
    final f = kk == 0 ? 0.0 : k / kk;
    final pos = f * (pal.length - 1);
    final i = pos.floor().clamp(0, pal.length - 1);
    final j = math.min(i + 1, pal.length - 1);
    return Color.lerp(pal[i], pal[j], pos - i)!;
  }

  // ───────────── Animación ─────────────

  double get _gap => (0.30 * _s / math.max(widget.bands.count, 1)).clamp(7.0, 18.0);
  double get _topZ => widget.bands.count * _gap;
  double _zBand(int k) => _t * k * _gap;

  static double _nearestAngle(double target, double current) =>
      target + 2 * math.pi * ((current - target) / (2 * math.pi)).roundToDouble();

  void _animate() {
    if (!_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (dt <= 0) return;
    final a = 1 - math.exp(-math.min(dt, 0.1) * 6.5);
    setState(() {
      _t += (_tT - _t) * a;
      _yaw += (_yawT - _yaw) * a;
      _tilt += (_tiltT - _tilt) * a;
      _zoom += (_zoomT - _zoom) * a;
      final done = (_tT - _t).abs() < 1e-4 &&
          (_yawT - _yaw).abs() < 1e-4 &&
          (_tiltT - _tilt).abs() < 1e-4 &&
          (_zoomT - _zoom).abs() < 1e-4;
      if (done) {
        _t = _tT;
        _yaw = _yawT;
        _tilt = _tiltT;
        _zoom = _zoomT;
        _ticker.stop();
      }
    });
  }

  void _setExploded(bool exploded) {
    _autoExplode?.cancel();
    setState(() {
      _tT = exploded ? 1 : 0;
      _yawT = _nearestAngle(exploded ? _explodedYaw : 0, _yaw);
      _tiltT = exploded ? _explodedTilt : 0;
      _zoomT = 1;
    });
    _animate();
  }

  void _setSeparation(double v) {
    _autoExplode?.cancel();
    final flatCam = _tiltT < 0.05;
    setState(() {
      if (_tT <= 0.02 && v > 0.02 && flatCam) {
        _yawT = _nearestAngle(_explodedYaw, _yaw);
        _tiltT = _explodedTilt;
      }
      _tT = v.clamp(0.0, 1.0);
    });
    _animate();
  }

  void _resetView() => _setExploded(_tT >= 0.5);

  void _onScaleStart(ScaleStartDetails d) {
    _autoExplode?.cancel();
    _yaw0 = _yaw;
    _zoom0 = _zoom;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    setState(() {
      if (d.pointerCount >= 2) {
        _zoom = _zoomT = (_zoom0 * d.scale).clamp(0.6, 2.2);
        _yaw = _yawT = _yaw0 + d.rotation;
      } else {
        _yaw = _yawT = _yaw - d.focalPointDelta.dx * 0.008;
        _tilt = _tiltT = (_tilt - d.focalPointDelta.dy * 0.005).clamp(0.0, 1.2);
      }
    });
  }

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) _setSeparation(_tT + e.scrollDelta.dy * 0.0012);
  }

  // ───────────── Cámara ─────────────

  Matrix4 _camera(Size view, Size page) {
    final fit = math.max(0.05, math.min((view.width - 28) / page.width, (view.height - 28) / page.height));
    final k = fit * (1 + 0.22 * math.sin(_tilt)) * _zoom; // inclinada se acorta: acercar un poco
    final focal = 1.7 * math.max(view.width, view.height);
    final pivotZ = _t * _topZ * 0.4;
    return Matrix4.translationValues(view.width / 2, view.height / 2, 0)
      ..multiply(Matrix4.identity()..setEntry(3, 2, -1 / focal)) // perspectiva: +z hacia el ojo
      ..multiply(Matrix4.rotationX(_tilt)) // 0 = cenital
      ..multiply(Matrix4.rotationZ(_yaw))
      ..multiply(Matrix4.diagonal3Values(k, k, k))
      ..multiply(Matrix4.translationValues(-page.width / 2, -page.height / 2, -pivotZ));
  }

  /// Punto de página → pantalla; null si queda detrás del ojo.
  static (Offset, double)? _project(Matrix4 m, double x, double y, double z) {
    final s = m.storage;
    final w = s[3] * x + s[7] * y + s[11] * z + s[15];
    if (w <= 0.05) return null;
    return (
      Offset((s[0] * x + s[4] * y + s[8] * z + s[12]) / w, (s[1] * x + s[5] * y + s[9] * z + s[13]) / w),
      w,
    );
  }

  // ───────────── Página ─────────────

  /// Rectángulos del mapa y las tarjetas, y el tamaño de la página.
  (Rect, List<Rect>, Size) _layout(Size view) {
    const map = Rect.fromLTWH(0, 0, _s, _s);
    if (widget.compact) return (map, const [], const Size(_s, _s));
    if (view.width <= 1.15 * view.height) {
      final cards = <Rect>[];
      var y = _s + 16;
      for (final h in _cardHeights) {
        cards.add(Rect.fromLTWH(0, y, _s, h));
        y += h + 12;
      }
      return (map, cards, Size(_s, y - 12));
    }
    final total = _cardHeights.reduce((a, b) => a + b) + 12 * (_cardHeights.length - 1);
    var y = (_s - total) / 2;
    final cards = <Rect>[];
    for (final h in _cardHeights) {
      cards.add(Rect.fromLTWH(_s + 18, y, 300, h));
      y += h + 12;
    }
    return (map, cards, const Size(_s + 18 + 300, _s));
  }

  List<_Pin> get _pins {
    final s = widget.scene;
    final last = s.rx.length - 1;
    final pins = <_Pin>[const _Pin('A', 'Salida', 0)];
    final h = s.routeHeightsAbs;
    if (h.isNotEmpty) {
      var top = 0;
      for (var i = 1; i < h.length; i++) {
        if (h[i] > h[top]) top = i;
      }
      if (s.maxAltitude - s.minAltitude >= 3) pins.add(_Pin('B', 'Cumbre', top));
    }
    if (last > 0) pins.add(_Pin('C', widget.live ? widget.nowLabel : 'Meta', last));
    return pins;
  }

  double _altAt(int i) {
    final h = widget.scene.routeHeightsAbs;
    return h.isEmpty ? 0 : h[i.clamp(0, h.length - 1)];
  }

  double _kmAt(int i) {
    final c = widget.scene.routeCumMeters;
    return c.isEmpty ? 0 : c[i.clamp(0, c.length - 1)] / 1000;
  }

  String _pinLabel(_Pin p) {
    if (p.letter == 'C' && widget.live) return '${p.name} · ${widget.stats.distanceKm.toStringAsFixed(2)} km';
    return '${p.name} · ${_altAt(p.index).round()} m';
  }

  String get _scrubLabel => _scrub == null
      ? 'Desliza para recorrer'
      : 'km ${_kmAt(_scrub!).toStringAsFixed(1)} · ${_altAt(_scrub!).round()} m';

  void _scrubTo(double fraction) {
    final s = widget.scene;
    if (s.rx.isEmpty) return;
    final f = fraction.clamp(0.0, 1.0);
    final c = s.routeCumMeters;
    int idx;
    if (c.isEmpty || c.last <= 0) {
      idx = (f * (s.rx.length - 1)).round();
    } else {
      final target = f * c.last;
      var lo = 0, hi = c.length - 1;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (c[mid] < target) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      idx = lo;
    }
    setState(() {
      _scrub = idx.clamp(0, s.rx.length - 1);
      _highlight = null;
    });
  }

  // ───────────── UI ─────────────

  @override
  Widget build(BuildContext context) {
    final viewport = LayoutBuilder(builder: (context, c) => _viewport(Size(c.maxWidth, c.maxHeight)));
    if (widget.compact) return viewport;
    return Column(children: [Expanded(child: viewport), _controls()]);
  }

  Widget _viewport(Size view) {
    final (map, cards, page) = _layout(view);
    final cam = _camera(view, page);
    final t = _t;
    final k = widget.bands.count;
    final gap = _gap;

    final layers = <_Layer>[
      _Layer(
        'sheet',
        0,
        0,
        Rect.fromLTWH(0, 0, page.width, page.height).inflate(14),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
            ),
          ),
        ),
      ),
      for (var i = 0; i < cards.length; i++)
        _Layer(
          'shadow$i',
          0,
          0.5,
          cards[i],
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.45 * t), blurRadius: 24 * t),
                ],
              ),
            ),
          ),
        ),
      _Layer('band0', 0, 1, map, _bandLayer(0, null)),
      for (var b = 1; b <= k; b++) ...[
        _Layer('wall$b', _zBand(b) - math.min(6, gap) * t, 2.0 * b, map, _bandLayer(b, _bandPaths[b - 1], wall: true)),
        _Layer('band$b', _zBand(b), 2.0 * b + 1, map, _bandLayer(b, _bandPaths[b - 1])),
      ],
      for (var i = 0; i < cards.length; i++) ...[
        _Layer(
          'card$i',
          t * (26 + 12 * i),
          100.0 + 2 * i,
          cards[i],
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
            ),
          ),
        ),
        _Layer('content$i', t * (26 + 12 * i) + t * 16, 101.0 + 2 * i, cards[i], _cardContent(i, cards[i].width)),
      ],
    ];
    layers.sort((a, b) {
      final c = a.z.compareTo(b.z);
      return c != 0 ? c : a.order.compareTo(b.order);
    });

    return Listener(
      onPointerSignal: _onPointerSignal,
      child: GestureDetector(
        key: const ValueKey('exploded-viewport'),
        behavior: HitTestBehavior.opaque,
        onScaleStart: _onScaleStart,
        onScaleUpdate: _onScaleUpdate,
        child: ClipRect(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              const Positioned.fill(child: ColoredBox(color: Color(0xFF0B1022))),
              for (final l in layers)
                Positioned(
                  key: ValueKey(l.id),
                  left: 0,
                  top: 0,
                  width: l.rect.width,
                  height: l.rect.height,
                  child: Transform(
                    transform: cam.clone()..multiply(Matrix4.translationValues(l.rect.left, l.rect.top, l.z)),
                    child: l.child,
                  ),
                ),
              ..._pinWidgets(cam, map, view),
              if (!widget.scene.terrain.realElevation || k == 0)
                const Positioned(
                  top: 8,
                  left: 16,
                  right: 16,
                  child: IgnorePointer(
                    child: Center(
                      child: _Notice('Sin relieve real: la maqueta queda plana'),
                    ),
                  ),
                ),
              Positioned(
                right: 8,
                bottom: 4,
                child: IgnorePointer(
                  child: Text(_attribution, style: TextStyle(color: Colors.white38, fontSize: widget.compact ? 8 : 9)),
                ),
              ),
              if (widget.compact) _compactButtons(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bandLayer(int k, Path? path, {bool wall = false}) {
    final base = _bandColor(k);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: const Size(_s, _s),
          painter: _BandPainter(
            path: path,
            fill: wall ? Color.lerp(base, Colors.black, 0.38)! : base,
            stroke: wall ? null : Color.lerp(base, Colors.black, 0.22)!,
            routeOutline: wall ? null : _routeOutline[k],
            routeColored: wall ? null : _routeColored[k],
          ),
        ),
      ),
    );
  }

  List<Widget> _pinWidgets(Matrix4 cam, Rect map, Size view) {
    final s = widget.scene;
    if (s.rx.isEmpty) return const [];
    Offset unit(int i) => _unitOf(s, i);
    (Offset, double)? at(int i) {
      final u = unit(i);
      final band = widget.bands.bandAtUnit(u.dx, u.dy);
      final p = _project(cam, map.left + u.dx * _s, map.top + u.dy * _s, _zBand(band) + 0.5);
      if (p == null) return null;
      final o = p.$1;
      if (o.dx < -40 || o.dy < -40 || o.dx > view.width + 40 || o.dy > view.height + 40) return null;
      return p;
    }

    final items = <(double, Widget)>[];
    final pins = _pins;
    for (var j = 0; j < pins.length; j++) {
      final pin = pins[j];
      final p = at(pin.index);
      if (p == null) continue;
      final isNow = pin.letter == 'C' && widget.live;
      items.add((p.$2, _positionedPin(p.$1, _pinLabel(pin), highlighted: _highlight == j, pulse: isNow)));
    }
    if (_scrub != null) {
      final p = at(_scrub!);
      if (p != null) items.add((p.$2 - 1e-6, _positionedPin(p.$1, _scrubLabel, scrub: true)));
    }
    // De lejos a cerca: mayor w primero.
    items.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final i in items) i.$2];
  }

  Widget _positionedPin(Offset at, String label, {bool highlighted = false, bool pulse = false, bool scrub = false}) {
    final dotColor = scrub ? AppTheme.secondary : (highlighted ? AppTheme.secondary : Colors.white);
    return Positioned(
      left: at.dx,
      top: at.dy,
      child: IgnorePointer(
        child: FractionalTranslation(
          translation: const Offset(-0.5, -1),
          child: Transform.translate(
            offset: const Offset(0, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: scrub ? AppTheme.secondary : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: highlighted ? Border.all(color: AppTheme.secondary, width: 2) : null,
                    boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: scrub ? Colors.white : const Color(0xFF0B1022),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(width: 1.5, height: 12, color: Colors.white70),
                SizedBox(
                  width: 8,
                  height: 8,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      if (pulse)
                        AnimatedBuilder(
                          animation: _pulse,
                          builder: (_, _) {
                            final v = _pulse.value;
                            return OverflowBox(
                              maxWidth: 40,
                              maxHeight: 40,
                              child: Container(
                                width: 8 + 26 * v,
                                height: 8 + 26 * v,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: AppTheme.secondary.withValues(alpha: 1 - v), width: 2),
                                ),
                              ),
                            );
                          },
                        ),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: pulse ? AppTheme.secondary : dotColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFF0B1022), width: 1.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ───────────── Tarjetas ─────────────

  Widget _cardContent(int i, double w) {
    const pad = 12.0;
    final inner = w - 2 * pad;
    final children = switch (i) {
      0 => _summaryCard(),
      1 => _profileCard(inner),
      _ => _pointsCard(),
    };
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.all(pad),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: inner,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: children),
          ),
        ),
      ),
    );
  }

  String _fmtStep(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  List<Widget> _summaryCard() {
    final b = widget.bands;
    final st = widget.stats;
    final sub = b.count == 0
        ? 'Sin curvas de nivel · ${widget.scene.minAltitude.round()}–${widget.scene.maxAltitude.round()} m'
        : 'Curvas cada ${_fmtStep(b.step)} m · ${b.minHeight.round()}–${b.maxHeight.round()} m';
    return [
      Row(
        children: [
          Expanded(
            child: Text(st.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          if (widget.live) ...[const SizedBox(width: 6), _liveBadge()],
          const SizedBox(width: 4),
          SizedBox(
            width: 30,
            height: 30,
            child: IconButton(
              padding: EdgeInsets.zero,
              tooltip: _summer ? 'Paleta nieve' : 'Paleta verano',
              iconSize: 18,
              onPressed: () => setState(() => _summer = !_summer),
              icon: const Icon(Icons.palette_outlined, color: Colors.white70),
            ),
          ),
        ],
      ),
      Text(sub, style: const TextStyle(color: Colors.white54, fontSize: 10.5)),
      const SizedBox(height: 6),
      Row(
        children: [
          _metric('${st.distanceKm.toStringAsFixed(2)} km', 'DISTANCIA'),
          _metric(formatRunDuration(st.duration), 'TIEMPO'),
          _metric(st.paceMinPerKm > 0 ? '${formatPace(st.paceMinPerKm)} /km' : '--', 'RITMO'),
          _metric('+${widget.scene.gain.round()} m', 'DESNIVEL'),
        ],
      ),
    ];
  }

  Widget _metric(String value, String label) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
            ),
            Text(label, style: const TextStyle(color: Colors.white54, fontSize: 9.5, letterSpacing: 0.5)),
          ],
        ),
      );

  Widget _liveBadge() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: AppTheme.error, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FadeTransition(
              opacity: Tween<double>(begin: 1, end: 0.25).animate(_pulse),
              child: Container(width: 6, height: 6, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
            ),
            const SizedBox(width: 4),
            const Text('EN VIVO', style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800)),
          ],
        ),
      );

  List<Widget> _profileCard(double width) {
    final pins = _pins;
    return [
      Row(
        children: [
          const Flexible(
            child: Text('PERFIL DE ELEVACIÓN',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white54, fontSize: 9.5, letterSpacing: 0.5)),
          ),
          const SizedBox(width: 8),
          Text(_scrubLabel,
              maxLines: 1,
              style: TextStyle(
                color: _scrub == null ? Colors.white38 : AppTheme.secondary,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              )),
        ],
      ),
      const SizedBox(height: 6),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _scrubTo(d.localPosition.dx / width),
        onHorizontalDragUpdate: (d) => _scrubTo(d.localPosition.dx / width),
        child: SizedBox(
          width: width,
          height: 58,
          child: CustomPaint(
            painter: _ProfilePainter(
              cum: widget.scene.routeCumMeters,
              heights: widget.scene.routeHeightsAbs,
              marks: [for (final p in pins) (p.letter, p.index)],
              scrub: _scrub,
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _pointsCard() {
    final pins = _pins;
    return [
      Row(
        children: [
          for (var j = 0; j < pins.length; j++)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() {
                  _scrub = pins[j].index;
                  _highlight = j;
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: _highlight == j ? AppTheme.secondary.withValues(alpha: 0.15) : null,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(color: AppTheme.secondary, shape: BoxShape.circle),
                        child: Text(pins[j].letter,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(pins[j].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11.5)),
                            Text('${_altAt(pins[j].index).round()} m',
                                style: const TextStyle(color: Colors.white54, fontSize: 10)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ];
  }

  // ───────────── Controles ─────────────

  Widget _compactButtons() => Positioned(
        right: 6,
        top: 6,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _smallButton(_tT >= 0.5 ? 'Armar' : 'Desarmar', Icons.layers_outlined, () => _setExploded(_tT < 0.5)),
            if (widget.onExpand != null) ...[
              const SizedBox(width: 6),
              _smallButton('Ampliar', Icons.open_in_full, widget.onExpand!),
            ],
          ],
        ),
      );

  Widget _smallButton(String label, IconData icon, VoidCallback onTap) => Material(
        color: AppTheme.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: Colors.white),
                const SizedBox(width: 4),
                Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );

  Widget _controls() {
    final exploded = _tT >= 0.5;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: const BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppTheme.secondary),
                  onPressed: () => _setExploded(!exploded),
                  icon: Icon(exploded ? Icons.layers_clear_outlined : Icons.layers_outlined),
                  label: Text(exploded ? 'Armar' : 'Desarmar'),
                ),
                const SizedBox(width: 8),
                const Text('Separación', style: TextStyle(color: Colors.white70, fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: _tT.clamp(0.0, 1.0),
                    activeColor: AppTheme.secondary,
                    onChanged: _setSeparation,
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Restablecer vista',
                  onPressed: _resetView,
                  icon: const Icon(Icons.center_focus_strong),
                ),
              ],
            ),
            const Text('Arrastra para girar · pellizca para acercar · rueda o deslizador para separar',
                style: TextStyle(color: Colors.white38, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final String text;
  const _Notice(this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
        child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 11)),
      );
}

/// Una banda (o su pared de "cartón"): relleno even-odd recortado al
/// cuadrado, borde y los tramos de ruta que caen en ella.
class _BandPainter extends CustomPainter {
  final Path? path; // null = cuadrado completo (base)
  final Color fill;
  final Color? stroke;
  final Path? routeOutline;
  final Map<Color, Path>? routeColored;

  _BandPainter({required this.path, required this.fill, this.stroke, this.routeOutline, this.routeColored});

  @override
  void paint(Canvas canvas, Size size) {
    final square = RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, _s, _s), const Radius.circular(6));
    canvas.save();
    canvas.clipRRect(square);
    final p = path;
    if (p == null) {
      canvas.drawRRect(square, Paint()..color = fill);
    } else {
      canvas.drawPath(p, Paint()..color = fill);
      if (stroke != null) {
        canvas.drawPath(
          p,
          Paint()
            ..color = stroke!
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.9,
        );
      }
    }
    if (routeOutline != null) {
      canvas.drawPath(
        routeOutline!,
        Paint()
          ..color = const Color(0xFF0B1022).withValues(alpha: 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    routeColored?.forEach((color, path) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    });
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      !identical(old.path, path) ||
      old.fill != fill ||
      old.stroke != stroke ||
      !identical(old.routeOutline, routeOutline) ||
      !identical(old.routeColored, routeColored);
}

class _ProfilePainter extends CustomPainter {
  final List<double> cum, heights;
  final List<(String, int)> marks;
  final int? scrub;

  _ProfilePainter({required this.cum, required this.heights, required this.marks, this.scrub});

  @override
  void paint(Canvas canvas, Size size) {
    final n = math.min(cum.length, heights.length);
    if (n < 2) return;
    final total = cum[n - 1] <= 0 ? 1.0 : cum[n - 1];
    var lo = heights[0], hi = heights[0];
    for (var i = 1; i < n; i++) {
      lo = math.min(lo, heights[i]);
      hi = math.max(hi, heights[i]);
    }
    final range = math.max(5.0, hi - lo);
    final top = 6.0, bottom = size.height - 2;
    Offset pt(int i) => Offset(
          cum[i] / total * size.width,
          bottom - (heights[i] - lo) / range * (bottom - top),
        );
    final line = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < n; i++) {
      line.lineTo(pt(i).dx, pt(i).dy);
    }
    final area = Path.from(line)
      ..lineTo(pt(n - 1).dx, size.height)
      ..lineTo(pt(0).dx, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = AppTheme.secondary.withValues(alpha: 0.18));
    canvas.drawPath(
      line,
      Paint()
        ..color = Colors.white70
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    for (final (letter, i) in marks) {
      if (i >= n) continue;
      final p = pt(i);
      canvas.drawCircle(p, 3, Paint()..color = Colors.white);
      final tp = TextPainter(
        text: TextSpan(text: letter, style: const TextStyle(color: Colors.white70, fontSize: 8, fontWeight: FontWeight.w800)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((p.dx - tp.width / 2).clamp(0, size.width - tp.width), math.max(0, p.dy - 12)));
    }
    final s = scrub;
    if (s != null && s < n) {
      final p = pt(s);
      canvas.drawLine(Offset(p.dx, 0), Offset(p.dx, size.height), Paint()..color = AppTheme.secondary..strokeWidth = 1.2);
      canvas.drawCircle(p, 3.5, Paint()..color = AppTheme.secondary);
    }
  }

  @override
  bool shouldRepaint(_ProfilePainter old) =>
      !identical(old.cum, cum) || !identical(old.heights, heights) || old.scrub != scrub || old.marks.length != marks.length;
}
