import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'coach_reminders.dart';
import 'run_features_api.dart';

/// Rango de ids de las notificaciones de salidas (los del coach van < 5000).
const kOutingReminderIdLo = 5000;
const kOutingReminderIdHi = 6000;

/// Un aviso de salida grupal a programar.
class OutingReminder {
  final int id;
  final DateTime when; // hora local
  final String title;
  final String body;
  final String payload; // 'outing:<clubId>:<outingId>'
  const OutingReminder(this.id, this.when, this.title, this.body, this.payload);

  @override
  String toString() => '$id $when $title';
}

String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Qué avisos programar para las salidas a las que dije "voy"
/// (GET /clubs/my-outings). Por salida:
///  - aviso previo: la noche anterior a las 20:00 si sale antes de las 10:00
///    (madrugadoras), si no 2 h antes;
///  - "En 1 hora" 1 h antes.
/// Se omiten los que ya pasaron. Máx. 50 salidas → ids 5000..5099.
List<OutingReminder> buildOutingReminders(List<Map> outings, DateTime now) {
  final out = <OutingReminder>[];
  for (var i = 0; i < outings.length && i < 50; i++) {
    final o = outings[i];
    final date = DateTime.tryParse(o['date']?.toString() ?? '')?.toLocal();
    if (date == null) continue;
    final title = (o['title'] ?? 'Salida').toString();
    final club = (o['clubName'] ?? '').toString();
    final where = (o['meetingPoint'] ?? '').toString();
    final payload = 'outing:${o['club']}:${o['_id']}';
    final place = where.isNotEmpty ? ' en $where' : '';
    final base = kOutingReminderIdLo + i * 2;

    final early = date.hour < 10;
    final before = early ? DateTime(date.year, date.month, date.day - 1, 20) : date.subtract(const Duration(hours: 2));
    out.add(OutingReminder(
      base,
      before,
      early ? '🌙 Mañana: $title' : '🏃 Hoy: $title',
      '${early ? 'Mañana' : 'Hoy'} a las ${_hhmm(date)}$place${club.isNotEmpty ? ' · $club' : ''}. ${early ? 'Deja lista tu ropa y tu agua.' : 'Te esperan.'}',
      payload,
    ));
    out.add(OutingReminder(
      base + 1,
      date.subtract(const Duration(hours: 1)),
      '⏰ En 1 hora: $title',
      'A las ${_hhmm(date)}$place. Al llegar, marca "Llegué" en la app.',
      payload,
    ));
  }
  return out.where((r) => r.when.isAfter(now)).toList();
}

/// Recordatorios locales de las salidas grupales (Android/iOS). Se
/// reprograman al abrir la app y cada vez que cambias tu RSVP. Se pueden
/// apagar (preferencia local `outing_reminders_enabled`).
class OutingReminders {
  OutingReminders._();
  static final instance = OutingReminders._();

  static const _kEnabled = 'outing_reminders_enabled';

  Future<bool> get enabled async => (await SharedPreferences.getInstance()).getBool(_kEnabled) ?? true;

  Future<void> setEnabled(bool v) async {
    await (await SharedPreferences.getInstance()).setBool(_kEnabled, v);
    await sync();
  }

  /// Trae mis próximas salidas y reprograma sus avisos. Devuelve cuántos.
  Future<int> sync() async {
    if (!CoachReminders.supported) return 0;
    final p = await CoachReminders.instance.plugin();
    if (p == null) return 0;
    try {
      if (!await enabled) {
        await CoachReminders.cancelRange(p, kOutingReminderIdLo, kOutingReminderIdHi);
        return 0;
      }
      final d = await RunFeaturesApi.instance.get('/clubs/my-outings', {'days': '14'});
      final list = buildOutingReminders((d['outings'] as List? ?? const []).cast<Map>(), DateTime.now());
      await CoachReminders.cancelRange(p, kOutingReminderIdLo, kOutingReminderIdHi);
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'outing_reminders',
          'Salidas del club',
          channelDescription: 'Aviso la noche anterior (o 2 h antes) y 1 h antes de las salidas a las que vas',
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(''),
        ),
        iOS: DarwinNotificationDetails(),
      );
      for (final r in list) {
        await p.zonedSchedule(
          id: r.id,
          scheduledDate: tz.TZDateTime.from(r.when, tz.UTC),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: r.title,
          body: r.body,
          payload: r.payload,
        );
      }
      return list.length;
    } catch (e) {
      debugPrint('[OutingReminders] sync: $e');
      return 0;
    }
  }
}
