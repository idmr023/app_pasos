import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' hide Path;

import 'package:app_pasos/utils/terrain_3d.dart';

/// Colores de la ruta según la pendiente (subidas cálidas, bajadas frías).
class GradeColors {
  static const steepUp = Color(0xFFFF3B30); // ≥ 8 %
  static const up = Color(0xFFFF9500); // 4–8 %
  static const softUp = Color(0xFFFFD60A); // 1,5–4 %
  static const flat = Color(0xFF4ADE80); // ±1,5 %
  static const down = Color(0xFF38BDF8); // −1,5 a −6 %
  static const steepDown = Color(0xFF818CF8); // < −6 %

  static Color of(double grade) {
    if (grade >= 0.08) return steepUp;
    if (grade >= 0.04) return up;
    if (grade >= 0.015) return softUp;
    if (grade > -0.015) return flat;
    if (grade > -0.06) return down;
    return steepDown;
  }

  static const legend = <(Color, String)>[
    (flat, 'Llano'),
    (softUp, 'Subida suave'),
    (up, 'Subida'),
    (steepUp, 'Subida fuerte'),
    (down, 'Bajada'),
  ];
}

/// Cómo se pinta la ruta. Por defecto un solo color (se lee mejor sobre el
/// satélite); ritmo y pendiente son opcionales.
enum RouteColorMode {
  uniform('Uniforme', Icons.horizontal_rule),
  pace('Ritmo', Icons.speed),
  grade('Pendiente', Icons.trending_up);

  final String label;
  final IconData icon;
  const RouteColorMode(this.label, this.icon);

  /// Siguiente modo disponible (sin tiempos no hay ritmo).
  RouteColorMode next({required bool hasPace}) {
    var m = RouteColorMode.values[(index + 1) % RouteColorMode.values.length];
    if (m == RouteColorMode.pace && !hasPace) m = RouteColorMode.grade;
    return m;
  }
}

/// Color de la ruta en modo uniforme (naranja de la app).
const routeUniformColor = Color(0xFFFF6B35);

/// Colores por ritmo: rápido (verde) → lento (rojo), relativos a la propia
/// carrera (percentiles 10–90 %), así siempre se ven los cambios.
class PaceColors {
  static const stops = <Color>[Color(0xFF22C55E), Color(0xFFA3E635), Color(0xFFFACC15), Color(0xFFF97316), Color(0xFFEF4444)];

  /// [t] 0 = lo más rápido de la carrera, 1 = lo más lento.
  static Color of(double t) {
    final x = t.clamp(0.0, 1.0) * (stops.length - 1);
    final i = x.floor().clamp(0, stops.length - 2);
    return Color.lerp(stops[i], stops[i + 1], x - i)!;
  }
}

/// Ritmo (min/km) de cada punto en una ventana de ±[window] m. null si no hay
/// tiempos suficientes. Puro, testeable.
List<double>? pacesAlong(List<double> cumMeters, List<DateTime?> times, {double window = 120}) {
  final n = cumMeters.length;
  if (times.length != n || n < 2) return null;
  final known = times.where((t) => t != null).length;
  if (known < n * 0.8) return null;
  final out = List<double>.filled(n, double.nan);
  var a = 0, b = 0;
  for (var i = 0; i < n; i++) {
    while (a < i && cumMeters[i] - cumMeters[a] > window) {
      a++;
    }
    if (b < i) b = i;
    while (b < n - 1 && cumMeters[b] - cumMeters[i] < window) {
      b++;
    }
    var lo = a, hi = b;
    while (lo < i && times[lo] == null) {
      lo++;
    }
    while (hi > i && times[hi] == null) {
      hi--;
    }
    final d = cumMeters[hi] - cumMeters[lo];
    final ta = times[lo], tb = times[hi];
    if (d < 20 || ta == null || tb == null) continue;
    final sec = tb.difference(ta).inMilliseconds / 1000;
    if (sec <= 0) continue;
    out[i] = sec / 60 / (d / 1000);
  }
  // Huecos: el vecino conocido más cercano.
  final first = out.indexWhere((v) => !v.isNaN);
  if (first < 0) return null;
  var last = out[first];
  for (var i = 0; i < n; i++) {
    if (out[i].isNaN) {
      out[i] = last;
    } else {
      last = out[i];
    }
  }
  return out;
}

/// Percentil (0–1) de una lista (sin modificarla).
double _percentile(List<double> v, double q) {
  final s = List<double>.from(v)..sort();
  return s[((s.length - 1) * q).round()];
}

/// Pendiente de cada punto mirando ~[window] m hacia adelante (suaviza el
/// ruido del GPS/relieve). Puro, testeable.
List<double> gradesAlong(List<double> cumMeters, List<double> heights, {double window = 60}) {
  final n = heights.length;
  final out = List<double>.filled(n, 0);
  var j = 0;
  for (var i = 0; i < n; i++) {
    if (j < i) j = i;
    while (j < n - 1 && cumMeters[j] - cumMeters[i] < window) {
      j++;
    }
    final d = cumMeters[j] - cumMeters[i];
    out[i] = d > 5 ? (heights[j] - heights[i]) / d : (i > 0 ? out[i - 1] : 0);
  }
  return out;
}

/// Desnivel positivo acumulado con umbral (ignora oscilaciones < [threshold] m).
double elevationGain(List<double> heights, {double threshold = 3}) {
  if (heights.length < 2) return 0;
  var gain = 0.0;
  var ref = heights.first;
  for (final h in heights.skip(1)) {
    if (h - ref >= threshold) {
      gain += h - ref;
      ref = h;
    } else if (ref - h >= threshold) {
      ref = h;
    }
  }
  return gain;
}

/// Todo lo que no cambia al girar la cámara: malla, ruta y alturas en
/// coordenadas normalizadas (el recuadro va de −1 a 1).
class Scene3D {
  final Terrain3D terrain;
  final int n;

  /// Vértices de la malla (normalizados) y coordenadas de textura (px).
  final Float32List gx, gy, gh; // gh en metros sobre la base
  final Float32List uv;

  /// Ruta: x, y normalizados, altura (m sobre la base), km acumulados.
  final Float32List rx, ry, rh;
  final List<double> routeCumMeters;
  final List<Color> routeColors; // por pendiente
  /// Por ritmo (null si la ruta no trae tiempos).
  final List<Color>? routePaceColors;

  /// Ritmo rápido y lento de la escala (min/km, percentiles 10 y 90).
  final (double, double)? paceRange;
  final List<double> routeHeightsAbs; // m sobre el nivel del mar

  final double metersToUnit; // 1 m → unidades normalizadas
  final double relief; // m (máx − mín)
  final double baseHeight; // m (nivel de la base de la maqueta)
  final double minAltitude, maxAltitude, gain;

  Scene3D._({
    required this.terrain,
    required this.n,
    required this.gx,
    required this.gy,
    required this.gh,
    required this.uv,
    required this.rx,
    required this.ry,
    required this.rh,
    required this.routeCumMeters,
    required this.routeColors,
    this.routePaceColors,
    this.paceRange,
    required this.routeHeightsAbs,
    required this.metersToUnit,
    required this.relief,
    required this.baseHeight,
    required this.minAltitude,
    required this.maxAltitude,
    required this.gain,
  });

  /// [gpsAltitudes]: altitud del GPS por punto (null si no hubo); se usa
  /// solo si no se pudo bajar el relieve real. [times]: hora de cada punto
  /// (opcional) para colorear por ritmo.
  factory Scene3D.build(Terrain3D terrain, List<LatLng> route, {List<double?>? gpsAltitudes, List<DateTime?>? times}) {
    final b = terrain.bounds;
    final n = terrain.n;
    final span = math.max(b.widthMeters, b.heightMeters);
    final m2u = 2 / span;
    final mLng = metersPerDegLng(b.centerLat);

    double toX(double lng) => (lng - b.centerLng) * mLng * m2u;
    double toY(double lat) => (lat - b.centerLat) * metersPerDegLat * m2u;

    // ── Alturas de la ruta ──
    final pts = _downsample(route, 1500, gpsAltitudes);
    final routeLatLng = pts.$1;
    final alts = pts.$2;
    final sampledTimes = times == null ? null : _downsampleTimes(route.length, 1500, times);
    final heightsAbs = <double>[];
    if (terrain.realElevation) {
      // El relieve muestreado tiene "escalones" de píxel: suavizar un poco
      // para que la pendiente no parpadee entre colores.
      heightsAbs.addAll(_smoothFill([
        for (final p in routeLatLng) terrain.heightAt(p.latitude, p.longitude),
      ], window: 3));
    } else {
      // Sin relieve: altitud del GPS suavizada (o 0 si tampoco hay).
      final raw = alts.map((a) => a ?? double.nan).toList();
      heightsAbs.addAll(_smoothFill(raw));
    }

    final cum = <double>[0];
    for (var i = 1; i < routeLatLng.length; i++) {
      cum.add(cum.last + const Distance().as(LengthUnit.Meter, routeLatLng[i - 1], routeLatLng[i]));
    }
    final grades = gradesAlong(cum, heightsAbs);
    final paces = sampledTimes == null ? null : pacesAlong(cum, sampledTimes);
    List<Color>? paceColors;
    (double, double)? paceRange;
    if (paces != null) {
      final fast = _percentile(paces, 0.1), slow = _percentile(paces, 0.9);
      final spread = math.max(0.05, slow - fast);
      paceColors = [for (final p in paces) PaceColors.of((p - fast) / spread)];
      paceRange = (fast, slow);
    }

    final tMin = terrain.realElevation ? terrain.minHeight : (heightsAbs.isEmpty ? 0.0 : heightsAbs.reduce(math.min));
    final tMax = terrain.realElevation ? terrain.maxHeight : (heightsAbs.isEmpty ? 0.0 : heightsAbs.reduce(math.max));
    final base = tMin - math.max(5.0, (tMax - tMin) * 0.05);

    // ── Malla ──
    final gx = Float32List(n * n), gy = Float32List(n * n), gh = Float32List(n * n);
    final uv = Float32List(n * n * 2);
    final tex = terrain.texture;
    final tw = tex?.width.toDouble() ?? 1, th = tex?.height.toDouble() ?? 1;
    for (var i = 0; i < n; i++) {
      final lat = b.north - (b.north - b.south) * i / (n - 1);
      final v = mercatorV(lat, b);
      for (var j = 0; j < n; j++) {
        final lng = b.west + (b.east - b.west) * j / (n - 1);
        final k = i * n + j;
        gx[k] = toX(lng);
        gy[k] = toY(lat);
        gh[k] = terrain.realElevation ? terrain.heights[k] - base : (tMin - base);
        uv[k * 2] = (j / (n - 1)) * tw;
        uv[k * 2 + 1] = v * th;
      }
    }

    final rx = Float32List(routeLatLng.length), ry = Float32List(routeLatLng.length), rh = Float32List(routeLatLng.length);
    for (var i = 0; i < routeLatLng.length; i++) {
      rx[i] = toX(routeLatLng[i].longitude);
      ry[i] = toY(routeLatLng[i].latitude);
      rh[i] = heightsAbs[i] - base;
    }

    return Scene3D._(
      terrain: terrain,
      n: n,
      gx: gx,
      gy: gy,
      gh: gh,
      uv: uv,
      rx: rx,
      ry: ry,
      rh: rh,
      routeCumMeters: cum,
      routeColors: grades.map(GradeColors.of).toList(),
      routePaceColors: paceColors,
      paceRange: paceRange,
      routeHeightsAbs: heightsAbs,
      metersToUnit: m2u,
      relief: math.max(1, tMax - tMin),
      baseHeight: base,
      minAltitude: heightsAbs.isEmpty ? 0 : heightsAbs.reduce(math.min),
      maxAltitude: heightsAbs.isEmpty ? 0 : heightsAbs.reduce(math.max),
      gain: elevationGain(heightsAbs),
    );
  }

  /// Exageración vertical para que el relieve se note sin deformar: en una
  /// ciudad llana (Lima) sube hasta ×4; en montaña queda cerca de ×1,3.
  double get autoExaggeration {
    final reliefUnits = relief * metersToUnit;
    return (0.28 / reliefUnits).clamp(1.3, 4.0);
  }

  double get distanceMeters => routeCumMeters.isEmpty ? 0 : routeCumMeters.last;

  static (List<LatLng>, List<double?>) _downsample(List<LatLng> pts, int max, List<double?>? alts) {
    if (pts.length <= max) return (pts, List<double?>.generate(pts.length, (i) => alts != null && i < alts.length ? alts[i] : null));
    final step = pts.length / max;
    final out = <LatLng>[];
    final outAlt = <double?>[];
    for (var k = 0; k < max; k++) {
      final i = (k * step).floor();
      out.add(pts[i]);
      outAlt.add(alts != null && i < alts.length ? alts[i] : null);
    }
    out.add(pts.last);
    outAlt.add(alts != null && alts.isNotEmpty ? alts.last : null);
    return (out, outAlt);
  }

  /// Los mismos índices que [_downsample] para la lista de tiempos.
  static List<DateTime?> _downsampleTimes(int count, int max, List<DateTime?> times) {
    DateTime? at(int i) => i < times.length ? times[i] : null;
    if (count <= max) return List<DateTime?>.generate(count, at);
    final step = count / max;
    return [for (var k = 0; k < max; k++) at((k * step).floor()), at(count - 1)];
  }

  /// Colores de la ruta para [mode] (null = uniforme).
  List<Color>? colorsFor(RouteColorMode mode) => switch (mode) {
        RouteColorMode.uniform => null,
        RouteColorMode.grade => routeColors,
        RouteColorMode.pace => routePaceColors ?? routeColors,
      };

  /// Rellena huecos (NaN) por interpolación y suaviza con media móvil.
  static List<double> _smoothFill(List<double> raw, {int window = 5}) {
    if (raw.isEmpty) return raw;
    final known = <int>[for (var i = 0; i < raw.length; i++) if (!raw[i].isNaN) i];
    if (known.isEmpty) return List.filled(raw.length, 0);
    final filled = List<double>.from(raw);
    for (var i = 0; i < raw.length; i++) {
      if (!filled[i].isNaN) continue;
      final prev = known.lastWhere((k) => k < i, orElse: () => -1);
      final next = known.firstWhere((k) => k > i, orElse: () => -1);
      if (prev < 0) {
        filled[i] = raw[next];
      } else if (next < 0) {
        filled[i] = raw[prev];
      } else {
        final t = (i - prev) / (next - prev);
        filled[i] = raw[prev] * (1 - t) + raw[next] * t;
      }
    }
    final w = window;
    return List.generate(filled.length, (i) {
      var s = 0.0, c = 0;
      for (var k = math.max(0, i - w); k <= math.min(filled.length - 1, i + w); k++) {
        s += filled[k];
        c++;
      }
      return s / c;
    });
  }
}

/// Cámara orbital: [yaw] gira alrededor del eje vertical, [pitch] inclina
/// (0 = vista cenital, ~1,2 rad = casi al ras), [zoom] escala.
class Camera3D {
  final double yaw, pitch, zoom;

  /// Punto al que mira la cámara, en unidades de la maqueta (0,0,0 = centro).
  /// En el vuelo es la posición del corredor.
  final double tx, ty, tz;

  const Camera3D({this.yaw = -0.5, this.pitch = 0.95, this.zoom = 1.1, this.tx = 0, this.ty = 0, this.tz = 0});

  Camera3D copyWith({double? yaw, double? pitch, double? zoom, double? tx, double? ty, double? tz}) => Camera3D(
        yaw: yaw ?? this.yaw,
        pitch: pitch ?? this.pitch,
        zoom: zoom ?? this.zoom,
        tx: tx ?? this.tx,
        ty: ty ?? this.ty,
        tz: tz ?? this.tz,
      );

  /// Interpolación (el yaw por el camino más corto, sin dar vueltas).
  static Camera3D lerp(Camera3D a, Camera3D b, double t) {
    double l(double x, double y) => x + (y - x) * t;
    var dy = (b.yaw - a.yaw) % (2 * math.pi);
    if (dy > math.pi) dy -= 2 * math.pi;
    if (dy < -math.pi) dy += 2 * math.pi;
    return Camera3D(
      yaw: a.yaw + dy * t,
      pitch: l(a.pitch, b.pitch),
      zoom: l(a.zoom, b.zoom),
      tx: l(a.tx, b.tx),
      ty: l(a.ty, b.ty),
      tz: l(a.tz, b.tz),
    );
  }

  bool sameAs(Camera3D o) => o.yaw == yaw && o.pitch == pitch && o.zoom == zoom && o.tx == tx && o.ty == ty && o.tz == tz;
}

/// Punto de la ruta a [meters] de la salida, interpolado entre puntos GPS
/// (en unidades de la maqueta; `h` en metros sobre la base). `index` es el
/// último punto completo antes de ese lugar.
({double x, double y, double h, int index}) routePointAt(Scene3D s, double meters) {
  final cum = s.routeCumMeters;
  final n = s.rx.length;
  if (n == 0) return (x: 0, y: 0, h: 0, index: 0);
  if (meters <= 0 || n == 1) return (x: s.rx[0], y: s.ry[0], h: s.rh[0], index: 0);
  if (meters >= cum.last) return (x: s.rx[n - 1], y: s.ry[n - 1], h: s.rh[n - 1], index: n - 1);
  var lo = 0, hi = n - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (cum[mid] <= meters) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final seg = cum[hi] - cum[lo];
  final t = seg <= 0 ? 0.0 : (meters - cum[lo]) / seg;
  double l(Float32List v) => v[lo] + (v[hi] - v[lo]) * t;
  return (x: l(s.rx), y: l(s.ry), h: l(s.rh), index: lo);
}

/// Zoom de [Camera3D] para que se vean unos [meters] de ancho alrededor del
/// punto de mira (en pantalla vertical).
double zoomForMeters(Scene3D s, double meters) => (2.5 / (meters * s.metersToUnit)).clamp(0.9, 80.0);

/// Cámara "detrás del corredor": mira al punto del recorrido en [progress]
/// (0–1, **por distancia**, no por punto GPS) con unos [viewMeters] de ancho
/// a la vista. El rumbo sale de la recta entre [backMeters] atrás y
/// [aheadMeters] adelante: una ventana larga ignora el zigzag del GPS y las
/// curvas cerradas, que antes hacían bambolear la cámara de lado a lado.
Camera3D chaseCamera(
  Scene3D s,
  double progress, {
  required double exaggeration,
  double viewMeters = 500,
  double pitch = 1.0,
  double? aheadMeters,
  double? backMeters,
}) {
  if (s.rx.length < 2) return const Camera3D();
  final total = s.distanceMeters;
  final m = progress.clamp(0.0, 1.0) * total;
  final ahead = aheadMeters ?? math.max(120.0, viewMeters * 0.6);
  final back = backMeters ?? math.max(80.0, viewMeters * 0.3);
  final here = routePointAt(s, m);
  var from = routePointAt(s, math.max(0, m - back));
  var to = routePointAt(s, math.min(total, m + ahead));
  var dx = to.x - from.x, dy = to.y - from.y;
  // Al inicio o al final la ventana se acorta: si casi no hay tramo, usa la
  // ruta completa hacia ese lado.
  if ((dx * dx + dy * dy) / (s.metersToUnit * s.metersToUnit) < 400) {
    from = routePointAt(s, math.max(0, m - back * 3));
    to = routePointAt(s, math.min(total, m + ahead * 3));
    dx = to.x - from.x;
    dy = to.y - from.y;
  }
  if (dx * dx + dy * dy < 1e-14) {
    dx = 0;
    dy = 1;
  }
  // En project3D la profundidad crece hacia (sin yaw, cos yaw): con este yaw
  // el rumbo del corredor apunta "hacia adentro" de la pantalla.
  return Camera3D(
    yaw: math.atan2(dx, dy),
    pitch: pitch,
    zoom: zoomForMeters(s, viewMeters),
    tx: here.x,
    ty: here.y,
    tz: here.h * s.metersToUnit * exaggeration,
  );
}

/// Parámetros del vuelo según el largo: más largo = un poco más de tiempo y
/// la cámara un poco más alta, para que el suelo no pase "volando".
({double seconds, double viewMeters}) flightPlanFor(double meters) => (
      seconds: (8 + meters / 1000 * 0.8).clamp(12.0, 30.0),
      viewMeters: (meters * 0.08).clamp(450.0, 2500.0),
    );

/// Un paso de la cámara que persigue a [want]: el punto de mira la sigue
/// rápido, el giro va suave y **limitado** a [maxYawRate] rad/s (nunca da
/// latigazos) y el zoom/inclinación se acomodan sin saltos.
Camera3D followCamera(Camera3D cur, Camera3D want, double dt, {double maxYawRate = 0.8}) {
  final d = dt.clamp(0.0, 0.1);
  final a = 1 - math.exp(-d * 5);
  final b = 1 - math.exp(-d * 2.2);
  var dyaw = (want.yaw - cur.yaw) % (2 * math.pi);
  if (dyaw > math.pi) dyaw -= 2 * math.pi;
  final step = (dyaw * b).clamp(-maxYawRate * d, maxYawRate * d);
  // El zoom se interpola en escala logarítmica (de 1 a 30 sin "saltar").
  final zoom = math.exp(math.log(cur.zoom) + (math.log(want.zoom) - math.log(cur.zoom)) * b);
  return Camera3D(
    yaw: cur.yaw + step,
    pitch: cur.pitch + (want.pitch - cur.pitch) * b,
    zoom: zoom,
    tx: cur.tx + (want.tx - cur.tx) * a,
    ty: cur.ty + (want.ty - cur.ty) * a,
    tz: cur.tz + (want.tz - cur.tz) * a,
  );
}

/// Diferencia entre dos cámaras (para saber si ya llegó y apagar el ticker).
bool cameraConverged(Camera3D a, Camera3D b) {
  var dy = (a.yaw - b.yaw) % (2 * math.pi);
  if (dy > math.pi) dy -= 2 * math.pi;
  final scale = 1 / math.max(1.0, b.zoom);
  return dy.abs() < 1e-3 &&
      (a.pitch - b.pitch).abs() < 1e-3 &&
      (a.zoom - b.zoom).abs() < 1e-3 * b.zoom &&
      (a.tx - b.tx).abs() < 1e-4 * scale &&
      (a.ty - b.ty).abs() < 1e-4 * scale &&
      (a.tz - b.tz).abs() < 1e-4 * scale;
}

/// Proyección perspectiva (pura, testeable). Devuelve (sx, sy, depth); a
/// mayor depth, más lejos de la cámara.
(double, double, double) project3D(
  double x,
  double y,
  double z, {
  required Camera3D cam,
  required double cx,
  required double cy,
  required double scale,
  double distance = 3.6,
}) {
  x -= cam.tx;
  y -= cam.ty;
  z -= cam.tz;
  final cs = math.cos(cam.yaw), sn = math.sin(cam.yaw);
  final x1 = x * cs - y * sn;
  final y1 = x * sn + y * cs;
  final cp = math.cos(cam.pitch), sp = math.sin(cam.pitch);
  final up = y1 * cp + z * sp;
  final depth = y1 * sp - z * cp;
  final k = distance / (distance + depth);
  return (cx + x1 * k * scale, cy - up * k * scale, depth);
}

class Route3DPainter extends CustomPainter {
  final Scene3D scene;
  final Camera3D camera;
  final double exaggeration;

  /// Fracción del recorrido dibujada (vuelo animado). 1 = completo.
  final double progress;
  final bool satellite;
  final bool showLabels;

  /// Ruta de un color (por defecto), por ritmo o por pendiente.
  final RouteColorMode colorMode;

  /// false en vivo: el último punto es "Ahora", no la meta (sin pin "Meta").
  final bool showFinish;

  /// Desplazamiento vertical del centro (para dejar sitio a textos).
  final double centerYFactor;

  Route3DPainter({
    required this.scene,
    required this.camera,
    required this.exaggeration,
    this.progress = 1,
    this.satellite = true,
    this.showLabels = true,
    this.colorMode = RouteColorMode.uniform,
    this.showFinish = true,
    this.centerYFactor = 0.54,
  });

  static final ui.Paint _meshPaint = ui.Paint()
    ..color = const Color(0xFFFFFFFF)
    ..isAntiAlias = false;

  @override
  void paint(Canvas canvas, Size size) {
    final s = scene;
    final n = s.n;
    final cx = size.width / 2, cy = size.height * centerYFactor;
    final scale = math.min(size.width, size.height) * 0.40 * camera.zoom;
    final zk = s.metersToUnit * exaggeration;

    // ── Proyección de la malla ──
    final count = n * n;
    final pos = Float32List(count * 2);
    final depth = Float32List(count);
    for (var k = 0; k < count; k++) {
      final p = project3D(s.gx[k], s.gy[k], s.gh[k] * zk, cam: camera, cx: cx, cy: cy, scale: scale);
      pos[k * 2] = p.$1;
      pos[k * 2 + 1] = p.$2;
      depth[k] = p.$3;
    }

    // ── Sombra de la maqueta ──
    final corners = [0, n - 1, count - 1, count - n];
    final shadowPath = Path();
    for (var c = 0; c < 4; c++) {
      final k = corners[c];
      final p = project3D(s.gx[k] * 1.04, s.gy[k] * 1.04, -0.09, cam: camera, cx: cx, cy: cy + 10, scale: scale);
      c == 0 ? shadowPath.moveTo(p.$1, p.$2) : shadowPath.lineTo(p.$1, p.$2);
    }
    shadowPath.close();
    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );

    // ── Paredes (bordes de la maqueta) ──
    _drawSkirts(canvas, pos, cx, cy, scale);

    // ── Terreno: triángulos ordenados de atrás hacia adelante ──
    final colors = _shadeColors(zk);
    final triCount = (n - 1) * (n - 1) * 2;
    final triDepth = Float32List(triCount);
    final tris = Uint16List(triCount * 3);
    var t = 0;
    for (var i = 0; i < n - 1; i++) {
      for (var j = 0; j < n - 1; j++) {
        final a = i * n + j, b = a + 1, c = a + n, d = c + 1;
        tris[t * 3] = a;
        tris[t * 3 + 1] = c;
        tris[t * 3 + 2] = b;
        triDepth[t] = depth[a] + depth[b] + depth[c];
        t++;
        tris[t * 3] = b;
        tris[t * 3 + 1] = c;
        tris[t * 3 + 2] = d;
        triDepth[t] = depth[b] + depth[c] + depth[d];
        t++;
      }
    }
    final order = List<int>.generate(triCount, (i) => i)..sort((p, q) => triDepth[q].compareTo(triDepth[p]));
    final indices = Uint16List(triCount * 3);
    for (var o = 0; o < triCount; o++) {
      final src = order[o] * 3;
      indices[o * 3] = tris[src];
      indices[o * 3 + 1] = tris[src + 1];
      indices[o * 3 + 2] = tris[src + 2];
    }

    final tex = satellite ? s.terrain.texture : null;
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      pos,
      textureCoordinates: tex != null ? s.uv : null,
      colors: colors,
      indices: indices,
    );
    final paint = Paint.from(_meshPaint);
    if (tex != null) {
      paint.shader = ImageShader(tex, TileMode.clamp, TileMode.clamp, Matrix4.identity().storage);
    }
    canvas.drawVertices(vertices, BlendMode.modulate, paint);
    vertices.dispose();

    _drawRoute(canvas, size, cx, cy, scale, zk);
  }

  /// Color por vértice: sombreado del relieve (luz del noroeste). Con
  /// satélite multiplica la imagen; sin satélite, tinta hipsométrica.
  Int32List _shadeColors(double zk) {
    final s = scene;
    final n = s.n;
    final out = Int32List(n * n);
    const lx = -0.55, ly = 0.55, lz = 0.63; // ~normalizado
    final step = 2 / (n - 1);
    final hMin = s.terrain.realElevation ? s.terrain.minHeight - s.baseHeight : 0.0;
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        final k = i * n + j;
        final hl = s.gh[i * n + math.max(0, j - 1)], hr = s.gh[i * n + math.min(n - 1, j + 1)];
        final hu = s.gh[math.max(0, i - 1) * n + j], hd = s.gh[math.min(n - 1, i + 1) * n + j];
        // y crece hacia el norte (fila 0): dz/dy = (hu − hd).
        final dzdx = (hr - hl) * zk / (2 * step);
        final dzdy = (hu - hd) * zk / (2 * step);
        final len = math.sqrt(dzdx * dzdx + dzdy * dzdy + 1);
        final dot = (-dzdx * lx - dzdy * ly + lz) / len;
        final shade = (0.28 + 0.72 * dot / lz).clamp(0.32, 1.0);
        Color base;
        if (satellite && s.terrain.texture != null) {
          base = Colors.white;
        } else if (s.terrain.realElevation && s.terrain.heights[k] <= 0.5) {
          base = const Color(0xFF1E5A8A); // mar
        } else {
          final tt = ((s.gh[k] - hMin) / s.relief).clamp(0.0, 1.0);
          base = _hypso(tt);
        }
        out[k] = Color.fromARGB(
          255,
          ((base.r * 255) * shade).round().clamp(0, 255),
          ((base.g * 255) * shade).round().clamp(0, 255),
          ((base.b * 255) * shade).round().clamp(0, 255),
        ).toARGB32();
      }
    }
    return out;
  }

  static const _hypsoStops = <(double, Color)>[
    (0.0, Color(0xFF1D4E5F)),
    (0.3, Color(0xFF2F7D5B)),
    (0.55, Color(0xFF8FA35A)),
    (0.78, Color(0xFF9C7A54)),
    (1.0, Color(0xFFF1EFE9)),
  ];

  static Color _hypso(double t) {
    for (var i = 1; i < _hypsoStops.length; i++) {
      final (t1, c1) = _hypsoStops[i];
      if (t <= t1) {
        final (t0, c0) = _hypsoStops[i - 1];
        return Color.lerp(c0, c1, (t - t0) / (t1 - t0))!;
      }
    }
    return _hypsoStops.last.$2;
  }

  void _drawSkirts(Canvas canvas, Float32List pos, double cx, double cy, double scale) {
    final s = scene;
    final n = s.n;
    const bottomZ = -0.07;
    // Cuatro lados como listas de índices de borde.
    final sides = <List<int>>[
      [for (var j = 0; j < n; j++) j], // norte
      [for (var i = 0; i < n; i++) i * n + n - 1], // este
      [for (var j = n - 1; j >= 0; j--) (n - 1) * n + j], // sur
      [for (var i = n - 1; i >= 0; i--) i * n], // oeste
    ];
    final sideColors = [const Color(0xFF3B2F25), const Color(0xFF5A4636), const Color(0xFF6E5642), const Color(0xFF4A3A2D)];
    final drawn = <(double, Path, Color)>[];
    for (var sIdx = 0; sIdx < 4; sIdx++) {
      final edge = sides[sIdx];
      final path = Path();
      var depthSum = 0.0;
      for (var e = 0; e < edge.length; e++) {
        final k = edge[e];
        e == 0 ? path.moveTo(pos[k * 2], pos[k * 2 + 1]) : path.lineTo(pos[k * 2], pos[k * 2 + 1]);
      }
      for (var e = edge.length - 1; e >= 0; e--) {
        final k = edge[e];
        final p = project3D(s.gx[k], s.gy[k], bottomZ, cam: camera, cx: cx, cy: cy, scale: scale);
        path.lineTo(p.$1, p.$2);
        depthSum += p.$3;
      }
      path.close();
      drawn.add((depthSum / edge.length, path, sideColors[sIdx]));
    }
    drawn.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, path, color) in drawn) {
      final bounds = path.getBounds();
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            bounds.topCenter,
            bounds.bottomCenter,
            [color, Color.lerp(color, Colors.black, 0.55)!],
          ),
      );
    }
  }

  void _drawRoute(Canvas canvas, Size size0, double cx, double cy, double scale, double zk) {
    final s = scene;
    final count = s.rx.length;
    if (count < 2) return;
    final lift = 0.006 / math.max(1.0, camera.zoom); // la ruta flota apenas sobre el suelo
    // El avance va por distancia (no por punto GPS) y la punta se interpola:
    // así el vuelo avanza parejo aunque el GPS tenga puntos desparejos.
    final p = progress.clamp(0.0, 1.0);
    final headPt = p >= 1 ? null : routePointAt(s, p * s.distanceMeters);
    final last = headPt?.index ?? count - 1;
    final pts = List<Offset>.generate(last + 1, (i) {
      final q = project3D(s.rx[i], s.ry[i], s.rh[i] * zk + lift, cam: camera, cx: cx, cy: cy, scale: scale);
      return Offset(q.$1, q.$2);
    });
    if (headPt != null) {
      final q = project3D(headPt.x, headPt.y, headPt.h * zk + lift, cam: camera, cx: cx, cy: cy, scale: scale);
      pts.add(Offset(q.$1, q.$2));
    }

    // Sin relieve real: "cortina" bajo la ruta para que se vea el desnivel.
    if (!s.terrain.realElevation) {
      final curtain = Paint()
        ..color = Colors.white.withValues(alpha: 0.10)
        ..strokeWidth = 1;
      for (var i = 0; i <= last; i += math.max(1, count ~/ 300)) {
        final g = project3D(s.rx[i], s.ry[i], 0, cam: camera, cx: cx, cy: cy, scale: scale);
        canvas.drawLine(pts[i], Offset(g.$1, g.$2), curtain);
      }
    }

    // Grosor de la ruta: crece poco con el zoom (de cerca no es un tubo).
    final w = (math.min(size0.width, size0.height) / 140 * math.pow(camera.zoom, 0.25)).clamp(2.5, 7.0);
    final path = Path()..addPolygon(pts, false);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.8),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 1.9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white.withValues(alpha: 0.9),
    );
    final colors = s.colorsFor(colorMode);
    if (colors == null) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = routeUniformColor,
      );
    } else {
      final seg = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round;
      for (var i = 1; i < pts.length; i++) {
        seg.color = colors[math.min(i - 1, colors.length - 1)];
        canvas.drawLine(pts[i - 1], pts[i], seg);
      }
    }

    // Salida, meta y "corredor" durante el vuelo. En circuitos (terminas
    // donde empezaste) un solo pin para que no se encimen.
    final loop = math.sqrt(math.pow(s.rx[0] - s.rx[count - 1], 2) + math.pow(s.ry[0] - s.ry[count - 1], 2)) / s.metersToUnit < 80;
    final finished = headPt == null;
    _pin(canvas, pts.first, s.rx[0], s.ry[0], s.rh[0] * zk, const Color(0xFF22C55E),
        showLabels ? (loop && finished && showFinish ? 'Salida · Meta' : 'Salida') : null, cx, cy, scale);
    if (finished && !showFinish) {
      // En vivo: la vista dibuja su propio pin "Tú"/"Ahora".
    } else if (finished) {
      if (!loop) {
        _pin(canvas, pts.last, s.rx[count - 1], s.ry[count - 1], s.rh[count - 1] * zk, const Color(0xFFEF4444), showLabels ? 'Meta' : null, cx, cy, scale);
      }
    } else {
      final head = pts.last;
      canvas.drawCircle(head, w * 3.2, Paint()..color = const Color(0xFFFF6B35).withValues(alpha: 0.35));
      canvas.drawCircle(head, w * 1.7, Paint()..color = Colors.white);
      canvas.drawCircle(head, w * 1.2, Paint()..color = const Color(0xFFFF6B35));
    }
  }

  void _pin(Canvas canvas, Offset ground, double x, double y, double z, Color color, String? label, double cx, double cy, double scale) {
    // Palito de altura fija en pantalla (de cerca no crece cientos de metros).
    final top = project3D(x, y, z + 0.12 / math.max(1.0, camera.zoom), cam: camera, cx: cx, cy: cy, scale: scale);
    final tip = Offset(top.$1, top.$2);
    canvas.drawLine(ground, tip, Paint()
      ..color = Colors.white
      ..strokeWidth = 2);
    final r = math.max(6.0, scale / camera.zoom / 45);
    canvas.drawCircle(tip, r + 2, Paint()..color = Colors.white);
    canvas.drawCircle(tip, r, Paint()..color = color);
    if (label == null) return;
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: Colors.white,
          fontSize: math.max(11, scale / camera.zoom / 26),
          fontWeight: FontWeight.w800,
          shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, tip + Offset(-tp.width / 2, -r - tp.height - 2));
  }

  @override
  bool shouldRepaint(covariant Route3DPainter old) =>
      old.scene != scene ||
      !old.camera.sameAs(camera) ||
      old.exaggeration != exaggeration ||
      old.progress != progress ||
      old.satellite != satellite ||
      old.colorMode != colorMode ||
      old.showFinish != showFinish;
}
