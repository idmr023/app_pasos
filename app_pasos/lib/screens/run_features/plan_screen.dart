import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../import/smart_import_screen.dart';
import '../panel/session_comments.dart';
import 'plan_journal_screen.dart';
import 'rf_common.dart';

const planTypeIcon = {
  'easy': '🟢',
  'long': '🔵',
  'tempo': '🟠',
  'intervals': '🔴',
  'race': '🏁',
  'rest': '⚪',
  'quality': '🔴',
  'technique': '🟣',
  'recovery': '🟢',
};

String _phaseLabel(String? p) => switch (p) {
      'base' => 'Base',
      'build' => 'Construcción',
      'recovery' => 'Descarga',
      'taper' => 'Afinamiento',
      'race' => 'Carrera',
      'custom' => 'Mi hoja',
      _ => '',
    };

/// Plan de entrenamiento con calendario semana a semana (GET/POST /plan).
/// Texto de la sesión con el gimnasio del día combinado ("… · + Gym: Pierna").
String withGym(Map s, String text) {
  final gym = s['gymRoutine']?.toString() ?? '';
  if (gym.isEmpty) return text;
  return text.isEmpty ? '+ Gym: $gym' : '$text · + Gym: $gym';
}

String _todayIso() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();
  final _api = RunFeaturesApi.instance;
  bool _creating = false;

  Future<Map<String, dynamic>> _load() => _api.plan();

  Future<void> _toggle(Map s) async {
    try {
      await _api.patch('/plan/sessions/${s['_id']}', {'done': s['done'] != true});
      await _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  /// Conversación con el coach de un día (o de todo el plan si date es null).
  Future<void> _comments(String? date, String title) async {
    await showSessionComments(
      context,
      title: title,
      subtitle: date == null ? 'Tus comentarios con el coach' : 'Cuéntale a tu coach cómo te fue',
      initial: () async {
        final r = await _api.get('/plan/comments', {if (date != null) 'date': date});
        return (r['comments'] as List? ?? const []).cast<Map>();
      },
      send: (t) async => (await _api.post('/plan/comments', {'date': date ?? _todayIso(), 'text': t}))['comment'] as Map,
      hint: 'Ej.: Me sentí bien, el último km costó.',
    );
    await _key.currentState?.reload(); // quita el "sin leer"
  }

  /// Pedir a mi coach que cambie una sesión (máx. 5 al mes), o retirar la
  /// solicitud si sigue pendiente. `changes` = plan.coach.changes.
  Future<void> _requestChange(Map s, Map changes) async {
    final date = s['date'].toString();
    final label = '${weekdayShort[DateTime.parse(date).weekday - 1]} ${fmtDay(date)} · ${s['title']}';
    final mine = (changes['days'] as Map?)?[date] as Map?;
    if (mine?['status'] == 'pending') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cambio pedido'),
          content: Text('$label\n\nTu coach aún no responde. Si retiras la solicitud, recuperas ese cambio del mes.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cerrar')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Retirar solicitud')),
          ],
        ),
      );
      if (ok != true) return;
      try {
        await _api.delete('/plan/change-requests/${mine!['_id']}');
        await _key.currentState?.reload();
      } catch (e) {
        if (mounted) rfSnack(context, rfError(e));
      }
      return;
    }
    final limit = (changes['limit'] as num? ?? 5).toInt();
    final left = (changes['left'] as num? ?? 0).toInt();
    if (left <= 0) {
      rfSnack(context, 'Ya usaste tus $limit cambios de este mes. Se renuevan el día 1.');
      return;
    }
    final reason = TextEditingController();
    final wanted = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pedir cambio a tu coach'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: AppTheme.bodyMedium),
              const SizedBox(height: 8),
              TextField(controller: reason, autofocus: true, maxLength: 300, maxLines: 3, minLines: 2, decoration: const InputDecoration(labelText: 'Motivo', hintText: 'Ej.: Me duele la rodilla desde el fondo del domingo.')),
              TextField(controller: wanted, maxLength: 200, decoration: const InputDecoration(labelText: '¿Qué prefieres hacer? (opcional)', hintText: 'Ej.: Bici suave o moverlo al jueves')),
              Text('Te quedan $left de $limit cambios este mes.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enviar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (reason.text.trim().length < 5) {
      rfSnack(context, 'Cuéntale a tu coach el motivo del cambio');
      return;
    }
    try {
      await _api.post('/plan/change-requests', {'date': date, 'reason': reason.text.trim(), 'wanted': wanted.text.trim(), 'tzOffsetMin': RunFeaturesApi.tzOffsetMin});
      if (mounted) rfSnack(context, 'Solicitud enviada a tu coach');
      await _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  Future<void> _abandon() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Abandonar el plan?'),
        content: const Text('Podrás crear uno nuevo cuando quieras.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Abandonar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _api.delete('/plan');
      await _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Plan de carrera'), actions: [
        IconButton(
          tooltip: 'Importar mi hoja de plan',
          icon: const Icon(Icons.upload_file),
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const SmartImportScreen()));
            await _key.currentState?.reload();
          },
        ),
      ]),
      body: LoadBuilder<Map<String, dynamic>>(
        key: _key,
        load: _load,
        builder: (context, data, reload) {
          final plan = data['plan'] as Map?;
          if (plan == null || _creating) {
            return _PlanForm(
              onCreated: () async {
                setState(() => _creating = false);
                await reload();
              },
              onCancel: plan == null ? null : () => setState(() => _creating = false),
            );
          }
          return _PlanView(
            plan: Map<String, dynamic>.from(plan),
            today: data['today'].toString(),
            onToggle: _toggle,
            onComments: plan['coach'] == null ? null : _comments,
            onRequestChange: (plan['coach'] as Map?)?['changes'] == null ? null : (s) => _requestChange(s, (plan['coach'] as Map)['changes'] as Map),
            onNew: () => setState(() => _creating = true),
            onAbandon: _abandon,
          );
        },
      ),
    );
  }
}

class _PlanForm extends StatefulWidget {
  final Future<void> Function() onCreated;
  final VoidCallback? onCancel;
  const _PlanForm({required this.onCreated, this.onCancel});

  @override
  State<_PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends State<_PlanForm> {
  double _goal = 10;
  int _days = 4;
  DateTime _date = DateTime.now().add(const Duration(days: 70));
  final _name = TextEditingController();
  Map<String, dynamic>? _preview;
  bool _busy = false;

  String get _dateStr =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _submit({required bool preview}) async {
    setState(() => _busy = true);
    try {
      final d = await RunFeaturesApi.instance.post('/plan', {
        'goalKm': _goal,
        'raceDate': _dateStr,
        'daysPerWeek': _days,
        'raceName': _name.text.trim(),
        'tzOffsetMin': RunFeaturesApi.tzOffsetMin,
        'preview': preview,
      });
      if (preview) {
        setState(() => _preview = Map<String, dynamic>.from(d['plan'] as Map));
      } else {
        if (mounted) rfSnack(context, '¡Plan creado! Te aviso qué toca cada día 📅');
        await widget.onCreated();
      }
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final goals = {5.0: '5K', 10.0: '10K', 21.1: '21K', 42.2: '42K'};
    final weeks = (_preview?['weeks'] as List?) ?? const [];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('¿Qué carrera vas a correr?', style: AppTheme.titleLarge),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final g in goals.entries)
              ChoiceChip(
                label: Text(g.value),
                selected: _goal == g.key,
                onSelected: (_) => setState(() {
                  _goal = g.key;
                  _preview = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre de la carrera (opcional)', hintText: 'Ej. Maratón de Lima'), maxLength: 80),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event),
          title: const Text('Fecha de la carrera'),
          subtitle: Text('${fmtDay(_date)} ${_date.year}'),
          trailing: const Icon(Icons.edit_calendar),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: _date,
              firstDate: DateTime.now().add(const Duration(days: 13)),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (d != null) {
              setState(() {
                _date = d;
                _preview = null;
              });
            }
          },
        ),
        Text('Días por semana: $_days', style: AppTheme.titleMedium),
        Slider(
          value: _days.toDouble(),
          min: 3,
          max: 6,
          divisions: 3,
          label: '$_days',
          onChanged: (v) => setState(() {
            _days = v.round();
            _preview = null;
          }),
        ),
        const SizedBox(height: 8),
        if (_preview != null) ...[
          RfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${weeks.length} semanas · ${(_preview!['sessions'] as List).length} sesiones', style: AppTheme.titleMedium),
                const SizedBox(height: 8),
                SizedBox(
                  height: 70,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final w in weeks.cast<Map>())
                        Expanded(
                          child: Tooltip(
                            message: 'Semana ${w['index']}: ${w['targetKm']} km',
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              height: 8 + 60 * ((w['targetKm'] as num) / ((weeks.cast<Map>().map((x) => x['targetKm'] as num).reduce((a, b) => a > b ? a : b)))).toDouble(),
                              decoration: BoxDecoration(
                                color: w['phase'] == 'race' ? AppTheme.gold : w['phase'] == 'recovery' || w['phase'] == 'taper' ? AppTheme.tertiary : AppTheme.primary,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text('Volumen semanal: base → construcción → afinamiento → 🏁', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            if (widget.onCancel != null) TextButton(onPressed: widget.onCancel, child: const Text('Cancelar')),
            const Spacer(),
            OutlinedButton(onPressed: _busy ? null : () => _submit(preview: true), child: const Text('Vista previa')),
            const SizedBox(width: 8),
            FilledButton(onPressed: _busy ? null : () => _submit(preview: false), child: const Text('Crear plan')),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'El plan usa tus km de las últimas 4 semanas para empezar a tu nivel, sube como máximo ~10 % por semana, '
          'mete una semana de descarga cada 4 y afina antes de la carrera.',
          style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
        ),
      ],
    );
  }
}

class _PlanView extends StatelessWidget {
  final Map<String, dynamic> plan;
  final String today;
  final Future<void> Function(Map s) onToggle;
  final Future<void> Function(String? date, String title)? onComments;
  final Future<void> Function(Map s)? onRequestChange;
  final VoidCallback onNew;
  final VoidCallback onAbandon;

  const _PlanView({required this.plan, required this.today, required this.onToggle, this.onComments, this.onRequestChange, required this.onNew, required this.onAbandon});

  @override
  Widget build(BuildContext context) {
    final sessions = (plan['sessions'] as List).cast<Map>();
    final weeks = (plan['weeks'] as List).cast<Map>();
    final progress = Map<String, dynamic>.from(plan['progress'] as Map);
    final todaySession = plan['today'] as Map?;
    final currentWeek = weeks.lastWhere((w) => (w['weekStart'] as String).compareTo(today) <= 0, orElse: () => weeks.first);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        RfCard(
          color: Color(0xFF3B82F6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text((plan['raceName'] as String?)?.isNotEmpty == true ? plan['raceName'] : plan['goalLabel'], style: AppTheme.titleLarge),
                    Text('${plan['goalLabel']} · ${fmtDay(plan['raceDate'])}', style: AppTheme.bodySmall),
                    const SizedBox(height: 8),
                    Text('Cumplimiento: ${progress['adherence'] ?? 0} % · ${progress['done']}/${progress['total']} sesiones', style: AppTheme.bodySmall),
                  ],
                ),
              ),
              Column(
                children: [
                  Text('${plan['daysToRace']}', style: AppTheme.displayMedium),
                  Text('días', style: AppTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        RfCard(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PlanJournalScreen())),
          child: Row(
            children: [
              const Text('📓', style: TextStyle(fontSize: 30)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Bitácora de entrenamiento', style: AppTheme.titleMedium),
                    Text(
                      '${weeksLeftText((plan['daysToRace'] as num?)?.toInt() ?? 0)} · tu avance con la app, .gpx y Strava',
                      style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
        if (plan['coach'] != null) ...[
          const SizedBox(height: 8),
          _CoachCard(coach: (plan['coach'] as Map).cast<String, dynamic>(), onOpen: () => onComments?.call(null, 'Tu coach · ${(plan['coach'] as Map)['group']['name']}')),
        ],
        const SizedBox(height: 8),
        TodaySessionTile(session: todaySession, next: progress['next'] as Map?),
        for (final w in weeks)
          _WeekTile(
            week: w,
            sessions: sessions.where((s) => s['week'] == w['index']).toList(),
            today: today,
            initiallyExpanded: identical(w, currentWeek),
            onToggle: onToggle,
            commentDays: ((plan['coach'] as Map?)?['commentDays'] as Map?) ?? const {},
            coachPlan: plan['source'] == 'coach',
            onComments: onComments,
            changeDays: (((plan['coach'] as Map?)?['changes'] as Map?)?['days'] as Map?) ?? const {},
            onRequestChange: onRequestChange,
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            TextButton.icon(onPressed: onAbandon, icon: const Icon(Icons.close), label: const Text('Abandonar')),
            const Spacer(),
            OutlinedButton.icon(onPressed: onNew, icon: const Icon(Icons.refresh), label: const Text('Nuevo plan')),
          ],
        ),
      ],
    );
  }
}

/// "Hoy toca" (también se usa en el hub).
class TodaySessionTile extends StatelessWidget {
  final Map? session;
  final Map? next;
  final VoidCallback? onTap;
  const TodaySessionTile({super.key, this.session, this.next, this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = session;
    return RfCard(
      onTap: onTap,
      color: s == null ? null : AppTheme.secondary.withValues(alpha: 0.15),
      child: Row(
        children: [
          Text(s == null ? '😴' : planTypeIcon[s['type']] ?? '🏃', style: const TextStyle(fontSize: 30)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s == null ? 'Hoy: descanso' : 'Hoy toca: ${s['title']} · ${s['distanceKm']} km${s['done'] == true ? ' ✅' : ''}',
                  style: AppTheme.titleMedium,
                ),
                Text(
                  s == null
                      ? (next != null ? 'Próxima: ${next!['title']} (${next!['distanceKm']} km) el ${fmtDay(next!['date'])}' : 'Recupera y estira.')
                      : [if (s['pace'] != null) '🎯 ${s['pace']}', withGym(s, s['description']?.toString() ?? '')].where((x) => x.isNotEmpty).join(' · '),
                  style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekTile extends StatelessWidget {
  final Map week;
  final List<Map> sessions;
  final String today;
  final bool initiallyExpanded;
  final Future<void> Function(Map s) onToggle;
  final Map commentDays;
  final Future<void> Function(String? date, String title)? onComments;
  final bool coachPlan;

  /// Solicitudes de cambio por día ({status}) y cómo pedir una (plan con coach).
  final Map changeDays;
  final Future<void> Function(Map s)? onRequestChange;

  const _WeekTile({
    required this.week,
    required this.sessions,
    required this.today,
    required this.initiallyExpanded,
    required this.onToggle,
    this.commentDays = const {},
    this.onComments,
    this.coachPlan = false,
    this.changeDays = const {},
    this.onRequestChange,
  });

  @override
  Widget build(BuildContext context) {
    final done = sessions.where((s) => s['done'] == true).length;
    return Card(
      color: AppTheme.surface,
      margin: const EdgeInsets.only(top: 8),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        title: Text('Semana ${week['index']} · ${coachPlan && week['phase'] == 'custom' ? 'Plan del coach' : _phaseLabel(week['phase'] as String?)}'),
        subtitle: Text('${fmtDay(week['weekStart'])} · ${week['targetKm']} km · $done/${sessions.length} ✅'),
        children: [
          for (final s in sessions) _session(s),
        ],
      ),
    );
  }

  Widget _session(Map s) {
    final date = s['date'] as String;
    final info = commentDays[date] as Map?;
    final count = (info?['count'] as num? ?? 0).toInt();
    final unread = (info?['unread'] as num? ?? 0).toInt();
    final text = s['done'] == true && s['doneKm'] != null
        ? 'Hecho: ${s['doneKm']} km ✔${withGym(s, '')}'
        : [if (s['custom'] == true) '✏️ Ajustada por tu coach', if (s['pace'] != null) '🎯 ${s['pace']}', withGym(s, s['description']?.toString() ?? '')].where((x) => x.isNotEmpty).join(' · ');
    final pending = (changeDays[date] as Map?)?['status'] == 'pending';
    final canChange = onRequestChange != null && s['done'] != true && date.compareTo(today) >= 0;
    final title = '${weekdayShort[DateTime.parse(date).weekday - 1]} ${fmtDay(date)} · ${s['title']} ${s['distanceKm']} km';
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 4, right: 4),
      leading: Row(mainAxisSize: MainAxisSize.min, children: [
        Checkbox(value: s['done'] == true, onChanged: date.compareTo(today) > 0 ? null : (_) => onToggle(s)),
        Text(planTypeIcon[s['type']] ?? '🏃', style: const TextStyle(fontSize: 20)),
      ]),
      title: Text(
        title,
        style: TextStyle(fontWeight: date == today ? FontWeight.w800 : FontWeight.w500, color: date == today ? AppTheme.secondary : null),
      ),
      subtitle: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: onComments == null
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              if (canChange)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: pending ? 'Cambio pedido: toca para verlo o retirarlo' : 'Pedir cambio a tu coach',
                  onPressed: () => onRequestChange!(s),
                  icon: Icon(pending ? Icons.hourglass_top : Icons.swap_horiz, size: 20, color: pending ? AppTheme.primary : null),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: count == 0 ? 'Comentar con tu coach' : '$count comentario${count == 1 ? '' : 's'}',
                onPressed: () => onComments!(date, title),
                icon: Badge(
                  isLabelVisible: count > 0,
                  backgroundColor: unread > 0 ? AppTheme.primary : AppTheme.darkGrey,
                  label: Text('$count'),
                  child: Icon(count == 0 ? Icons.add_comment_outlined : Icons.comment_outlined, size: 20),
                ),
              ),
            ]),
    );
  }
}

/// "Tu coach": grupo, mis ritmos y comentarios sin leer.
class _CoachCard extends StatelessWidget {
  final Map<String, dynamic> coach;
  final VoidCallback onOpen;
  const _CoachCard({required this.coach, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final unread = (coach['unread'] as num? ?? 0).toInt();
    final labels = ((coach['paces'] as Map?)?['labels'] as Map?) ?? const {};
    final paces = [
      if (labels['easy'] != null) 'Suave ${labels['easy']}',
      if (labels['threshold'] != null) 'Tempo ${labels['threshold']}',
      if (labels['interval'] != null) 'Series ${labels['interval']}',
      if (labels['marathon'] != null) 'Carrera ${labels['marathon']}',
    ];
    final note = (coach['paces'] as Map?)?['note']?.toString() ?? '';
    final changes = coach['changes'] as Map?;
    return RfCard(
      onTap: onOpen,
      color: unread > 0 ? AppTheme.primary.withValues(alpha: 0.12) : null,
      child: Row(children: [
        const Text('🧢', style: TextStyle(fontSize: 28)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              unread > 0 ? 'Tu coach te dejó $unread comentario${unread == 1 ? '' : 's'}' : 'Tu coach · ${coach['group']['name']}',
              style: AppTheme.titleMedium,
            ),
            Text(
              paces.isEmpty ? 'Toca 💬 en una sesión para contarle cómo te fue.' : '🎯 ${paces.join(' · ')} /km',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
            if (note.isNotEmpty) Text(note, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
            if (changes != null)
              Text('Cambios pedidos este mes: ${changes['used']}/${changes['limit']} · toca ⇄ en una sesión', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey, fontSize: 11)),
          ]),
        ),
        const Icon(Icons.chevron_right),
      ]),
    );
  }
}
