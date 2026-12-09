import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../config/theme.dart';
import '../services/weather_service.dart';
import '../utils/weather_advice.dart';

/// Clima antes de salir: temperatura, UV, calidad del aire y la mejor hora
/// para correr en las próximas 24 h (Open-Meteo, sin API key).
class WeatherCard extends StatefulWidget {
  const WeatherCard({super.key});

  @override
  State<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends State<WeatherCard> {
  List<HourForecast>? _hours;
  WeatherAdvice? _advice;
  String? _message;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) setState(() => _message = 'Activa la ubicación para ver el clima y la mejor hora para correr.');
        return;
      }
      final pos = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.low))
              .timeout(const Duration(seconds: 10));
      final hours = await WeatherService.instance.hourly(pos.latitude, pos.longitude);
      if (!mounted) return;
      setState(() {
        _hours = hours;
        _advice = adviseBestHour(hours);
        _message = null;
      });
    } catch (e) {
      if (mounted) setState(() => _message = 'Clima no disponible ahora.');
    }
  }

  Color _scoreColor(int s) => s >= 75 ? AppTheme.tertiary : s >= 50 ? AppTheme.gold : AppTheme.error;

  @override
  Widget build(BuildContext context) {
    final a = _advice;
    if (a == null) {
      if (_message == null) {
        return const SizedBox(height: 56, child: Center(child: LinearProgressIndicator(minHeight: 2)));
      }
      return Text(_message!, style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey), textAlign: TextAlign.center);
    }
    final now = a.now!;
    final upcoming = _hours!
        .where((h) => !h.time.isBefore(now.time) && h.time.difference(now.time).inHours < 14)
        .toList();
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('${now.tempC.round()}°', style: AppTheme.headlineMedium),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Sensación ${now.apparentC.round()}° · 💧${now.precipProb} %', style: AppTheme.bodySmall),
                        Text(
                          'UV ${now.uv.toStringAsFixed(0)} ${uvLabel(now.uv).toLowerCase()} · Aire ${aqiLabel(now.aqi).toLowerCase()}',
                          style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: _scoreColor(a.nowScore).withValues(alpha: 0.2), borderRadius: BorderRadius.circular(10)),
                    child: Text('${a.nowScore}/100', style: TextStyle(color: _scoreColor(a.nowScore), fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('🏃 ${a.summary}', style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
              for (final w in a.warnings) Text('⚠️ $w', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
              if (_expanded) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 74,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final h in upcoming)
                        Container(
                          width: 48,
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          decoration: BoxDecoration(
                            color: _scoreColor(scoreHour(h)).withValues(alpha: identical(h, a.best) ? 0.35 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            children: [
                              Text('${h.time.hour}h', style: AppTheme.bodySmall),
                              Text('${h.apparentC.round()}°', style: AppTheme.titleMedium),
                              Text('UV${h.uv.round()}', style: const TextStyle(fontSize: 10, color: AppTheme.grey)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ] else
                Text('Toca para ver las próximas horas', style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey)),
            ],
          ),
        ),
      ),
    );
  }
}
