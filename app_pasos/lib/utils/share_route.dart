import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Size;

import '../models/route.dart';

/// Utilidades puras para los diseños de compartir (generador de portadas):
/// privacidad (recortar inicio y fin), ritmo por punto y color por ritmo.

/// Metros que se ocultan al inicio y al final cuando "Ocultar inicio y fin"
/// está activo (protege la zona de casa).
const double kShareHideEndsMeters = 200;

double _haversineM(Coordinate a, Coordinate b) {
  const r = 6371000.0;
  final dLat = (b.lat - a.lat) * math.pi / 180;
  final dLng = (b.lng - a.lng) * math.pi / 180;
  final la1 = a.lat * math.pi / 180, la2 = b.lat * math.pi / 180;
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(la1) * math.cos(la2) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.sqrt(h.toDouble()));
}

/// Distancia acumulada (m) en cada punto.
List<double> cumulativeMeters(List<Coordinate> pts) {
  final out = List<double>.filled(pts.length, 0);
  for (var i = 1; i < pts.length; i++) {
    out[i] = out[i - 1] + _haversineM(pts[i - 1], pts[i]);
  }
  return out;
}

/// Rango `[start, end)` de puntos que quedan tras ocultar [meters] al inicio
/// y al final. En rutas cortas oculta como máximo el 15 % de cada lado. Si no
/// quedarían al menos 2 puntos, devuelve la ruta completa.
(int, int) trimEndsRange(List<Coordinate> pts, {double meters = kShareHideEndsMeters}) {
  if (pts.length < 4 || meters <= 0) return (0, pts.length);
  final cum = cumulativeMeters(pts);
  final total = cum.last;
  if (total <= 0) return (0, pts.length);
  final cut = math.min(meters, total * 0.15);
  var start = 0;
  while (start < pts.length - 1 && cum[start] < cut) {
    start++;
  }
  var end = pts.length;
  while (end - 1 > start && total - cum[end - 1] < cut) {
    end--;
  }
  if (end - start < 2) return (0, pts.length);
  return (start, end);
}

/// Ritmo (s/km) en cada punto, medido sobre una ventana de [windowM] metros
/// hacia atrás (o hacia adelante al principio). 0 = desconocido (sin hora,
/// detenido o valor imposible). [times] debe estar alineado con [pts].
List<double> rollingPaces(List<Coordinate> pts, List<DateTime?> times, {double windowM = 200}) {
  final n = pts.length;
  final out = List<double>.filled(n, 0);
  if (n < 2 || times.length != n) return out;
  final cum = cumulativeMeters(pts);

  double paceBetween(int a, int b) {
    final ta = times[a], tb = times[b];
    final dm = cum[b] - cum[a];
    if (ta == null || tb == null || dm <= 0) return 0;
    final secs = tb.difference(ta).inMilliseconds / 1000;
    final p = secs / (dm / 1000);
    return (p >= 120 && p <= 1500) ? p : 0; // 2:00–25:00 min/km
  }

  var j = 0;
  for (var i = 0; i < n; i++) {
    while (j < i && cum[i] - cum[j + 1] >= windowM) {
      j++;
    }
    if (cum[i] - cum[j] >= windowM) {
      out[i] = paceBetween(j, i);
    } else {
      // Primeros metros: ventana hacia adelante.
      var k = i;
      while (k < n - 1 && cum[k] - cum[i] < windowM) {
        k++;
      }
      out[i] = paceBetween(i, k);
    }
  }
  return out;
}

/// Rango de ritmos para la leyenda: percentiles 10 y 90 de los válidos
/// (rápido, lento) en s/km. null si no hay suficientes datos.
(double, double)? paceRange(List<double> paces) {
  final valid = [for (final p in paces) if (p > 0) p]..sort();
  if (valid.length < 4) return null;
  final fast = valid[(valid.length * 0.1).floor()];
  final slow = valid[math.min(valid.length - 1, (valid.length * 0.9).floor())];
  if (slow - fast < 1) return null;
  return (fast, slow);
}

/// Rampa lento → rápido: azul, amarillo, rojo.
const kPaceSlowColor = Color(0xFF3B82F6);
const kPaceMidColor = Color(0xFFFACC15);
const kPaceFastColor = Color(0xFFEF4444);

/// Color de un ritmo dentro de [range] (rápido, lento).
Color paceColor(double pace, (double, double) range) {
  final (fast, slow) = range;
  final t = ((slow - pace) / (slow - fast)).clamp(0.0, 1.0); // 0 lento, 1 rápido
  return t < 0.5
      ? Color.lerp(kPaceSlowColor, kPaceMidColor, t * 2)!
      : Color.lerp(kPaceMidColor, kPaceFastColor, (t - 0.5) * 2)!;
}

/// `m:ss` de un ritmo en s/km.
String formatSharePace(double secPerKm) {
  final s = secPerKm.round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Proyecta la ruta (equirectangular con corrección cos(lat)) centrada en
/// [size], conservando proporciones. Devuelve los índices de los puntos usados
/// (muestreo a ≤ 1500) y sus posiciones; null si no se puede dibujar.
({List<int> index, List<Offset> offsets})? projectRoute(
  List<Coordinate> points,
  Size size, {
  double padding = 0.08,
  double strokeWidth = 0,
}) {
  if (points.length < 2) return null;
  final step = math.max(1, points.length ~/ 1500);
  final idx = <int>[for (var i = 0; i < points.length; i += step) i];
  if (idx.last != points.length - 1) idx.add(points.length - 1);

  var minLat = double.infinity, maxLat = -double.infinity;
  var minLng = double.infinity, maxLng = -double.infinity;
  for (final i in idx) {
    final p = points[i];
    minLat = math.min(minLat, p.lat);
    maxLat = math.max(maxLat, p.lat);
    minLng = math.min(minLng, p.lng);
    maxLng = math.max(maxLng, p.lng);
  }
  final cosLat = math.cos(((minLat + maxLat) / 2) * math.pi / 180);
  final spanX = (maxLng - minLng) * cosLat;
  final spanY = maxLat - minLat;
  if (spanX <= 0 && spanY <= 0) return null;

  final pad = math.min(size.width, size.height) * padding + strokeWidth;
  final availW = size.width - pad * 2;
  final availH = size.height - pad * 2;
  if (availW <= 0 || availH <= 0) return null;
  final scale = math.min(
    spanX > 0 ? availW / spanX : double.infinity,
    spanY > 0 ? availH / spanY : double.infinity,
  );
  final offX = (size.width - spanX * scale) / 2;
  final offY = (size.height - spanY * scale) / 2;
  return (
    index: idx,
    offsets: [
      for (final i in idx)
        Offset(offX + (points[i].lng - minLng) * cosLat * scale, offY + (maxLat - points[i].lat) * scale),
    ],
  );
}
