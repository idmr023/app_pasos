import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/models/live_route_snapshot.dart';
import 'package:app_pasos/utils/run_analysis.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

/// Terreno real en 3D con la cámara detrás del corredor, siguiéndolo en vivo.
///
/// La cámara se suaviza con un `Ticker` que corre **solo mientras converge**
/// (batería del corredor). Arrastrar o pellizcar apaga el seguimiento y
/// aparece "Seguir". Con la carrera terminada abre en la vista general.
class LiveFollow3DView extends StatefulWidget {
  final Scene3D scene;
  final LiveRouteSnapshot snapshot;

  /// Mapa embebido del corredor: sin chips, con "Ampliar".
  final bool compact;
  final VoidCallback? onExpand;

  const LiveFollow3DView({super.key, required this.scene, required this.snapshot, this.compact = false, this.onExpand});

  @override
  State<LiveFollow3DView> createState() => _LiveFollow3DViewState();
}

class _LiveFollow3DViewState extends State<LiveFollow3DView> with TickerProviderStateMixin {
  static const _centerYFactor = 0.54;
  static const _attribution = 'Relieve: AWS Terrain Tiles · Imágenes © Esri';

  late Camera3D _cam;
  Camera3D _camAtGestureStart = const Camera3D();
  late bool _following;
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  late final AnimationController _pulse;

  double get _exaggeration => widget.scene.autoExaggeration;

  Camera3D get _target => chaseCamera(widget.scene, 1.0, exaggeration: _exaggeration, zoom: 2.2, pitch: 1.05);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
    _following = widget.snapshot.isLive;
    _cam = _following ? _target : const Camera3D();
    if (widget.snapshot.isLive) _pulse.repeat();
  }

  @override
  void didUpdateWidget(LiveFollow3DView old) {
    super.didUpdateWidget(old);
    if (!identical(old.scene, widget.scene) && _following) _animate();
    if (old.snapshot.isLive != widget.snapshot.isLive) {
      if (widget.snapshot.isLive) {
        _pulse.repeat();
      } else {
        _pulse.stop();
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _animate() {
    if (_ticker.isActive) return;
    _lastTick = Duration.zero;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (dt <= 0) return;
    final want = _target;
    final step = math.min(dt, 0.1);
    final a = 1 - math.exp(-step * 4); // punto de mira
    final b = 1 - math.exp(-step * 2); // giro, más lento para no marear
    final moved = Camera3D.lerp(_cam, want, b);
    var next = moved.copyWith(
      tx: _cam.tx + (want.tx - _cam.tx) * a,
      ty: _cam.ty + (want.ty - _cam.ty) * a,
      tz: _cam.tz + (want.tz - _cam.tz) * a,
    );
    var yawDiff = (want.yaw - next.yaw) % (2 * math.pi);
    if (yawDiff > math.pi) yawDiff -= 2 * math.pi;
    final done = (want.tx - next.tx).abs() < 1e-4 &&
        (want.ty - next.ty).abs() < 1e-4 &&
        (want.tz - next.tz).abs() < 1e-4 &&
        yawDiff.abs() < 1e-3 &&
        (want.pitch - next.pitch).abs() < 1e-3 &&
        (want.zoom - next.zoom).abs() < 1e-3;
    if (done) {
      next = want;
      _ticker.stop();
    }
    setState(() => _cam = next);
  }

  void _onScaleStart(ScaleStartDetails d) {
    _camAtGestureStart = _cam;
    _ticker.stop();
    if (_following) setState(() => _following = false);
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    setState(() {
      if (d.pointerCount >= 2) {
        _cam = _cam.copyWith(
          zoom: (_camAtGestureStart.zoom * d.scale).clamp(0.6, 3.5),
          yaw: _camAtGestureStart.yaw + d.rotation,
        );
      } else {
        _cam = _cam.copyWith(
          yaw: _cam.yaw - d.focalPointDelta.dx * 0.008,
          pitch: (_cam.pitch - d.focalPointDelta.dy * 0.005).clamp(0.15, 1.35),
        );
      }
    });
  }

  void _follow() {
    setState(() => _following = true);
    _animate();
  }

  @override
  Widget build(BuildContext context) {
    final scene = widget.scene;
    final snap = widget.snapshot;
    final live = snap.isLive;
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      return Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('follow3d-viewport'),
              behavior: HitTestBehavior.opaque,
              onScaleStart: _onScaleStart,
              onScaleUpdate: _onScaleUpdate,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: Route3DPainter(
                    scene: scene,
                    camera: _cam,
                    exaggeration: _exaggeration,
                    progress: 1,
                    satellite: scene.terrain.texture != null,
                    showLabels: !widget.compact,
                    showFinish: !live,
                    centerYFactor: _centerYFactor,
                  ),
                ),
              ),
            ),
          ),
          if (live) _nowPin(size, snap) ?? const SizedBox.shrink(),
          if (!widget.compact)
            Positioned(
              top: 6,
              left: 12,
              right: 12,
              child: IgnorePointer(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _chip(Icons.straighten, '${snap.distanceKm.toStringAsFixed(2)} km'),
                    _chip(Icons.timer_outlined, formatRunDuration(snap.elapsed)),
                    _chip(Icons.speed, snap.paceMinPerKm > 0 ? '${formatPace(snap.paceMinPerKm)} /km' : '-- /km'),
                    _chip(Icons.trending_up, '+${scene.gain.round()} m'),
                  ],
                ),
              ),
            ),
          if (!scene.terrain.realElevation && !widget.compact)
            const Positioned(
              top: 52,
              left: 24,
              right: 24,
              child: IgnorePointer(
                child: Center(
                  child: _Notice('Sin conexión al mapa de relieve: el desnivel se muestra con la altitud del GPS.'),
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
          Positioned(
            right: 8,
            top: widget.compact ? 6 : null,
            bottom: widget.compact ? null : 22,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (live && !_following) _smallButton('Seguir', Icons.my_location, _follow),
                if (widget.compact && widget.onExpand != null) ...[
                  const SizedBox(width: 6),
                  _smallButton('Ampliar', Icons.open_in_full, widget.onExpand!),
                ],
              ],
            ),
          ),
        ],
      );
    });
  }

  /// Pin "Tú"/"Ahora" proyectado con los mismos números que el painter.
  Widget? _nowPin(Size size, LiveRouteSnapshot snap) {
    final s = widget.scene;
    final last = s.rx.length - 1;
    if (last < 0 || size.isEmpty) return null;
    final p = project3D(
      s.rx[last],
      s.ry[last],
      s.rh[last] * s.metersToUnit * _exaggeration,
      cam: _cam,
      cx: size.width / 2,
      cy: size.height * _centerYFactor,
      scale: math.min(size.width, size.height) * 0.40 * _cam.zoom,
    );
    if (3.6 + p.$3 <= 0.05) return null; // detrás de la cámara
    if (p.$1 < -40 || p.$2 < -40 || p.$1 > size.width + 40 || p.$2 > size.height + 40) return null;
    return Positioned(
      left: p.$1,
      top: p.$2,
      child: IgnorePointer(
        child: FractionalTranslation(
          translation: const Offset(-0.5, -1),
          child: Transform.translate(
            offset: const Offset(0, 5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.secondary,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 6)],
                  ),
                  child: Text(
                    snap.nowLabel,
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
                Container(width: 1.5, height: 10, color: Colors.white70),
                SizedBox(
                  width: 10,
                  height: 10,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      AnimatedBuilder(
                        animation: _pulse,
                        builder: (_, _) {
                          final v = _pulse.value;
                          return OverflowBox(
                            maxWidth: 44,
                            maxHeight: 44,
                            child: Container(
                              width: 10 + 30 * v,
                              height: 10 + 30 * v,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: AppTheme.secondary.withValues(alpha: 1 - v), width: 2),
                              ),
                            ),
                          );
                        },
                      ),
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: AppTheme.secondary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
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

  Widget _chip(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppTheme.secondary),
            const SizedBox(width: 4),
            Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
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
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: Colors.white),
                const SizedBox(width: 4),
                Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );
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
