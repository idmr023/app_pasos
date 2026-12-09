import 'package:app_pasos/utils/gpx.dart';
import 'package:app_pasos/utils/gpx_activity.dart';
import 'package:app_pasos/utils/safety.dart';
import 'package:app_pasos/utils/step_counter_math.dart';
import 'package:app_pasos/utils/voice_coach.dart';
import 'package:app_pasos/utils/weather_advice.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('clima', () {
    final base = DateTime(2026, 12, 9, 6);
    HourForecast h(int hour, double t, {double uv = 0, int rain = 0, int? aqi}) => HourForecast(
          time: base.add(Duration(hours: hour - 6)),
          tempC: t,
          apparentC: t,
          uv: uv,
          precipProb: rain,
          aqi: aqi,
        );

    test('evita el mediodía con UV alto y calor', () {
      final hours = [
        h(6, 17),
        h(7, 18, uv: 1),
        h(12, 29, uv: 11),
        h(13, 30, uv: 12),
        h(18, 21, uv: 1),
      ];
      final a = adviseBestHour(hours, now: DateTime(2026, 12, 9, 11, 20));
      expect(a.best!.time.hour, 18);
      expect(a.warnings.any((w) => w.contains('UV')), isTrue);
      expect(a.summary, contains('18:00'));
    });

    test('ahora es buen momento si el puntaje es alto', () {
      final a = adviseBestHour([h(6, 16), h(7, 17), h(8, 19, uv: 2)], now: DateTime(2026, 12, 9, 6, 10));
      expect(a.summary, contains('ahora'));
    });

    test('la lluvia y el aire malo bajan el puntaje', () {
      expect(scoreHour(h(7, 18, rain: 80)), lessThan(scoreHour(h(7, 18))));
      expect(scoreHour(h(7, 18, aqi: 90)), lessThan(scoreHour(h(7, 18, aqi: 15))));
      expect(aqiLabel(15), 'Buena');
      expect(uvLabel(9), 'Muy alto');
    });
  });

  group('coach de voz', () {
    test('entiende las preguntas', () {
      expect(parseVoiceQuery('¿Cómo voy?'), VoiceQuery.status);
      expect(parseVoiceQuery('qué ritmo llevo'), VoiceQuery.pace);
      expect(parseVoiceQuery('cuántos kilómetros llevo'), VoiceQuery.distance);
      expect(parseVoiceQuery('cuánto tiempo llevo'), VoiceQuery.time);
      expect(parseVoiceQuery('¿cuánto me falta?'), VoiceQuery.remaining);
      expect(parseVoiceQuery('pizza'), VoiceQuery.unknown);
    });

    test('respuestas habladas', () {
      const s = RunSnapshot(
        distanceKm: 3.25,
        elapsed: Duration(minutes: 18, seconds: 5),
        currentPaceMinKm: 5.5,
        avgPaceMinKm: 5.566,
        remainingKm: 1.75,
      );
      expect(voiceAnswer(VoiceQuery.distance, s), 'Llevas 3 coma 25 kilómetros.');
      expect(voiceAnswer(VoiceQuery.pace, s), contains('5 minutos 30 segundos'));
      expect(voiceAnswer(VoiceQuery.time, s), 'Llevas 18 minutos 5 segundos corriendo.');
      expect(voiceAnswer(VoiceQuery.remaining, s), startsWith('Te faltan 1 coma 75 kilómetros.'));
      expect(spokenDistance(0.85), '850 metros');
      expect(spokenDistance(1), '1 kilómetro');
    });
  });

  group('SOS', () {
    test('teléfonos y mensaje de WhatsApp', () {
      expect(normalizePhone('999 888 777'), '51999888777');
      expect(normalizePhone('+34 612 345 678'), '34612345678');
      expect(normalizePhone('123'), '');
      final msg = buildSosMessage(
        name: 'Ana',
        reason: SosReason.fall,
        lat: -12.1,
        lng: -77.03,
        liveUrl: 'https://x/track/ABC',
      );
      expect(msg, contains('maps.google.com/?q=-12.100000,-77.030000'));
      expect(msg, contains('https://x/track/ABC'));
      expect(whatsappUri('51999888777', 'hola mundo').toString(), 'https://wa.me/51999888777?text=hola%20mundo');
    });

    test('caída: caída libre + impacto + quieto → alerta; correr no', () {
      final d = FallDetector();
      var t = DateTime(2026);
      bool feed(double gForce, int ms) {
        t = t.add(Duration(milliseconds: ms));
        return d.add(0, 0, gForce * FallDetector.g, t);
      }

      // Correr: vuelo + impacto + sigue moviéndose → nada.
      var alerts = 0;
      for (var i = 0; i < 40; i++) {
        if (feed(0.3, 100)) alerts++;
        if (feed(2.9, 100)) alerts++;
        if (feed(1.6, 100)) alerts++;
        if (feed(0.7, 100)) alerts++;
      }
      expect(alerts, 0);

      // Caída: libre → impacto → 3.5 s quieto en el suelo.
      feed(0.2, 100);
      feed(3.5, 300);
      var fell = false;
      for (var i = 0; i < 40; i++) {
        fell = feed(1.0 + (i.isEven ? 0.02 : -0.02), 100) || fell;
      }
      expect(fell, isTrue);
    });

    test('inactividad', () {
      final m = InactivityMonitor(threshold: const Duration(minutes: 5));
      final t0 = DateTime(2026);
      m.update(t0, 1000);
      m.update(t0.add(const Duration(minutes: 3)), 1010); // < 25 m
      expect(m.isInactive(t0.add(const Duration(minutes: 4))), isFalse);
      expect(m.isInactive(t0.add(const Duration(minutes: 5))), isTrue);
      m.update(t0.add(const Duration(minutes: 6)), 1100); // se movió
      expect(m.isInactive(t0.add(const Duration(minutes: 7))), isFalse);
    });
  });

  group('podómetro', () {
    test('pasos del día con cambio de día y reinicio del celular', () {
      final d1 = DateTime(2026, 12, 9, 8);
      var s = applyStepReading(null, 5000, d1);
      expect(s.today, 0);
      s = applyStepReading(s, 6200, d1.add(const Duration(hours: 2)));
      expect(s.today, 1200);
      // Reinicio: el sensor vuelve a 0 y ya contó 300 pasos nuevos.
      s = applyStepReading(s, 300, d1.add(const Duration(hours: 3)));
      expect(s.today, 1500);
      s = applyStepReading(s, 800, d1.add(const Duration(hours: 4)));
      expect(s.today, 2000);
      s = applyStepReading(s, 1000, DateTime(2026, 12, 10, 7)); // día nuevo
      expect(s.date, '2026-12-10');
      expect(s.today, 200);
      expect(DailyStepState.fromJson(s.toJson())!.today, 200);
    });
  });

  group('bitácora: .gpx', () {
    String gpx({bool withTime = true}) {
      final b = StringBuffer('<?xml version="1.0"?><gpx><trk><name>Fondo domingo</name><trkseg>');
      for (var i = 0; i <= 100; i++) {
        final t = DateTime.utc(2026, 12, 14, 2, 30).add(Duration(seconds: i * 30)); // 21:30 del 13 en Lima
        b.write('<trkpt lat="${-12 + i * 0.0009}" lon="-77.0">${withTime ? '<time>${t.toIso8601String()}</time>' : ''}</trkpt>');
      }
      return '$b</trkseg></trk></gpx>';
    }

    test('fecha local, km, duración e id estable', () {
      final a = summarizeGpxActivity(gpx(), tzOffsetMin: -300);
      expect(a.name, 'Fondo domingo');
      expect(a.km, closeTo(10.0, 0.1));
      expect(a.date, '2026-12-13'); // en Lima aún era el 13
      expect(a.durationSec, 3000);
      expect(a.paceMinKm, closeTo(5.0, 0.1));
      expect(a.externalId, summarizeGpxActivity(gpx(), tzOffsetMin: -300).externalId);
    });

    test('sin horas: pide la fecha', () {
      final a = summarizeGpxActivity(gpx(withTime: false), tzOffsetMin: -300);
      expect(a.date, isNull);
      expect(a.durationSec, isNull);
      expect(a.withDate('2026-12-10').date, '2026-12-10');
    });

    test('archivo inválido', () {
      expect(() => summarizeGpxActivity('<html></html>', tzOffsetMin: 0), throwsA(isA<GpxParseException>()));
    });
  });
}
