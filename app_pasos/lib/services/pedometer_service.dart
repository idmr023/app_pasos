import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/step_counter_math.dart';

/// Conteo automático de pasos con el podómetro del celular. Guarda el estado
/// del día en SharedPreferences (utils/step_counter_math.dart).
class PedometerService {
  PedometerService._();
  static final PedometerService instance = PedometerService._();

  static const _kState = 'pedometer_state_v1';
  static const _kEnabled = 'pedometer_enabled';

  final ValueNotifier<int?> todaySteps = ValueNotifier<int?>(null);
  final ValueNotifier<String?> error = ValueNotifier<String?>(null);
  StreamSubscription<StepCount>? _sub;
  DailyStepState? _state;

  bool get isRunning => _sub != null;

  Future<bool> isEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_kEnabled) ?? false;

  /// Lee el estado guardado y, si el usuario lo activó, empieza a escuchar.
  Future<void> init() async {
    if (kIsWeb) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kState);
    if (raw != null) {
      try {
        _state = DailyStepState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    if (_state != null && _state!.date == localDateKey(DateTime.now())) {
      todaySteps.value = _state!.today;
    }
    if (prefs.getBool(_kEnabled) ?? false) await start(requestPermission: false);
  }

  Future<bool> enable() async {
    final ok = await start(requestPermission: true);
    if (ok) await (await SharedPreferences.getInstance()).setBool(_kEnabled, true);
    return ok;
  }

  Future<void> disable() async {
    await _sub?.cancel();
    _sub = null;
    await (await SharedPreferences.getInstance()).setBool(_kEnabled, false);
  }

  Future<bool> start({bool requestPermission = true}) async {
    if (kIsWeb || _sub != null) return _sub != null;
    var status = await Permission.activityRecognition.status;
    if (!status.isGranted && requestPermission) {
      status = await Permission.activityRecognition.request();
    }
    if (!status.isGranted) {
      error.value = 'Sin permiso de actividad física';
      return false;
    }
    error.value = null;
    _sub = Pedometer.stepCountStream.listen(
      _onCount,
      onError: (Object e) {
        error.value = 'Este celular no tiene podómetro o está desactivado';
        debugPrint('[Pedometer] $e');
      },
      cancelOnError: false,
    );
    return true;
  }

  Future<void> _onCount(StepCount event) async {
    _state = applyStepReading(_state, event.steps, DateTime.now());
    todaySteps.value = _state!.today;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kState, jsonEncode(_state!.toJson()));
  }
}
