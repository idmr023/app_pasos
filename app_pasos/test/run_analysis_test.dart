import 'package:app_pasos/utils/run_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

/// Carrera sintética: un punto cada 10 s; [paceAt] da el ritmo (min/km)
/// según el km recorrido.
List<Map<String, dynamic>> _run(double km, double Function(double km) paceAt,
    {bool withDistance = true, double? altitude}) {
  final out = <Map<String, dynamic>>[];
  var d = 0.0;
  var t = DateTime.utc(2026, 12, 1, 7).millisecondsSinceEpoch;
  var lat = -12.0;
  while (true) {
    out.add({
      'latitude': lat,
      'longitude': -77.0,
      if (withDistance) 'distance': d,
      'altitude': altitude ?? 0,
      'timestamp': DateTime.fromMillisecondsSinceEpoch(t, isUtc: true).toIso8601String(),
    });
    if (d >= km) break;
    final step = 10 / 60 / paceAt(d); // km en 10 s
    d = (d + step).clamp(0, km).toDouble();
    lat += step / 110.6; // 1° de latitud ≈ 110,6 km a −12°
    t += 10000;
  }
  return out;
}

void main() {
  test('parciales de 1 km con ritmo constante + tramo final', () {
    final a = RunAnalysis.fromLocations(_run(3.5, (_) => 6));
    expect(a.splits.length, 4);
    for (final s in a.splits.take(3)) {
      expect(s.partial, isFalse);
      expect(s.pace, closeTo(6, 0.05));
    }
    expect(a.splits.last.partial, isTrue);
    expect(a.splits.last.km, closeTo(0.5, 0.01));
    expect(a.distanceKm, closeTo(3.5, 0.001));
    expect(a.avgPace, closeTo(6, 0.05));
  });

  test('marca el km más rápido y el más lento', () {
    final a = RunAnalysis.fromLocations(_run(3, (km) => km < 1 ? 6 : (km < 2 ? 5 : 7)));
    expect(a.fastest!.number, 2);
    expect(a.slowest!.number, 3);
    expect(a.splitAt(1.5)!.number, 2);
  });

  test('sin campo distance (APK antigua) calcula la distancia con el GPS', () {
    final a = RunAnalysis.fromLocations(_run(2.2, (_) => 5, withDistance: false));
    expect(a.distanceKm, closeTo(2.2, 0.05));
    expect(a.splits.where((s) => !s.partial).length, 2);
  });

  test('la distancia guardada en la sesión manda sobre la de los puntos', () {
    final a = RunAnalysis.fromLocations(_run(2, (_) => 5), sessionDistanceKm: 2.1);
    expect(a.distanceKm, 2.1);
  });

  test('desnivel con histéresis ignora el ruido', () {
    expect(RunAnalysis.gainOf([100, 101, 100, 102, 101, 100]), 0);
    expect(RunAnalysis.gainOf([100, 105, 103, 110, 90, 95]), 15);
  });

  test('altitud 0 = sin dato: no hay perfil de elevación', () {
    final a = RunAnalysis.fromLocations(_run(1, (_) => 6));
    expect(a.elevation, isEmpty);
    expect(a.paceSeries, isNotEmpty);
  });

  test('formatos', () {
    expect(formatPace(5.999), '6:00');
    expect(formatPace(4.5), '4:30');
    expect(formatPace(0), '--');
    expect(formatRunDuration(const Duration(minutes: 42, seconds: 5)), '42:05');
    expect(formatRunDuration(const Duration(hours: 1, minutes: 2, seconds: 5)), '1:02:05');
  });
}
