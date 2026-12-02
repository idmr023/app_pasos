import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Punto GPS de una carrera grabada (de `GET /tracking/:code/history?full=true`).
class RunPoint {
  final LatLng latLng;
  final double km; // acumulado (lo calcula el corredor en vivo)
  final DateTime time;
  final double? altitude; // m; null si el GPS no la dio

  const RunPoint(this.latLng, this.km, this.time, [this.altitude]);
}

/// Parcial de 1 km (o el tramo final, más corto).
class RunSplit {
  final int number; // km 1, 2, 3…
  final double km; // 1.0, o menos en el tramo final
  final Duration duration;

  const RunSplit(this.number, this.km, this.duration);

  bool get partial => km < 0.999;
  double get pace => duration.inMilliseconds / 60000 / km; // min/km
}

/// Punto de un gráfico: x = km, y = valor.
class ChartPoint {
  final double km;
  final double value;
  const ChartPoint(this.km, this.value);
}

/// Detalle de una carrera: parciales por km, serie de ritmo y elevación.
class RunAnalysis {
  final List<RunPoint> points;
  final double distanceKm;
  final Duration duration;
  final List<RunSplit> splits;
  final List<ChartPoint> paceSeries; // min/km por tramos de ~200 m
  final List<ChartPoint> elevation; // m (suavizada)
  final double elevationGain; // m

  const RunAnalysis({
    required this.points,
    required this.distanceKm,
    required this.duration,
    required this.splits,
    required this.paceSeries,
    required this.elevation,
    required this.elevationGain,
  });

  double get avgPace =>
      distanceKm > 0.01 ? duration.inMilliseconds / 60000 / distanceKm : 0;

  List<RunSplit> get fullSplits => splits.where((s) => !s.partial).toList();

  RunSplit? get fastest => fullSplits.isEmpty
      ? null
      : fullSplits.reduce((a, b) => a.pace <= b.pace ? a : b);

  RunSplit? get slowest => fullSplits.isEmpty
      ? null
      : fullSplits.reduce((a, b) => a.pace >= b.pace ? a : b);

  /// Ritmo del parcial al que pertenece un km del recorrido (para colorear).
  RunSplit? splitAt(double km) {
    for (final s in splits) {
      if (km < s.number - 1 + s.km + 1e-9) return s;
    }
    return splits.isEmpty ? null : splits.last;
  }

  /// [sessionDistanceKm] / [sessionDuration]: los totales guardados al cerrar
  /// la sala; mandan sobre lo que se deduzca de los puntos (que van muestreados).
  factory RunAnalysis.fromLocations(
    List<dynamic> locations, {
    double? sessionDistanceKm,
    Duration? sessionDuration,
  }) {
    final points = _parse(locations);
    final distance = (sessionDistanceKm ?? 0) > 0.01
        ? sessionDistanceKm!
        : (points.isEmpty ? 0.0 : points.last.km);
    var duration = points.length >= 2
        ? points.last.time.difference(points.first.time)
        : Duration.zero;
    if ((sessionDuration ?? Duration.zero) > Duration.zero &&
        duration == Duration.zero) {
      duration = sessionDuration!;
    }
    final elevation = _elevation(points);
    return RunAnalysis(
      points: points,
      distanceKm: distance,
      duration: duration,
      splits: computeSplits(points),
      paceSeries: _paceSeries(points),
      elevation: elevation,
      elevationGain: gainOf(elevation.map((e) => e.value).toList()),
    );
  }

  static List<RunPoint> _parse(List<dynamic> locations) {
    final out = <RunPoint>[];
    for (final raw in locations) {
      if (raw is! Map) continue;
      final lat = (raw['latitude'] as num?)?.toDouble();
      final lng = (raw['longitude'] as num?)?.toDouble();
      final time = _time(raw['timestamp']);
      if (lat == null || lng == null || time == null) continue;
      final alt = (raw['altitude'] as num?)?.toDouble();
      out.add(RunPoint(
        LatLng(lat, lng),
        (raw['distance'] as num?)?.toDouble() ?? 0,
        time,
        alt == null || alt == 0 ? null : alt,
      ));
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    if (out.isEmpty) return out;

    // APKs antiguas no mandaban `distance`: se calcula con el GPS (ignorando
    // fixes imprecisos que vienen con accuracy alta).
    if (out.last.km <= 0.01) {
      const calc = Distance();
      var acc = 0.0;
      final fixed = <RunPoint>[out.first];
      for (var i = 1; i < out.length; i++) {
        acc += calc.as(LengthUnit.Meter, out[i - 1].latLng, out[i].latLng) / 1000;
        fixed.add(RunPoint(out[i].latLng, acc, out[i].time, out[i].altitude));
      }
      return fixed;
    }

    // El km acumulado nunca baja (reinicios o puntos fuera de orden).
    var maxKm = 0.0;
    return [
      for (final p in out)
        RunPoint(p.latLng, maxKm = math.max(maxKm, p.km), p.time, p.altitude),
    ];
  }

  static DateTime? _time(dynamic v) {
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  /// Parciales por km, interpolando el instante exacto en que se cruza cada km.
  static List<RunSplit> computeSplits(List<RunPoint> points) {
    if (points.length < 2) return const [];
    final splits = <RunSplit>[];
    var k = points.first.km.floor() + 1;
    var prevT = points.first.time;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      while (b.km >= k && b.km > a.km) {
        final f = ((k - a.km) / (b.km - a.km)).clamp(0.0, 1.0);
        final ms = a.time.millisecondsSinceEpoch +
            (f * b.time.difference(a.time).inMilliseconds).round();
        final t = DateTime.fromMillisecondsSinceEpoch(ms);
        splits.add(RunSplit(k, 1, t.difference(prevT)));
        prevT = t;
        k++;
      }
    }
    final rest = points.last.km - (k - 1);
    if (rest >= 0.05) {
      splits.add(RunSplit(k, rest, points.last.time.difference(prevT)));
    }
    return splits;
  }

  /// Ritmo por ventanas de ~200 m (≤ 200 puntos). Descarta paradas y saltos.
  static List<ChartPoint> _paceSeries(List<RunPoint> p) {
    const window = 0.2;
    final out = <ChartPoint>[];
    var j = 0;
    for (var i = 1; i < p.length; i++) {
      while (j + 1 < i && p[i].km - p[j + 1].km >= window) {
        j++;
      }
      final dk = p[i].km - p[j].km;
      if (dk < window) continue;
      final pace = p[i].time.difference(p[j].time).inMilliseconds / 60000 / dk;
      if (pace >= 1.5 && pace <= 30) out.add(ChartPoint(p[i].km, pace));
    }
    return _downsample(out, 200);
  }

  /// Altitud suavizada (media móvil de 5) contra km, ≤ 300 puntos.
  static List<ChartPoint> _elevation(List<RunPoint> p) {
    final raw = [
      for (final x in p)
        if (x.altitude != null) ChartPoint(x.km, x.altitude!),
    ];
    if (raw.length < 5) return const [];
    final smooth = <ChartPoint>[];
    for (var i = 0; i < raw.length; i++) {
      final lo = math.max(0, i - 2), hi = math.min(raw.length - 1, i + 2);
      var sum = 0.0;
      for (var k = lo; k <= hi; k++) {
        sum += raw[k].value;
      }
      smooth.add(ChartPoint(raw[i].km, sum / (hi - lo + 1)));
    }
    return _downsample(smooth, 300);
  }

  /// Desnivel positivo con histéresis de [threshold] m (filtra el ruido del GPS).
  static double gainOf(List<double> alts, {double threshold = 3}) {
    if (alts.length < 2) return 0;
    var gain = 0.0;
    var ref = alts.first;
    for (final e in alts.skip(1)) {
      if (e >= ref + threshold) {
        gain += e - ref;
        ref = e;
      } else if (e <= ref - threshold) {
        ref = e;
      }
    }
    return gain;
  }

  static List<ChartPoint> _downsample(List<ChartPoint> list, int max) {
    if (list.length <= max) return list;
    final step = (list.length - 1) / (max - 1);
    return [for (var i = 0; i < max; i++) list[(i * step).round()]];
  }
}

/// `5:42` (min/km). '--' si no hay ritmo válido.
String formatPace(double minPerKm) {
  if (minPerKm <= 0 || !minPerKm.isFinite) return '--';
  var m = minPerKm.floor();
  var s = ((minPerKm - m) * 60).round();
  if (s == 60) {
    m++;
    s = 0;
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// `1:02:05` o `42:10`.
String formatRunDuration(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}
