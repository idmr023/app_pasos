import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/coach_reminders.dart';
import '../../services/run_features_api.dart';
import '../run_features/plan_screen.dart';
import '../run_features/rf_common.dart';
import 'coach_common.dart';
import 'plan_import_screen.dart';
import 'runner_profile_screen.dart';
import 'weekly_checkin_screen.dart';

/// Hub del Coach de maratón: objetivo, check-in del domingo, perfil, hoja de
/// plan propia y bitácora del running (historial de check-ins).
class MarathonCoachScreen extends StatefulWidget {
  const MarathonCoachScreen({super.key});

  @override
  State<MarathonCoachScreen> createState() => _MarathonCoachScreenState();
}

class _MarathonCoachScreenState extends State<MarathonCoachScreen> {
  final _api = RunFeaturesApi.instance;
  Map<String, dynamic>? _profile;
  List<Map<String, dynamic>> _checkins = [];
  Map<String, dynamic>? _plan;
  List<Map<String, dynamic>> _days = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        _api.get('/coach/profile'),
        _api.get('/coach/checkins', {'limit': '30'}),
        _api.plan(),
        _api.get('/coach/days', {'limit': '14'}),
      ]);
      setState(() {
        _profile = r[0]['profile'] is Map ? Map<String, dynamic>.from(r[0]['profile'] as Map) : null;
        _checkins = [for (final c in (r[1]['checkins'] as List)) Map<String, dynamic>.from(c as Map)];
        _plan = r[2]['plan'] is Map ? Map<String, dynamic>.from(r[2]['plan'] as Map) : null;
        _days = [for (final d in (r[3]['days'] as List? ?? const [])) Map<String, dynamic>.from(d as Map)];
        _loading = false;
        _error = null;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = rfError(e);
      });
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    _load();
  }

  Future<void> _delete(Map c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Borrar este check-in?'),
        content: Text('Semana del ${fmtDay(c['weekStart'])}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _api.delete('/coach/checkins/${c['_id']}');
      _load();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final thisWeek = mondayKey(DateTime.now());
    final current = _checkins.where((c) => c['weekStart'] == thisWeek).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Coach de maratón'), actions: [
        if (CoachReminders.supported)
          IconButton(tooltip: 'Recordatorios', icon: const Icon(Icons.notifications_none), onPressed: () => showCoachReminderSettings(context)),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? RfEmpty(icon: Icons.sports_score, title: _error!, action: OutlinedButton(onPressed: _load, child: const Text('Reintentar')))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                    children: [
                      GoalHeader(profile: _profile, plan: _plan),
                      const SizedBox(height: 12),
                      _ActionCard(
                        emoji: '📝',
                        title: 'Check-in del domingo',
                        subtitle: current == null
                            ? 'Dolor, sueño y carreras de la semana que viene → veredicto y cambios día a día'
                            : 'Esta semana: ${verdictStyle(current['verdict'] as String?).$1} · toca para actualizar',
                        highlight: current == null && DateTime.now().weekday >= 6,
                        onTap: () => _open(const WeeklyCheckinScreen()),
                      ),
                      _ActionCard(
                        emoji: '🏃',
                        title: 'Mi perfil de corredor',
                        subtitle: _profile == null
                            ? 'Lesiones, FC suave, marcas, objetivo, ritmos y tu semana tipo'
                            : '${(_profile!['injuries'] as List? ?? const []).where((i) => (i as Map)['status'] != 'resolved').length} lesiones activas · ${(_profile!['marks'] as List? ?? const []).length} marcas',
                        onTap: () => _open(const RunnerProfileScreen()),
                      ),
                      _ActionCard(
                        emoji: '📋',
                        title: _plan?['source'] == 'imported' ? 'Mi hoja de plan (manda)' : 'Importar mi hoja de plan',
                        subtitle: _plan == null
                            ? 'Pega tu plan de una hoja de cálculo; o crea uno que respete tu semana'
                            : '${_plan!['source'] == 'imported' ? 'Tu hoja' : 'Plan automático'} · ${_plan!['progress']?['done'] ?? 0}/${_plan!['progress']?['total'] ?? 0} sesiones · ver calendario',
                        onTap: () => _open(_plan == null ? const PlanImportScreen() : const PlanScreen()),
                        trailing: _plan == null ? null : TextButton(onPressed: () => _open(const PlanImportScreen()), child: const Text('Importar')),
                      ),
                      const SectionTitle('Diario', hint: 'Lo que le contaste al coach en Inicio, día a día. Toca un día para ver qué te dijo.'),
                      if (_days.isEmpty)
                        Text('Cuando el coach te pregunte en Inicio "¿cómo te fue?", tus respuestas aparecen aquí.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))
                      else
                        DiaryStrip(days: _days),
                      const SectionTitle('Bitácora del running', hint: 'Cada check-in queda guardado: veredicto, km, dolor y sueño.'),
                      if (_checkins.isEmpty)
                        const RfEmpty(icon: Icons.menu_book, title: 'Aún no hay semanas registradas', subtitle: 'Haz tu primer check-in el domingo.')
                      else ...[
                        RunningLogChart(checkins: _checkins),
                        const SizedBox(height: 8),
                        for (final c in _checkins)
                          _LogTile(
                            checkin: c,
                            onTap: () => _open(WeeklyCheckinScreen(weekStart: c['weekStart'] as String)),
                            onLongPress: () => _delete(c),
                          ),
                      ],
                    ],
                  ),
                ),
    );
  }
}

/// Objetivo del perfil: carrera, fecha, semanas que faltan y meta.
class GoalHeader extends StatelessWidget {
  final Map<String, dynamic>? profile;
  final Map<String, dynamic>? plan;
  const GoalHeader({super.key, required this.profile, required this.plan});

  @override
  Widget build(BuildContext context) {
    final g = (profile?['goal'] as Map?) ?? const {};
    final raceName = (g['raceName'] as String?)?.isNotEmpty == true ? g['raceName'] as String : (plan?['raceName'] as String?) ?? '';
    final raceDate = DateTime.tryParse((g['raceDate'] ?? plan?['raceDate'] ?? '').toString());
    if (raceName.isEmpty && raceDate == null) {
      return RfCard(
        gradient: const LinearGradient(colors: [Color(0xFFFF6B35), Color(0xFFEF4444)]),
        child: Text('Cuéntale a tu coach quién eres y a qué carrera vas: completa tu perfil 👇', style: AppTheme.titleMedium),
      );
    }
    final today = DateTime.now();
    final days = raceDate == null ? null : DateTime(raceDate.year, raceDate.month, raceDate.day).difference(DateTime(today.year, today.month, today.day)).inDays;
    final target = g['targetMin'] != null ? '${g['targetMin']}${g['targetMax'] != null ? '–${g['targetMax']}' : ''}' : null;
    return RfCard(
      gradient: const LinearGradient(colors: [Color(0xFFFF6B35), Color(0xFFEF4444)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('🎯 OBJETIVO', style: AppTheme.bodySmall.copyWith(letterSpacing: 1.5, fontWeight: FontWeight.w800)),
            Text(raceName.isEmpty ? 'Mi carrera' : raceName, style: AppTheme.headlineMedium),
            if (raceDate != null) Text('${weekdayShort[raceDate.weekday - 1]} ${fmtDay(raceDate)} ${raceDate.year}', style: AppTheme.bodyMedium),
            if (target != null) Text('Meta: $target${(g['priority'] ?? '').toString().isNotEmpty ? ' · ${g['priority']}' : ''}', style: AppTheme.bodySmall),
          ]),
        ),
        if (days != null)
          Column(children: [
            Text(days >= 0 ? '${(days / 7).ceil()}' : '✓', style: AppTheme.displayMedium),
            Text(days >= 0 ? 'semanas\n($days días)' : 'terminada', style: AppTheme.bodySmall, textAlign: TextAlign.center),
          ]),
      ]),
    );
  }
}

class _ActionCard extends StatelessWidget {
  final String emoji;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlight;
  final Widget? trailing;
  const _ActionCard({required this.emoji, required this.title, required this.subtitle, required this.onTap, this.highlight = false, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: RfCard(
          onTap: onTap,
          color: highlight ? AppTheme.secondary.withValues(alpha: 0.15) : null,
          child: Row(children: [
            Text(emoji, style: const TextStyle(fontSize: 28)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: AppTheme.titleMedium),
                Text(subtitle, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              ]),
            ),
            trailing ?? const Icon(Icons.chevron_right),
          ]),
        ),
      );
}

class _LogTile extends StatelessWidget {
  final Map<String, dynamic> checkin;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  const _LogTile({required this.checkin, required this.onTap, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final c = checkin;
    final (label, color, emoji) = verdictStyle(c['verdict'] as String?);
    final pains = (c['pains'] as List? ?? const []).cast<Map>().where((p) => ((p['level'] as num?) ?? 0) > 0).toList();
    String n(dynamic v, [int d = 1]) => v == null ? '—' : (v as num).toStringAsFixed(d).replaceAll('.', ',');
    return Card(
      color: AppTheme.surface,
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        onTap: onTap,
        onLongPress: onLongPress,
        leading: Text(emoji, style: const TextStyle(fontSize: 24)),
        title: Row(children: [
          Text('Semana del ${fmtDay(c['weekStart'])}', style: AppTheme.titleMedium.copyWith(fontSize: 14)),
          const Spacer(),
          Text(label, style: AppTheme.bodySmall.copyWith(color: color, fontWeight: FontWeight.w800)),
        ]),
        subtitle: Text([
          '${n(c['kmDone'])}${c['kmPlanned'] != null ? '/${n(c['kmPlanned'])}' : ''} km',
          if (c['acwr'] != null) 'ACWR ${n(c['acwr'], 2)}',
          if (c['sleepAvg'] != null) '💤 ${n(c['sleepAvg'])} h',
          for (final p in pains) '${p['label']} ${p['level']}/10',
          if (c['sick']?['fever'] == true) '🤒 fiebre',
        ].join(' · ')),
      ),
    );
  }
}

/// Dolor (por lesión) y sueño semana a semana, en la misma escala 0–10.
class RunningLogChart extends StatelessWidget {
  final List<Map<String, dynamic>> checkins;
  const RunningLogChart({super.key, required this.checkins});

  static const _palette = [AppTheme.error, AppTheme.gold, Color(0xFFA855F7), Color(0xFF22D3EE)];

  @override
  Widget build(BuildContext context) {
    final weeks = [...checkins]..sort((a, b) => (a['weekStart'] as String).compareTo(b['weekStart'] as String));
    if (weeks.length < 2) return const SizedBox.shrink();
    final labels = <String>{};
    for (final c in weeks) {
      for (final p in (c['pains'] as List? ?? const [])) {
        labels.add((p as Map)['label']?.toString() ?? 'dolor');
      }
    }
    final painLines = <LineChartBarData>[];
    var k = 0;
    for (final l in labels.take(4)) {
      final spots = <FlSpot>[];
      for (var i = 0; i < weeks.length; i++) {
        final p = (weeks[i]['pains'] as List? ?? const []).cast<Map>().where((p) => (p['label']?.toString() ?? 'dolor') == l).firstOrNull;
        if (p != null) spots.add(FlSpot(i.toDouble(), ((p['level'] as num?) ?? 0).toDouble()));
      }
      painLines.add(LineChartBarData(spots: spots, color: _palette[k++ % _palette.length], barWidth: 3, dotData: const FlDotData(show: true)));
    }
    final sleep = [
      for (var i = 0; i < weeks.length; i++)
        if (weeks[i]['sleepAvg'] != null) FlSpot(i.toDouble(), (weeks[i]['sleepAvg'] as num).toDouble().clamp(0, 10).toDouble()),
    ];
    const axis = TextStyle(color: AppTheme.grey, fontSize: 10);
    return RfCard(
      padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Wrap(spacing: 10, children: [
            Text('Dolor y sueño', style: AppTheme.titleMedium),
            for (var i = 0; i < labels.take(4).length; i++) _Dot(_palette[i % _palette.length], labels.elementAt(i)),
            const _Dot(AppTheme.primary, 'sueño (h)'),
          ]),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 160,
          child: LineChart(LineChartData(
            minY: 0,
            maxY: 10,
            minX: 0,
            maxX: (weeks.length - 1).toDouble(),
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: 4,
              getDrawingHorizontalLine: (v) => FlLine(color: v == 4 ? AppTheme.error.withValues(alpha: 0.5) : Colors.white10, dashArray: const [4, 4]),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 22, interval: 2, getTitlesWidget: (v, _) => Text('${v.round()}', style: axis))),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 20,
                  interval: weeks.length > 8 ? 2 : 1,
                  getTitlesWidget: (v, _) {
                    final i = v.round();
                    return i < 0 || i >= weeks.length ? const SizedBox.shrink() : Text(fmtDay(weeks[i]['weekStart']), style: axis);
                  },
                ),
              ),
            ),
            lineBarsData: [
              ...painLines,
              if (sleep.isNotEmpty) LineChartBarData(spots: sleep, color: AppTheme.primary, barWidth: 2, dashArray: const [5, 4], dotData: const FlDotData(show: false)),
            ],
          )),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Text('Línea roja: dolor 4/10, se para y va al fisio.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
        ),
      ]),
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  final String text;
  const _Dot(this.color, this.text);

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(text, style: AppTheme.bodySmall),
      ]);
}

/// Últimos días del diario: una ficha por día con la cara, km y dolor.
class DiaryStrip extends StatelessWidget {
  final List<Map<String, dynamic>> days;
  const DiaryStrip({super.key, required this.days});

  static String faceOf(Map d) {
    if (d['status'] == 'skipped') return d['reason'] == 'sick' ? '🤒' : d['reason'] == 'pain' ? '🤕' : '❌';
    if (d['status'] == 'rest') return '😴';
    const faces = ['😫', '😕', '😐', '🙂', '🤩'];
    final f = (d['feeling'] as num?)?.toInt();
    return f == null || f < 1 || f > 5 ? '✅' : faces[f - 1];
  }

  @override
  Widget build(BuildContext context) {
    final list = [...days]..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    return SizedBox(
      height: 100,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        reverse: true,
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final d = list[list.length - 1 - i];
          final date = DateTime.tryParse(d['date'] as String? ?? '');
          final pain = (d['pain'] as Map?)?['level'] as num?;
          final km = (d['actual'] as Map?)?['km'] as num?;
          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => showModalBottomSheet(
              context: context,
              backgroundColor: AppTheme.surface,
              builder: (_) => Padding(
                padding: const EdgeInsets.all(20),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${faceOf(d)}  ${date == null ? d['date'] : '${weekdayShort[date.weekday - 1]} ${fmtDay(date)}'}', style: AppTheme.titleMedium),
                  if (d['planned']?['title'] != null)
                    Text('Tocaba: ${d['planned']['title']}${(d['planned']['km'] ?? 0) > 0 ? ' ${d['planned']['km']} km' : ''}', style: AppTheme.bodySmall),
                  if ((d['notes'] ?? '').toString().isNotEmpty) Text('Tú: ${d['notes']}', style: AppTheme.bodySmall),
                  const SizedBox(height: 10),
                  Text(d['reply']?.toString() ?? '', style: AppTheme.bodyMedium),
                ]),
              ),
            ),
            child: Container(
              width: 58,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(14)),
              child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(date == null ? '' : weekdayShort[date.weekday - 1], style: AppTheme.bodySmall.copyWith(fontSize: 10, color: AppTheme.grey)),
                Text(faceOf(d), style: const TextStyle(fontSize: 22)),
                Text(km != null && km > 0 ? '${km.toStringAsFixed(1).replaceAll('.', ',')} km' : (date == null ? '' : '${date.day}'), style: AppTheme.bodySmall.copyWith(fontSize: 10)),
                Container(
                  width: 18,
                  height: 4,
                  decoration: BoxDecoration(
                    color: pain == null || pain < 2 ? Colors.transparent : painColor(pain),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }
}
