import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:app_pasos/config/api.dart';
import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/services/route_3d_export.dart';
import 'package:app_pasos/utils/contour_bands.dart';
import 'package:app_pasos/utils/run_analysis.dart';
import 'package:app_pasos/utils/terrain_3d.dart';
import 'package:app_pasos/widgets/exploded_route_view.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

/// Vista inicial de [Route3DScreen]: terreno 3D (vuelo) o capas.
enum Route3DViewMode { terrain, layers }

/// Recorrido en 3D sobre el terreno real: girar (arrastrar), acercar
/// (pellizcar), vuelo animado sobre la ruta, exageración del relieve, estilo
/// satélite / relieve, y exportar como **historia 9:16** o **sticker**
/// transparente para compartir o guardar en la galería.
///
/// La usan "Mis carreras" (RunDetailScreen), el resumen del corredor al
/// terminar y el espectador cuando la carrera ya finalizó.
class Route3DScreen extends StatefulWidget {
  final List<LatLng> points;

  /// Altitud del GPS por punto (opcional): respaldo si no hay relieve real.
  final List<double?>? altitudes;
  final Route3DStats stats;

  /// Código de la carrera: habilita "Video para Reels/TikTok" (lo graba el
  /// visor web /track/CODE#video con MediaRecorder).
  final String? roomCode;

  /// Con [Route3DViewMode.layers] abre directo en la vista por capas.
  final Route3DViewMode initialMode;

  const Route3DScreen({
    super.key,
    required this.points,
    this.altitudes,
    required this.stats,
    this.roomCode,
    this.initialMode = Route3DViewMode.terrain,
  });

  /// Atajo desde un [RunAnalysis] de "Mis carreras".
  factory Route3DScreen.fromRun(
    RunAnalysis run, {
    required String title,
    DateTime? date,
    String? roomCode,
    Route3DViewMode initialMode = Route3DViewMode.terrain,
  }) =>
      Route3DScreen(
        points: run.points.map((p) => p.latLng).toList(),
        altitudes: run.points.map((p) => p.altitude).toList(),
        stats: Route3DStats(title: title, date: date, distanceKm: run.distanceKm, duration: run.duration),
        roomCode: roomCode,
        initialMode: initialMode,
      );

  @override
  State<Route3DScreen> createState() => _Route3DScreenState();
}

class _Route3DScreenState extends State<Route3DScreen> with SingleTickerProviderStateMixin {
  Terrain3D? _terrain;
  Scene3D? _scene;
  String? _error;

  Camera3D _cam = const Camera3D();
  Camera3D _camAtGestureStart = const Camera3D();
  double _exaggeration = 2;
  bool _satellite = true;
  bool _autoRotate = false;
  bool _busy = false;

  // Vista por capas: bandas de curvas de nivel calculadas una sola vez.
  late bool _layers = widget.initialMode == Route3DViewMode.layers;
  ContourBands? _bands;

  // Vuelo animado: la ruta se dibuja de 0 a 1 y la cámara va detrás del
  // corredor (chaseCamera); al llegar a la meta se aleja a la vista general.
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  double _progress = 1;
  bool _flying = false;
  static const _flightSeconds = 12.0;
  static const _settleSeconds = 1.8;
  double? _settle; // 0–1 mientras la cámara vuelve a la vista general
  Camera3D _settleFrom = const Camera3D();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    if (!_layers) _ticker.start();
    _load();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _terrain?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.points.length < 2) {
      setState(() => _error = 'El recorrido tiene muy pocos puntos para verlo en 3D.');
      return;
    }
    setState(() => _error = null);
    try {
      final terrain = await TerrainLoader.load(widget.points);
      if (!mounted) {
        terrain.dispose();
        return;
      }
      final scene = Scene3D.build(terrain, widget.points, gpsAltitudes: widget.altitudes);
      setState(() {
        _terrain = terrain;
        _scene = scene;
        _exaggeration = double.parse(scene.autoExaggeration.toStringAsFixed(1));
        _satellite = terrain.texture != null;
      });
      // Primera impresión: vuelo sobre la ruta (en capas se desarma sola).
      if (!_layers) _startFlight();
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo preparar la vista 3D.');
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (_scene == null || dt <= 0 || dt > 0.5) return;
    var changed = false;
    if (_flying) {
      _progress = math.min(1, _progress + dt / _flightSeconds);
      final want = chaseCamera(_scene!, _progress, exaggeration: _exaggeration);
      // Suavizado: el punto de mira sigue rápido al corredor, el giro va más
      // lento para no marear en las curvas.
      final a = 1 - math.exp(-dt * 6);
      final b = 1 - math.exp(-dt * 2.5);
      final moved = Camera3D.lerp(_cam, want, b);
      _cam = moved.copyWith(
        tx: _cam.tx + (want.tx - _cam.tx) * a,
        ty: _cam.ty + (want.ty - _cam.ty) * a,
        tz: _cam.tz + (want.tz - _cam.tz) * a,
      );
      if (_progress >= 1) {
        _flying = false;
        _settle = 0;
        _settleFrom = _cam;
      }
      changed = true;
    } else if (_settle != null) {
      _settle = math.min(1, _settle! + dt / _settleSeconds);
      final t = Curves.easeInOutCubic.transform(_settle!);
      _cam = Camera3D.lerp(_settleFrom, Camera3D(yaw: _settleFrom.yaw), t);
      if (_settle! >= 1) _settle = null;
      changed = true;
    } else if (_autoRotate) {
      _cam = _cam.copyWith(yaw: _cam.yaw + dt * 0.18);
      changed = true;
    }
    if (changed) setState(() {});
  }

  void _startFlight() {
    if (_scene == null) return;
    setState(() {
      _progress = 0;
      _flying = true;
      _settle = null;
      // Arranca ya detrás del corredor, en la salida.
      _cam = chaseCamera(_scene!, 0, exaggeration: _exaggeration);
    });
  }

  ContourBands _bandsFor(Scene3D scene) => _bands ??= scene.terrain.realElevation
      ? ContourBands.fromGrid(scene.terrain.heights, scene.terrain.n)
      : ContourBands.flat(base: scene.minAltitude);

  /// Entrar a Capas detiene el vuelo, el giro y el ticker; al volver, todo
  /// sigue como antes.
  void _toggleLayers() {
    setState(() {
      _layers = !_layers;
      if (_layers) {
        _flying = false;
        _autoRotate = false;
        _settle = null;
        _progress = 1;
        _ticker.stop();
      } else {
        _lastTick = Duration.zero;
        _ticker.start();
      }
    });
  }

  // ───────────── Gestos ─────────────

  void _onScaleStart(ScaleStartDetails d) {
    _camAtGestureStart = _cam;
    if (_autoRotate || _flying || _settle != null) {
      setState(() {
        _autoRotate = false;
        _flying = false;
        _settle = null;
        _progress = 1;
      });
    }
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

  void _resetCamera() {
    setState(() {
      _cam = const Camera3D();
      _progress = 1;
      _flying = false;
      _settle = null;
    });
  }

  // ───────────── Exportar ─────────────

  Future<void> _export(Route3DExport kind, {required bool save}) async {
    final scene = _scene;
    if (scene == null || _busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await renderRoute3DImage(
        scene: scene,
        camera: _cam,
        exaggeration: _exaggeration,
        satellite: _satellite,
        stats: widget.stats,
        kind: kind,
      );
      final name = 'recorrido3d_${kind.name}_${DateTime.now().millisecondsSinceEpoch}.png';
      if (save && !kIsWeb) {
        if (!await Gal.hasAccess(toAlbum: true)) {
          await Gal.requestAccess(toAlbum: true);
        }
        await Gal.putImageBytes(bytes, album: 'App Pasos', name: name.replaceAll('.png', ''));
        HapticFeedback.mediumImpact();
        _snack(kind == Route3DExport.story ? 'Historia guardada en tu galería 📸' : 'Sticker guardado en tu galería ✨');
      } else {
        // En web no hay galería: compartir descarga el archivo.
        await Share.shareXFiles(
          [XFile.fromData(bytes, mimeType: 'image/png', name: name)],
          text: '${widget.stats.title} · ${widget.stats.distanceKm.toStringAsFixed(2)} km en 3D con App Pasos 🏃‍♀️⛰️',
        );
      }
    } catch (e) {
      _snack(save ? 'No se pudo guardar (permite el acceso a la galería)' : 'No se pudo compartir: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openShareSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Compartir recorrido 3D',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
              const SizedBox(height: 4),
              const Text('Se usa el ángulo que ves ahora en pantalla.',
                  style: TextStyle(color: Colors.white60, fontSize: 12)),
              const SizedBox(height: 12),
              _ShareOption(
                icon: Icons.amp_stories_outlined,
                title: 'Historia 9:16',
                subtitle: 'Fondo, métricas y perfil de elevación. Para Instagram, WhatsApp o TikTok.',
                onShare: () {
                  Navigator.pop(ctx);
                  _export(Route3DExport.story, save: false);
                },
                onSave: kIsWeb
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _export(Route3DExport.story, save: true);
                      },
              ),
              const SizedBox(height: 8),
              _ShareOption(
                icon: Icons.auto_awesome_outlined,
                title: 'Sticker transparente',
                subtitle: 'Solo la maqueta y tus métricas: pégalo sobre tu foto en la historia.',
                onShare: () {
                  Navigator.pop(ctx);
                  _export(Route3DExport.sticker, save: false);
                },
                onSave: kIsWeb
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _export(Route3DExport.sticker, save: true);
                      },
              ),
              if (widget.roomCode != null) ...[
                const SizedBox(height: 8),
                _ShareOption(
                  icon: Icons.movie_creation_outlined,
                  title: 'Video para Reels / TikTok',
                  subtitle: 'Sobrevuelo 3D vertical de 11 s. Se graba en el navegador y luego lo compartes o descargas.',
                  onShare: () {
                    Navigator.pop(ctx);
                    _openVideo();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openVideo() async {
    final base = ApiConfig.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
    final uri = Uri.parse('$base/track/${widget.roomCode}#video');
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) _snack('No se pudo abrir el navegador', error: true);
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: error ? AppTheme.error : AppTheme.tertiary),
    );
  }

  // ───────────── UI ─────────────

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    return Scaffold(
      backgroundColor: const Color(0xFF0B1022),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(widget.stats.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: _layers ? 'Terreno 3D' : 'Capas',
            icon: Icon(_layers ? Icons.threed_rotation : Icons.layers_outlined),
            onPressed: scene == null ? null : _toggleLayers,
          ),
          if (!_layers)
            IconButton(
              tooltip: _satellite ? 'Ver relieve' : 'Ver satélite',
              icon: Icon(_satellite ? Icons.terrain : Icons.satellite_alt),
              onPressed: scene?.terrain.texture == null ? null : () => setState(() => _satellite = !_satellite),
            ),
          if (!_layers)
            IconButton(
              tooltip: 'Compartir o guardar',
              icon: const Icon(Icons.ios_share),
              onPressed: scene == null ? null : _openShareSheet,
            ),
        ],
      ),
      body: _error != null
          ? _message(_error!, retry: widget.points.length >= 2)
          : scene == null
              ? _loading()
              : _layers
                  ? ExplodedRouteView(scene: scene, bands: _bandsFor(scene), stats: widget.stats)
                  : Column(
                  children: [
                    Expanded(child: _viewport(scene)),
                    _controls(scene),
                  ],
                ),
    );
  }

  Widget _loading() => const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppTheme.secondary),
            SizedBox(height: 16),
            Text('Construyendo el terreno en 3D…', style: TextStyle(color: Colors.white70)),
            SizedBox(height: 4),
            Text('Relieve real + imagen satelital', style: TextStyle(color: Colors.white38, fontSize: 12)),
          ],
        ),
      );

  Widget _message(String text, {bool retry = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.view_in_ar, size: 56, color: Colors.white38),
              const SizedBox(height: 12),
              Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              if (retry) ...[
                const SizedBox(height: 16),
                ElevatedButton(onPressed: _load, child: const Text('Reintentar')),
              ],
            ],
          ),
        ),
      );

  Widget _viewport(Scene3D scene) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onDoubleTap: _resetCamera,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: Route3DPainter(
                  scene: scene,
                  camera: _cam,
                  exaggeration: _exaggeration,
                  progress: _progress,
                  satellite: _satellite,
                ),
                size: Size.infinite,
              ),
            ),
          ),
        ),
        // Métricas arriba.
        Positioned(
          top: 4,
          left: 12,
          right: 12,
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              _chip(Icons.straighten, '${widget.stats.distanceKm.toStringAsFixed(2)} km'),
              _chip(Icons.timer_outlined, formatRunDuration(widget.stats.duration)),
              if (widget.stats.paceMinPerKm > 0) _chip(Icons.speed, '${formatPace(widget.stats.paceMinPerKm)} /km'),
              _chip(Icons.trending_up, '+${scene.gain.round()} m'),
              _chip(Icons.landscape_outlined, '${scene.minAltitude.round()}–${scene.maxAltitude.round()} m'),
            ],
          ),
        ),
        if (!scene.terrain.realElevation)
          Positioned(
            top: 76,
            left: 24,
            right: 24,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Sin conexión al mapa de relieve: el desnivel se muestra con la altitud del GPS.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ),
          ),
        // Leyenda de pendientes.
        Positioned(
          left: 12,
          bottom: 8,
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (color, label) in GradeColors.legend)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 14, height: 4, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
                        const SizedBox(width: 6),
                        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 10,
          bottom: 8,
          child: Text(
            scene.terrain.realElevation ? 'Relieve: AWS Terrain Tiles\nImágenes © Esri' : '',
            textAlign: TextAlign.right,
            style: const TextStyle(color: Colors.white38, fontSize: 9),
          ),
        ),
      ],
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

  Widget _controls(Scene3D scene) {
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
                const Icon(Icons.height, color: Colors.white54, size: 18),
                const SizedBox(width: 6),
                const Text('Relieve', style: TextStyle(color: Colors.white70, fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: _exaggeration,
                    min: 1,
                    max: 5,
                    divisions: 40,
                    activeColor: AppTheme.secondary,
                    label: '×${_exaggeration.toStringAsFixed(1)}',
                    onChanged: (v) => setState(() => _exaggeration = v),
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: Text('×${_exaggeration.toStringAsFixed(1)}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _flying ? null : _startFlight,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Vuelo'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: _autoRotate ? 'Detener giro' : 'Girar solo',
                  onPressed: () => setState(() => _autoRotate = !_autoRotate),
                  icon: Icon(_autoRotate ? Icons.pause_circle_outline : Icons.threesixty),
                ),
                IconButton.filledTonal(
                  tooltip: 'Restablecer vista',
                  onPressed: _resetCamera,
                  icon: const Icon(Icons.center_focus_strong),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: AppTheme.secondary),
                    onPressed: _busy ? null : _openShareSheet,
                    icon: _busy
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.ios_share),
                    label: const Text('Compartir'),
                  ),
                ),
              ],
            ),
            const Text('Arrastra para girar · pellizca para acercar · doble toque para centrar',
                style: TextStyle(color: Colors.white38, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}

class _ShareOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onShare;
  final VoidCallback? onSave;

  const _ShareOption({required this.icon, required this.title, required this.subtitle, required this.onShare, this.onSave});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppTheme.surfaceAlt, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.secondary, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 11)),
              ],
            ),
          ),
          if (onSave != null)
            IconButton(tooltip: 'Guardar en galería', onPressed: onSave, icon: const Icon(Icons.download_rounded, color: Colors.white)),
          IconButton(tooltip: 'Compartir', onPressed: onShare, icon: const Icon(Icons.share, color: Colors.white)),
        ],
      ),
    );
  }
}
