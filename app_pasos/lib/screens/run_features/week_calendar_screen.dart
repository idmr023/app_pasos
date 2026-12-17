import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../main_shell.dart';
import '../tracking/run_detail_screen.dart';
import '../training/training_session_screen.dart';
import 'plan_screen.dart';
import 'rf_common.dart';

typedef WeekLoader = Future<Map<String, dynamic>> Function(String monday);

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Lunes de la semana de [d].
DateTime mondayOf(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

/// «45 min», «1 h 05 min».
String fmtMinutes(int minutes) {
  if (minutes < 60) return '$minutes min';
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60} h' : '${minutes ~/ 60} h ${rest.toString().padLeft(2, '0')} min';
}

IconData _kindIcon(String kind) => switch (kind) {
      'gym' => Icons.fitness_center,
      'trail' || 'hike' => Icons.terrain,
      'ride' => Icons.directions_bike,
      'swim' => Icons.pool,
      'walk' => Icons.directions_walk,
      'run' => Icons.directions_run,
      _ => Icons.sports,
    };

/// Calendario de la semana con todos los entrenamientos: gimnasio, carreras y
/// otros deportes, hechos y por hacer (`GET /api/coach/calendar`).
class WeekCalendarScreen extends StatefulWidget {
  final WeekLoader? load;
  final DateTime? now;
  const WeekCalendarScreen({super.key, this.load, this.now});

  @override
  State<WeekCalendarScreen> createState() => _WeekCalendarScreenState();
}

class _WeekCalendarScreenState extends State<WeekCalendarScreen> {
  late final DateTime _thisMonday = mondayOf(widget.now ?? DateTime.now());
  late DateTime _monday = _thisMonday;

  bool get _isCurrent => _monday == _thisMonday;

  Future<Map<String, dynamic>> _load() {
    final week = _iso(_monday);
    return widget.load?.call(week) ??
        RunFeaturesApi.instance.get('/coach/calendar', {'week': week, 'tz': '${RunFeaturesApi.tzOffsetMin}'});
  }

  void _move(int weeks) =>
      setState(() => _monday = DateTime(_monday.year, _monday.month, _monday.day + 7 * weeks));

  Future<void> _pickWeek() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _monday,
      firstDate: DateTime(2020),
      lastDate: DateTime(_thisMonday.year + 2),
      helpText: 'Elige un día de la semana',
    );
    if (picked != null && mounted) setState(() => _monday = mondayOf(picked));
  }

  Future<void> _open(Map<String, dynamic> item, Future<void> Function() reload) async {
    final ref = (item['ref'] as Map?)?.cast<String, dynamic>() ?? const {};
    final Widget? screen = switch (ref['type']) {
      'run' => RunDetailScreen(session: (item['session'] as Map).cast<String, dynamic>()),
      'training' => TrainingSessionScreen(sessionId: ref['id'].toString()),
      'plan' => const PlanScreen(),
      _ => null,
    };
    if (screen != null) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
      if (mounted) await reload();
    } else if (ref['type'] == 'workout') {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _WorkoutSheet(item: item),
      );
    } else {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MainShell(initialTab: MainShell.tabGym)),
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final sunday = DateTime(_monday.year, _monday.month, _monday.day + 6);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mi semana'),
        actions: [
          if (!_isCurrent) TextButton(onPressed: () => setState(() => _monday = _thisMonday), child: const Text('Hoy')),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                IconButton(tooltip: 'Semana anterior', icon: const Icon(Icons.chevron_left), onPressed: () => _move(-1)),
                Expanded(
                  child: TextButton(
                    onPressed: _pickWeek,
                    child: Text('${fmtDay(_monday)} – ${fmtDay(sunday)}', style: AppTheme.titleMedium, textAlign: TextAlign.center),
                  ),
                ),
                IconButton(tooltip: 'Semana siguiente', icon: const Icon(Icons.chevron_right), onPressed: () => _move(1)),
              ],
            ),
          ),
          Expanded(
            child: LoadBuilder<Map<String, dynamic>>(
              key: ValueKey(_monday),
              load: _load,
              builder: (context, data, reload) => _WeekBody(data: data, onOpen: (item) => _open(item, reload)),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekBody extends StatefulWidget {
  final Map<String, dynamic> data;
  final ValueChanged<Map<String, dynamic>> onOpen;
  const _WeekBody({required this.data, required this.onOpen});

  @override
  State<_WeekBody> createState() => _WeekBodyState();
}

class _WeekBodyState extends State<_WeekBody> {
  final _dayKeys = List.generate(7, (_) => GlobalKey());

  void _goToDay(int i) {
    final target = _dayKeys[i].currentContext;
    if (target != null) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 250));
  }

  @override
  Widget build(BuildContext context) {
    final days = (widget.data['days'] as List).map((d) => (d as Map).cast<String, dynamic>()).toList();
    final totals = (widget.data['totals'] as Map).cast<String, dynamic>();
    final today = widget.data['today'];
    final empty = days.every((d) => (d['items'] as List).isEmpty);
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                for (var i = 0; i < days.length; i++)
                  Expanded(child: _DayCell(day: days[i], index: i, isToday: days[i]['date'] == today, onTap: () => _goToDay(i))),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(_summary(totals), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          if (empty)
            const RfEmpty(
              icon: Icons.calendar_today_outlined,
              title: 'Sin entrenamientos esta semana',
              subtitle: 'Aquí verás tus rutinas de gimnasio, tus carreras y lo que toca según tu plan.',
            )
          else
            for (var i = 0; i < days.length; i++)
              _DaySection(key: _dayKeys[i], day: days[i], index: i, isToday: days[i]['date'] == today, onOpen: widget.onOpen),
        ],
      ),
    );
  }

  static String _summary(Map<String, dynamic> t) {
    final done = (t['done'] as num).toInt(), pending = (t['pending'] as num).toInt();
    final gym = (t['gym'] as num).toInt(), minutes = (t['minutes'] as num).toInt();
    final km = t['runKm'] as num;
    return [
      done == 1 ? '1 entrenamiento hecho' : '$done entrenamientos hechos',
      if (km > 0) '${fmtKm(km)} corriendo',
      if (gym > 0) '$gym de gimnasio',
      if (minutes > 0) fmtMinutes(minutes),
      if (pending > 0) pending == 1 ? '1 pendiente' : '$pending pendientes',
    ].join(' · ');
  }
}

/// Color del estado: verde hecho, acento por hacer, gris sin registrar.
Color _statusColor(dynamic status) => switch (status) {
      'done' => AppTheme.tertiary,
      'planned' => AppTheme.primary,
      _ => AppTheme.darkGrey,
    };

class _DayCell extends StatelessWidget {
  final Map<String, dynamic> day;
  final int index;
  final bool isToday;
  final VoidCallback onTap;
  const _DayCell({required this.day, required this.index, required this.isToday, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final items = (day['items'] as List).cast<Map>();
    final n = items.length;
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      label: '${weekdayShort[index]} ${fmtDay(day['date'])}, ${n == 0 ? 'sin entrenamientos' : n == 1 ? '1 entrenamiento' : '$n entrenamientos'}',
      child: Material(
        color: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppTheme.corners,
          side: BorderSide(color: isToday ? AppTheme.primary : AppTheme.border),
        ),
        child: InkWell(
          borderRadius: AppTheme.corners,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            child: Column(
              children: [
                FittedBox(child: Text(weekdayShort[index], style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))),
                const SizedBox(height: 4),
                FittedBox(child: Text('${int.parse(day['date'].toString().substring(8))}', style: AppTheme.mono(size: 16, weight: FontWeight.w700))),
                const SizedBox(height: 8),
                for (final item in items.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Icon(_kindIcon(item['kind'].toString()), size: 16, color: _statusColor(item['status'])),
                  ),
                if (n > 3) FittedBox(child: Text('+${n - 3}', style: AppTheme.bodySmall)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DaySection extends StatelessWidget {
  final Map<String, dynamic> day;
  final int index;
  final bool isToday;
  final ValueChanged<Map<String, dynamic>> onOpen;
  const _DaySection({super.key, required this.day, required this.index, required this.isToday, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final items = (day['items'] as List).map((e) => (e as Map).cast<String, dynamic>()).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${weekdayShort[index]} ${fmtDay(day['date'])}${isToday ? ' · Hoy' : ''}',
            style: AppTheme.titleMedium.copyWith(color: isToday ? AppTheme.primary : AppTheme.white),
          ),
          const SizedBox(height: 6),
          if (items.isEmpty)
            Text(day['rest'] == true ? 'Descanso' : 'Sin entrenamientos', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))
          else
            RowGroup(margin: EdgeInsets.zero, children: [
              for (final item in items)
                NavRow(
                  icon: _kindIcon(item['kind'].toString()),
                  iconColor: _statusColor(item['status']),
                  title: item['title'].toString(),
                  subtitle: _subtitle(item),
                  onTap: () => onOpen(item),
                ),
            ]),
        ],
      ),
    );
  }

  static String _subtitle(Map<String, dynamic> item) {
    final at = parseDate(item['at']);
    final km = (item['km'] as num?) ?? 0;
    final minutes = (((item['durationSec'] as num?) ?? 0) / 60).round();
    return [
      switch (item['status']) { 'done' => 'Hecho', 'planned' => 'Pendiente', _ => 'Sin registrar' },
      if (at != null) '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
      if (km > 0) fmtKm(km),
      if (minutes > 0) fmtMinutes(minutes),
    ].join(' · ');
  }
}

class _WorkoutSheet extends StatelessWidget {
  final Map<String, dynamic> item;
  const _WorkoutSheet({required this.item});

  static String _detail(Map e) {
    final sets = (e['sets'] as num?)?.toInt() ?? 0;
    final kg = (e['weightKg'] as num?) ?? 0;
    final reps = e['reps']?.toString() ?? '';
    return [
      if (sets > 0) '$sets ${sets == 1 ? 'serie' : 'series'}',
      if (reps.isNotEmpty) '$reps reps',
      if (kg > 0) '${kg % 1 == 0 ? kg.toInt() : kg} kg',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final exercises = (item['exercises'] as List? ?? const []).cast<Map>();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            Text(item['title'].toString(), style: AppTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              [
                fmtDayTime(item['at']),
                if (((item['durationSec'] as num?) ?? 0) >= 60) fmtMinutes(((item['durationSec'] as num) / 60).round()),
              ].join(' · '),
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
            const SizedBox(height: 12),
            if (exercises.isEmpty) Text('Sin detalle de ejercicios.', style: AppTheme.bodyMedium),
            for (final e in exercises)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e['name'].toString(), style: AppTheme.titleMedium),
                    Text(_detail(e), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
