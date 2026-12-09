import 'dart:convert';

import '../config/http_client.dart';
import '../utils/weather_advice.dart';

/// Pronóstico por horas de Open-Meteo (gratis, sin API key): clima + UV
/// (api.open-meteo.com) y calidad del aire (air-quality-api.open-meteo.com).
/// Solo se envían coordenadas redondeadas a 2 decimales (~1 km).
class WeatherService {
  WeatherService._();
  static final WeatherService instance = WeatherService._();

  ({double lat, double lng, DateTime at, List<HourForecast> hours})? _cache;

  Future<List<HourForecast>> hourly(double lat, double lng) async {
    final rLat = double.parse(lat.toStringAsFixed(2));
    final rLng = double.parse(lng.toStringAsFixed(2));
    final c = _cache;
    if (c != null && c.lat == rLat && c.lng == rLng && DateTime.now().difference(c.at).inMinutes < 30) {
      return c.hours;
    }

    final weatherUri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': '$rLat',
      'longitude': '$rLng',
      'hourly': 'temperature_2m,apparent_temperature,precipitation_probability,uv_index,wind_speed_10m',
      'forecast_days': '2',
      'timezone': 'auto',
    });
    final airUri = Uri.https('air-quality-api.open-meteo.com', '/v1/air-quality', {
      'latitude': '$rLat',
      'longitude': '$rLng',
      'hourly': 'european_aqi',
      'forecast_days': '2',
      'timezone': 'auto',
    });

    final weatherRes = await apiHttp.get(weatherUri).timeout(const Duration(seconds: 12));
    if (weatherRes.statusCode != 200) throw Exception('Clima no disponible');
    final w = jsonDecode(weatherRes.body) as Map<String, dynamic>;

    Map<String, int> aqiByTime = {};
    try {
      final airRes = await apiHttp.get(airUri).timeout(const Duration(seconds: 12));
      if (airRes.statusCode == 200) {
        final a = (jsonDecode(airRes.body) as Map<String, dynamic>)['hourly'] as Map<String, dynamic>;
        final t = (a['time'] as List).cast<String>();
        final v = a['european_aqi'] as List;
        for (var i = 0; i < t.length; i++) {
          if (v[i] is num) aqiByTime[t[i]] = (v[i] as num).round();
        }
      }
    } catch (_) {
      // La calidad del aire es opcional.
    }

    final hours = parseOpenMeteo(w, aqiByTime);
    _cache = (lat: rLat, lng: rLng, at: DateTime.now(), hours: hours);
    return hours;
  }

  /// Convierte la respuesta de Open-Meteo (hora local del lugar) en [HourForecast].
  static List<HourForecast> parseOpenMeteo(Map<String, dynamic> json, Map<String, int> aqiByTime) {
    final h = json['hourly'] as Map<String, dynamic>;
    final times = (h['time'] as List).cast<String>();
    double at(String key, int i) => ((h[key] as List?)?[i] as num?)?.toDouble() ?? 0;
    return [
      for (var i = 0; i < times.length; i++)
        HourForecast(
          time: DateTime.parse(times[i]),
          tempC: at('temperature_2m', i),
          apparentC: at('apparent_temperature', i),
          precipProb: at('precipitation_probability', i).round(),
          uv: at('uv_index', i),
          windKmh: at('wind_speed_10m', i),
          aqi: aqiByTime[times[i]],
        ),
    ];
  }
}
