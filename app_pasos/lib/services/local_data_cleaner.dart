import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'coach_reminders.dart';
import 'location_uploader.dart';
import 'pedometer_service.dart';

/// Borra del teléfono lo que quedó de una cuenta eliminada: recorridos sin
/// subir, avisos programados, conteo de pasos y preferencias (entre ellas, el
/// documento de la última inscripción a un evento). Un fallo no detiene el resto.
Future<void> cleanLocalData() async {
  Future<void> attempt(Future<void> Function() step) async {
    try {
      await step();
    } catch (e) {
      debugPrint('[LocalData] $e');
    }
  }

  await attempt(() async {
    final uploader = LocationUploader.instance;
    for (final queue in await uploader.listPendingQueues()) {
      await uploader.discardQueue(queue.roomCode);
    }
  });
  await attempt(() async {
    if (CoachReminders.supported) await (await CoachReminders.instance.plugin())?.cancelAll();
  });
  await attempt(PedometerService.instance.disable);
  await attempt(() async => (await SharedPreferences.getInstance()).clear());
}
