import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'run_features_api.dart';

/// Preferencias de los recordatorios del coach (se guardan en el teléfono).
class CoachReminderSettings {
  final bool enabled;
  final bool morning;
  final TimeOfDay morningTime;
  final TimeOfDay eveningTime;
  final bool sunday;
  final TimeOfDay sundayTime;

  const CoachReminderSettings({
    this.enabled = false,
    this.morning = true,
    this.morningTime = const TimeOfDay(hour: 7, minute: 0),
    this.eveningTime = const TimeOfDay(hour: 19, minute: 30),
    this.sunday = true,
    this.sundayTime = const TimeOfDay(hour: 18, minute: 0),
  });

  CoachReminderSettings copyWith({bool? enabled, bool? morning, TimeOfDay? morningTime, TimeOfDay? eveningTime, bool? sunday, TimeOfDay? sundayTime}) =>
      CoachReminderSettings(
        enabled: enabled ?? this.enabled,
        morning: morning ?? this.morning,
        morningTime: morningTime ?? this.morningTime,
        eveningTime: eveningTime ?? this.eveningTime,
        sunday: sunday ?? this.sunday,
        sundayTime: sundayTime ?? this.sundayTime,
      );

  static const _k = 'coach_reminders_';
  static int _min(TimeOfDay t) => t.hour * 60 + t.minute;
  static TimeOfDay _tod(int? m, TimeOfDay def) => m == null ? def : TimeOfDay(hour: m ~/ 60, minute: m % 60);

  static Future<CoachReminderSettings> load() async {
    final p = await SharedPreferences.getInstance();
    const d = CoachReminderSettings();
    return CoachReminderSettings(
      enabled: p.getBool('${_k}enabled') ?? false,
      morning: p.getBool('${_k}morning') ?? true,
      morningTime: _tod(p.getInt('${_k}morningMin'), d.morningTime),
      eveningTime: _tod(p.getInt('${_k}eveningMin'), d.eveningTime),
      sunday: p.getBool('${_k}sunday') ?? true,
      sundayTime: _tod(p.getInt('${_k}sundayMin'), d.sundayTime),
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('${_k}enabled', enabled);
    await p.setBool('${_k}morning', morning);
    await p.setInt('${_k}morningMin', _min(morningTime));
    await p.setInt('${_k}eveningMin', _min(eveningTime));
    await p.setBool('${_k}sunday', sunday);
    await p.setInt('${_k}sundayMin', _min(sundayTime));
  }
}

/// Un recordatorio concreto a programar.
class PlannedReminder {
  final int id;
  final DateTime when; // hora local
  final String title;
  final String body;
  final String payload; // 'today' | 'weekly'
  const PlannedReminder(this.id, this.when, this.title, this.body, this.payload);

  @override
  String toString() => '$id $when $title';
}

String _kmTxt(num km) => km > 0 ? ' ${(km % 1 == 0 ? km.toInt().toString() : km.toStringAsFixed(1)).replaceAll('.', ',')} km' : '';

/// Qué recordatorios programar con los próximos días de GET /coach/upcoming.
/// Días de correr o gym: "Hoy toca…" en la mañana (opcional) y "¿Ya
/// entrenaste?" en la tarde, salvo que ya respondiste o la sesión ya está
/// hecha. Domingos sin check-in: "Check-in del domingo". Descanso: nada.
List<PlannedReminder> buildReminders(List<Map> days, CoachReminderSettings s, DateTime now, {String coachName = 'Coach'}) {
  final out = <PlannedReminder>[];
  if (!s.enabled) return out;
  for (var i = 0; i < days.length; i++) {
    final d = days[i];
    final date = DateTime.tryParse(d['date']?.toString() ?? '');
    if (date == null) continue;
    DateTime at(TimeOfDay t) => DateTime(date.year, date.month, date.day, t.hour, t.minute);
    final base = 1000 + i * 10;
    final kind = d['kind'];
    final active = (kind == 'run' || kind == 'gym' || kind == 'cross') && d['answered'] != true && d['done'] != true;
    if (active) {
      final title = (d['title'] ?? (kind == 'gym' ? 'Gym' : 'Entrenar')).toString();
      final what = '$title${kind == 'run' ? _kmTxt((d['km'] as num?) ?? 0) : ''}';
      if (s.morning) {
        out.add(PlannedReminder(
          base + 1,
          at(s.morningTime),
          '${kind == 'gym' ? '💪' : '🏃'} Hoy toca: $what',
          d['hint'] != null ? '${d['hint']}. Toca para ver tu día.' : 'Toca para ver tu día con $coachName.',
          'today',
        ));
      }
      out.add(PlannedReminder(
        base + 2,
        at(s.eveningTime),
        '¿Ya entrenaste? 👟',
        'Tocaba ${what[0].toLowerCase()}${what.substring(1)}. Cuéntale a $coachName cómo te fue.',
        'today',
      ));
    }
    if (s.sunday && d['weeklyCheckin'] == true) {
      out.add(PlannedReminder(
        base + 3,
        at(s.sundayTime),
        '📝 Check-in del domingo',
        '$coachName te espera: dolor, sueño y carreras de la semana que viene → tu veredicto.',
        'weekly',
      ));
    }
  }
  return out.where((r) => r.when.isAfter(now)).toList();
}

/// Recordatorios locales del coach (Android/iOS). En web no hace nada.
/// Se reprograman cada vez que la tarjeta del coach se actualiza (al abrir la
/// app o volver a ella) y después de responder "¿cómo te fue?".
class CoachReminders {
  CoachReminders._();
  static final instance = CoachReminders._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// El plugin ya inicializado, compartido con OutingReminders (un solo
  /// `initialize` por app). null fuera de Android/iOS o si falló el init.
  Future<FlutterLocalNotificationsPlugin?> plugin() async {
    if (!supported) return null;
    await init();
    return _ready ? _plugin : null;
  }

  /// Cancela solo las notificaciones con id en [lo, hi) — cada servicio usa
  /// su propio rango para no borrar las del otro.
  static Future<void> cancelRange(FlutterLocalNotificationsPlugin p, int lo, int hi) async {
    for (final r in await p.pendingNotificationRequests()) {
      if (r.id >= lo && r.id < hi) await p.cancel(id: r.id);
    }
  }

  /// Ids de los recordatorios del coach: 1000 + día*10 + tipo (< 5000).
  static const _lo = 1000, _hi = 5000;

  /// Payload de la última notificación tocada ('today' | 'weekly'). MainShell
  /// lo escucha para llevarte a Inicio o al check-in.
  final tapped = ValueNotifier<String?>(null);

  static bool get supported => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> init() async {
    if (!supported || _ready) return;
    try {
      tzdata.initializeTimeZones();
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        ),
        onDidReceiveNotificationResponse: (r) => tapped.value = r.payload,
      );
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) tapped.value = launch!.notificationResponse?.payload;
      _ready = true;
    } catch (e) {
      debugPrint('[CoachReminders] init: $e');
    }
  }

  /// Pide permiso para notificar (Android 13+, iOS). true si se concedió.
  Future<bool> requestPermission() async {
    if (!supported) return false;
    await init();
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        return await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission() ?? false;
      }
      return await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Trae los próximos días del backend y reprograma todo.
  Future<int> sync({String coachName = 'Coach'}) async {
    if (!supported) return 0;
    await init();
    if (!_ready) return 0;
    final s = await CoachReminderSettings.load();
    if (!s.enabled) {
      await cancelRange(_plugin, _lo, _hi);
      return 0;
    }
    try {
      final d = await RunFeaturesApi.instance.get('/coach/upcoming', {'tz': '${RunFeaturesApi.tzOffsetMin}', 'days': '7'});
      final list = buildReminders((d['days'] as List? ?? const []).cast<Map>(), s, DateTime.now(), coachName: coachName);
      await cancelRange(_plugin, _lo, _hi);
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'coach_reminders',
          'Recordatorios del coach',
          channelDescription: '"Hoy toca…", "¿Ya entrenaste?" y el check-in del domingo',
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(''),
        ),
        iOS: DarwinNotificationDetails(),
      );
      for (final r in list) {
        await _plugin.zonedSchedule(
          id: r.id,
          scheduledDate: tz.TZDateTime.from(r.when, tz.UTC),
          notificationDetails: details,
          // Inexacta: puede llegar unos minutos tarde, pero no pide el permiso de alarmas exactas.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: r.title,
          body: r.body,
          payload: r.payload,
        );
      }
      return list.length;
    } catch (e) {
      debugPrint('[CoachReminders] sync: $e');
      return 0;
    }
  }

  Future<void> disable() async {
    if (!supported) return;
    await init();
    if (_ready) await cancelRange(_plugin, _lo, _hi);
  }
}

/// Hoja de ajustes: activar, horas de la mañana/tarde y check-in del domingo.
Future<void> showCoachReminderSettings(BuildContext context, {String coachName = 'Coach'}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF141A28),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(4))),
    builder: (_) => _ReminderSettingsSheet(coachName: coachName),
  );
}

class _ReminderSettingsSheet extends StatefulWidget {
  final String coachName;
  const _ReminderSettingsSheet({required this.coachName});

  @override
  State<_ReminderSettingsSheet> createState() => _ReminderSettingsSheetState();
}

class _ReminderSettingsSheetState extends State<_ReminderSettingsSheet> {
  CoachReminderSettings? _s;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    CoachReminderSettings.load().then((s) {
      if (mounted) setState(() => _s = s);
    });
  }

  Future<void> _apply(CoachReminderSettings s) async {
    setState(() {
      _s = s;
      _busy = true;
    });
    await s.save();
    final n = s.enabled ? await CoachReminders.instance.sync(coachName: widget.coachName) : 0;
    if (!s.enabled) await CoachReminders.instance.disable();
    if (mounted) setState(() => _busy = false);
    debugPrint('[CoachReminders] $n programados');
  }

  Future<void> _toggle(bool on) async {
    if (on) {
      final ok = await CoachReminders.instance.requestPermission();
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Sin permiso de notificaciones. Actívalo en Ajustes del teléfono → Apps → app_pasos → Notificaciones.'),
          ));
        }
        return;
      }
    }
    await _apply(_s!.copyWith(enabled: on));
  }

  static String _fmt(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Fila: texto, hora (tocable) e interruptor opcional.
  Widget _row(String title, bool? on, ValueChanged<bool>? onSwitch, TimeOfDay time, ValueChanged<TimeOfDay> onTime) {
    return Row(children: [
      Expanded(child: Text(title)),
      TextButton(
        onPressed: _busy || on == false
            ? null
            : () async {
                final t = await showTimePicker(context: context, initialTime: time);
                if (t != null) onTime(t);
              },
        child: Text(_fmt(time)),
      ),
      if (on != null) Switch(value: on, onChanged: _busy ? null : onSwitch) else const SizedBox(width: 60),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: s == null
          ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('🔔 Recordatorios de ${widget.coachName}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text(
                'Solo los días que toca entrenar según tu plan o tu semana tipo. Si ya respondiste "¿cómo te fue?", ese día no te molesta más.',
                style: TextStyle(color: Color(0xFF98A2B3), fontSize: 12),
              ),
              if (!CoachReminders.supported)
                const Padding(padding: EdgeInsets.only(top: 12), child: Text('Disponible en la app de Android o iPhone.'))
              else ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Activar recordatorios'),
                  value: s.enabled,
                  onChanged: _busy ? null : _toggle,
                ),
                if (s.enabled) ...[
                  _row('🏃 "Hoy toca…" en la mañana', s.morning, (v) => _apply(s.copyWith(morning: v)), s.morningTime,
                      (t) => _apply(s.copyWith(morningTime: t))),
                  _row('👟 "¿Ya entrenaste?" si no respondiste', null, null, s.eveningTime, (t) => _apply(s.copyWith(eveningTime: t))),
                  _row('📝 Check-in del domingo', s.sunday, (v) => _apply(s.copyWith(sunday: v)), s.sundayTime,
                      (t) => _apply(s.copyWith(sundayTime: t))),
                ],
              ],
            ]),
    );
  }
}
