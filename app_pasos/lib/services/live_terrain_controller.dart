import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import 'package:app_pasos/utils/contour_bands.dart';
import 'package:app_pasos/utils/terrain_3d.dart';
import 'package:app_pasos/widgets/route_3d_painter.dart';

typedef TerrainLoaderFn = Future<Terrain3D> Function(List<LatLng> route, {required bool withTexture});

/// Terreno + escena 3D del tracking en vivo, compartidos por las vistas
/// "3D" y "Seguir".
///
/// - Carga el terreno con un recuadro holgado (padding 0,6, ≥ 1500 m) y lo
///   recarga solo si el último punto sale del 80 % interior.
/// - Reconstruye `Scene3D` solo si cambió la firma de la ruta (largo + último
///   punto; el largo puede bajar porque `locations` se adelgaza) y como
///   máximo cada [throttle].
/// - Las curvas de nivel se calculan una vez por terreno.
///
/// No toca el GPS ni la subida de puntos: es solo presentación.
class LiveTerrainController extends ChangeNotifier {
  final Duration throttle;
  final DateTime Function() _now;
  final TerrainLoaderFn _loader;

  LiveTerrainController({
    bool withTexture = true,
    this.throttle = const Duration(seconds: 2),
    DateTime Function()? now,
    TerrainLoaderFn? loader,
  })  : _withTexture = withTexture,
        _now = now ?? DateTime.now,
        _loader = loader ?? _defaultLoader;

  static Future<Terrain3D> _defaultLoader(List<LatLng> route, {required bool withTexture}) =>
      TerrainLoader.load(route, withTexture: withTexture, padding: 0.6, minSpanMeters: 1500);

  Terrain3D? _terrain;
  Scene3D? _scene;
  ContourBands? _bands;
  bool _loading = false;
  String? _error;
  bool _disposed = false;
  bool _withTexture;

  List<LatLng> _pts = const [];
  List<double?> _alts = const [];
  List<DateTime?> _times = const [];
  (int, double, double)? _builtSig;
  DateTime? _lastBuild;
  Timer? _pending;

  /// Cuántas veces se cargó el terreno (para tests y diagnóstico).
  int loadCount = 0;

  Terrain3D? get terrain => _terrain;
  Scene3D? get scene => _scene;
  /// Curvas de nivel (vista por capas): se calculan al pedirlas, una vez
  /// por terreno.
  ContourBands? get bands {
    final t = _terrain;
    if (t == null) return null;
    final scene = _scene;
    return _bands ??= t.realElevation
        ? ContourBands.fromGrid(t.heights, t.n)
        : (scene == null ? null : ContourBands.flat(base: scene.minAltitude));
  }
  bool get loading => _loading;
  String? get error => _error;

  /// Menos de 2 puntos: todavía no hay nada que dibujar.
  bool get waiting => _pts.length < 2;

  bool get withTexture => _withTexture;

  /// `true` para "3D" (satélite); `false` si solo se usa "Capas". Pasar a
  /// `true` con un terreno sin textura fuerza la recarga en el próximo
  /// [update].
  set withTexture(bool v) {
    if (v == _withTexture) return;
    _withTexture = v;
    final t = _terrain;
    if (v && t != null && t.realElevation && t.texture == null) _needsReload = true;
  }

  bool _needsReload = false;

  /// Reintenta tras un error (botón de la vista).
  void retry() {
    _error = null;
    _needsReload = true;
    update(_pts, _alts, times: _times);
  }

  void update(List<LatLng> pts, List<double?> alts, {List<DateTime?> times = const []}) {
    if (_disposed) return;
    _pts = pts;
    _alts = alts;
    _times = times;
    if (pts.length < 2) return;
    if (_loading) return; // al terminar la carga se arma con lo último
    final t = _terrain;
    if (t == null || _needsReload || !_insideInner(t.bounds, pts.last)) {
      if (_error != null && t == null) return; // esperar a "Reintentar"
      _reload();
      return;
    }
    _maybeRebuild();
  }

  static bool _insideInner(TerrainBounds b, LatLng p) {
    final mx = (b.east - b.west) * 0.1, my = (b.north - b.south) * 0.1;
    return p.longitude >= b.west + mx &&
        p.longitude <= b.east - mx &&
        p.latitude >= b.south + my &&
        p.latitude <= b.north - my;
  }

  Future<void> _reload() async {
    _loading = true;
    _needsReload = false;
    _error = null;
    notifyListeners();
    try {
      final terrain = await _loader(List.of(_pts), withTexture: _withTexture);
      loadCount++;
      if (_disposed) {
        terrain.dispose();
        return;
      }
      final old = _terrain;
      _terrain = terrain;
      _bands = null;
      _loading = false;
      _build();
      old?.dispose();
    } catch (_) {
      if (_disposed) return;
      _loading = false;
      _error = 'No se pudo preparar el terreno 3D.';
      notifyListeners();
    }
  }

  (int, double, double) get _sig => (_pts.length, _pts.last.latitude, _pts.last.longitude);

  void _maybeRebuild() {
    if (_sig == _builtSig) return;
    final last = _lastBuild;
    final now = _now();
    if (last == null || now.difference(last) >= throttle) {
      _pending?.cancel();
      _pending = null;
      _build();
    } else {
      _pending ??= Timer(throttle - now.difference(last), () {
        _pending = null;
        if (!_disposed && !_loading) _maybeRebuild();
      });
    }
  }

  void _build() {
    final t = _terrain;
    if (t == null || _pts.length < 2) return;
    final scene = Scene3D.build(t, _pts, gpsAltitudes: _alts, times: _times.length == _pts.length ? _times : null);
    _scene = scene;
    _builtSig = _sig;
    _lastBuild = _now();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pending?.cancel();
    _terrain?.dispose();
    super.dispose();
  }
}
