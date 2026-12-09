import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/safety.dart';

/// Ajustes de seguridad guardados en el celular.
class SafetySettings {
  final bool fallDetection;
  final bool inactivityAlert;
  final int inactivityMinutes;

  const SafetySettings({
    this.fallDetection = false,
    this.inactivityAlert = false,
    this.inactivityMinutes = 5,
  });

  static const _kFall = 'safety_fall';
  static const _kInactivity = 'safety_inactivity';
  static const _kMinutes = 'safety_inactivity_min';

  static Future<SafetySettings> load() async {
    final p = await SharedPreferences.getInstance();
    return SafetySettings(
      fallDetection: p.getBool(_kFall) ?? false,
      inactivityAlert: p.getBool(_kInactivity) ?? false,
      inactivityMinutes: p.getInt(_kMinutes) ?? 5,
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kFall, fallDetection);
    await p.setBool(_kInactivity, inactivityAlert);
    await p.setInt(_kMinutes, inactivityMinutes);
  }
}

/// Vigila caídas (acelerómetro) e inactividad durante la carrera y avisa con
/// [onAlert]. La UI muestra "¿Estás bien?" y, si no hay respuesta, envía el SOS.
class SafetyMonitor {
  SafetyMonitor({required this.settings, required this.onAlert});

  final SafetySettings settings;
  final void Function(SosReason reason) onAlert;

  final FallDetector _fall = FallDetector();
  InactivityMonitor? _inactivity;
  StreamSubscription<AccelerometerEvent>? _accSub;
  Timer? _timer;
  bool _paused = false; // mientras el diálogo está abierto

  void start() {
    if (settings.fallDetection && !kIsWeb) {
      _accSub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
        (e) {
          if (_paused) return;
          if (_fall.add(e.x, e.y, e.z, DateTime.now())) _fire(SosReason.fall);
        },
        onError: (Object e) => debugPrint('[Safety] Acelerómetro: $e'),
      );
    }
    if (settings.inactivityAlert) {
      _inactivity = InactivityMonitor(threshold: Duration(minutes: settings.inactivityMinutes));
      _timer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (!_paused && (_inactivity?.isInactive(DateTime.now()) ?? false)) _fire(SosReason.inactivity);
      });
    }
  }

  /// Llamar con la distancia acumulada (m) en cada actualización de GPS.
  void updateDistance(double meters) => _inactivity?.update(DateTime.now(), meters);

  void _fire(SosReason reason) {
    _paused = true;
    onAlert(reason);
  }

  /// El corredor respondió "Estoy bien".
  void acknowledge(double meters) {
    _fall.reset();
    _inactivity?.reset(DateTime.now(), meters);
    _paused = false;
  }

  void dispose() {
    _accSub?.cancel();
    _timer?.cancel();
  }
}
