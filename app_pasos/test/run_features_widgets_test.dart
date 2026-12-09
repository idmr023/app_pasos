import 'package:app_pasos/screens/run_features/plan_screen.dart';
import 'package:app_pasos/screens/run_features/record_celebration.dart';
import 'package:app_pasos/screens/run_features/rf_common.dart';
import 'package:app_pasos/services/medal_image.dart';
import 'package:app_pasos/services/weather_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formatos de tiempo y ritmo', () {
    expect(fmtSec(1710), '28:30');
    expect(fmtSec(3725), '1:02:05');
    expect(fmtPaceMin(5.5), '5:30 /km');
    expect(fmtPaceMin(0), '—');
  });

  test('récord nuevo desde la respuesta de /close', () {
    final r = NewRecord.fromJson({'distance': 5000, 'label': '5K', 'seconds': 1500, 'previousSeconds': 1560, 'first': false});
    expect(r.paceMin, closeTo(5.0, 1e-9));
    expect(r.first, isFalse);
  });

  test('medalla PNG 1080×1350', () async {
    final png = await renderMedalImage(label: '10K', time: '49:59', pace: '5:00 /km', date: '9 dic', improvement: '−1:02');
    expect(png.sublist(1, 4), [0x50, 0x4E, 0x47]); // "PNG"
    expect(png.length, greaterThan(10000));
  });

  test('clima: parsea Open-Meteo y une la calidad del aire', () {
    final hours = WeatherService.parseOpenMeteo({
      'hourly': {
        'time': ['2026-12-09T06:00', '2026-12-09T07:00'],
        'temperature_2m': [17.2, 18.0],
        'apparent_temperature': [17.9, 19.1],
        'precipitation_probability': [10, 0],
        'uv_index': [0.4, 1.2],
        'wind_speed_10m': [8, 9],
      },
    }, {'2026-12-09T07:00': 35});
    expect(hours.length, 2);
    expect(hours[1].aqi, 35);
    expect(hours[0].aqi, isNull);
    expect(hours[1].time.hour, 7);
  });

  testWidgets('"Hoy toca" muestra la sesión o el descanso con la próxima', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: TodaySessionTile(session: {'type': 'tempo', 'title': 'Tempo', 'distanceKm': 6, 'description': 'Calienta y 3 km fuerte'}),
      ),
    ));
    expect(find.textContaining('Hoy toca: Tempo · 6 km'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: TodaySessionTile(next: {'title': 'Fondo', 'distanceKm': 12, 'date': '2026-12-13'}),
      ),
    ));
    expect(find.text('Hoy: descanso'), findsOneWidget);
    expect(find.textContaining('Próxima: Fondo (12 km)'), findsOneWidget);
  });
}
