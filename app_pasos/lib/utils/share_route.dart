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

// ─────────────── Bocetos «Carrera» y «Hecho en Perú» ───────────────

/// Km acumulado en cada punto, escalado para que el último valga
/// [distanceKm] (la distancia oficial de la carrera, no la del trazado).
List<double> pointKmAlong(List<Coordinate> pts, double distanceKm) {
  if (pts.isEmpty) return const [];
  final cum = cumulativeMeters(pts);
  final total = cum.last;
  if (total <= 0) return List<double>.filled(pts.length, 0);
  final k = distanceKm > 0 ? distanceKm / total : 1 / 1000;
  return [for (final m in cum) m * k];
}

/// Parcial de un km de la carrera.
class ShareSplit {
  /// Km 1, 2, 3…
  final int number;

  /// Segundos que tomó ese km.
  final double seconds;

  /// Tiempo transcurrido desde la salida al terminar ese km.
  final Duration elapsed;

  const ShareSplit(this.number, this.seconds, this.elapsed);
}

/// Parciales de cada km completo, con la hora de cada punto. [pointKm] es el
/// km acumulado de cada punto ([pointKmAlong]). Vacío si faltan horas.
List<ShareSplit> kmSplitsFromTimes(List<double> pointKm, List<DateTime?> times) {
  final n = pointKm.length;
  if (n < 2 || times.length != n) return const [];
  final idx = [for (var i = 0; i < n; i++) if (times[i] != null) i];
  if (idx.length < 2) return const [];
  final t0 = times[idx.first]!;
  double secAt(int i) => times[i]!.difference(t0).inMilliseconds / 1000;

  final out = <ShareSplit>[];
  var prevSec = 0.0;
  var j = 0;
  final last = pointKm[idx.last];
  for (var km = 1; km <= last; km++) {
    while (j < idx.length - 1 && pointKm[idx[j + 1]] < km) {
      j++;
    }
    if (j >= idx.length - 1) break;
    final a = idx[j], b = idx[j + 1];
    final ka = pointKm[a], kb = pointKm[b];
    final f = kb > ka ? ((km - ka) / (kb - ka)).clamp(0.0, 1.0) : 1.0;
    final sec = secAt(a) + (secAt(b) - secAt(a)) * f;
    if (sec <= prevSec) return const []; // horas desordenadas: no hay parciales fiables
    out.add(ShareSplit(km, sec - prevSec, Duration(milliseconds: (sec * 1000).round())));
    prevSec = sec;
  }
  return out;
}

/// Índice del parcial más rápido (null si no hay parciales).
int? fastestSplitIndex(List<ShareSplit> splits) {
  if (splits.isEmpty) return null;
  var best = 0;
  for (var i = 1; i < splits.length; i++) {
    if (splits[i].seconds < splits[best].seconds) best = i;
  }
  return best;
}

/// Km de las estaciones intermedias de la "Línea de metro": paso redondo
/// (1, 2, 5, 10, 20… km) para que haya como mucho [maxStops], y sin una
/// estación pegada a la meta.
List<int> metroStops(double distanceKm, {int maxStops = 4}) {
  if (distanceKm < 1.5 || maxStops <= 0) return const [];
  const steps = [1, 2, 5, 10, 20, 50, 100];
  var step = steps.last;
  for (final s in steps) {
    if ((distanceKm / s).ceil() - 1 <= maxStops) {
      step = s;
      break;
    }
  }
  return [
    for (var k = step; k < distanceKm; k += step)
      if (distanceKm - k >= step * 0.4) k,
  ];
}

/// "LÍNEA 21K" a partir de la distancia.
String metroLineName(double km) {
  if (km >= 42 && km < 43) return 'LÍNEA 42K';
  if (km >= 21 && km < 21.5) return 'LÍNEA 21K';
  if (km < 1) return 'LÍNEA ${km.toStringAsFixed(1)}K';
  return 'LÍNEA ${km.floor()}K';
}

/// "1:52:08" o "26:10" de una duración.
String formatClock(Duration d) {
  final s = d.inSeconds;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  final mm = h > 0 ? m.toString().padLeft(2, '0') : '$m';
  return '${h > 0 ? '$h:' : ''}$mm:${sec.toString().padLeft(2, '0')}';
}

/// "10K", "21K", "5,3K" para titulares.
String headlineKm(double km) {
  if (km >= 9.5) return '${km.round()}K';
  final v = km.toStringAsFixed(1).replaceAll('.', ',');
  return '${v.endsWith(',0') ? v.substring(0, v.length - 2) : v}K';
}

/// Titular del "Recorte de periódico": armado con la distancia, la hora y el
/// día. Neutro (sin verbo de correr ni género: también sirve para bici).
String newspaperHeadline(double km, DateTime date) {
  final k = headlineKm(km);
  final hasClock = date.hour != 0 || date.minute != 0;
  if (km >= 40) return 'Suma $k y todavía sonríe en la foto';
  if (km >= 20) return 'Se manda $k y pide segundo desayuno';
  if (hasClock && date.hour >= 4 && date.hour < 7) return 'Madruga y suma $k antes del desayuno';
  if (hasClock && date.hour >= 12 && date.hour < 15) return 'Cambia el almuerzo largo por $k';
  if (hasClock && (date.hour >= 20 || date.hour < 4)) return 'Suma $k mientras la ciudad duerme';
  if (date.weekday == DateTime.sunday) return 'Cambia el sofá del domingo por $k';
  if (date.weekday == DateTime.saturday) return 'Sábado sin excusas: $k en las piernas';
  return 'Sale por pan y vuelve con $k';
}

/// N° de boleto "aleatorio" pero estable para la misma carrera.
String ticketNumber(double km, DateTime date) {
  final seed = (date.millisecondsSinceEpoch ~/ 60000) % 1000003 + (km * 100).round() * 7919;
  return (seed % 1000000).toString().padLeft(6, '0');
}

/// "5:12" → 312 segundos; null si no se entiende.
double? parsePaceSeconds(String pace) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(pace.trim());
  if (m == null) return null;
  final v = int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
  return v > 0 ? v.toDouble() : null;
}

/// Escala del velocímetro (lento, rápido) en s/km: 7:00 → 4:00 por defecto,
/// corrida en tramos de 1 min si el ritmo cae fuera (p. ej. en bici).
(double, double) gaugeRange(double? pace) {
  var slow = 420.0, fast = 240.0;
  if (pace == null) return (slow, fast);
  if (pace < fast) {
    fast = math.max(60, (pace / 60).floor() * 60 - 60).toDouble();
    slow = fast + 180;
  } else if (pace > slow) {
    slow = ((pace / 60).ceil() * 60 + 60).toDouble();
    fast = slow - 180;
  }
  return (slow, fast);
}

// ─────────────── Video ───────────────

/// Recorte centrado del video para el formato [ratio] (ancho / alto), en px
/// del video tal como se ve (ya rotado). Valores pares (los codificadores lo
/// exigen).
({int x, int y, int width, int height}) videoCropRect(Size video, double ratio) {
  var w = video.width, h = video.height;
  if (w / h > ratio) {
    w = h * ratio;
  } else {
    h = w / ratio;
  }
  int even(double v) => math.max(0, (v / 2).floor() * 2);
  final cw = math.max(2, even(w));
  final ch = math.max(2, even(h));
  return (x: even((video.width - cw) / 2), y: even((video.height - ch) / 2), width: cw, height: ch);
}

/// Tamaño de salida del video (1080 px de ancho) para [ratio].
Size videoOutputSize(double ratio) {
  final h = (1080 / ratio / 2).round() * 2;
  return Size(1080, h.toDouble());
}
