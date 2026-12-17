import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../run_features/rf_common.dart';
import 'coach_common.dart';
import 'runner_profile_screen.dart' show injuryTitle;

/// Check-in del domingo: la app junta sola Entrenamiento, sesiones, Mi
/// progreso, km vs plan y zapatillas; el corredor pone dolor, sueño, salud y
/// las carreras de la semana siguiente. El coach responde con el veredicto.
class WeeklyCheckinScreen extends StatefulWidget {
  final String? weekStart;
  const WeeklyCheckinScreen({super.key, this.weekStart});

  @override
  State<WeeklyCheckinScreen> createState() => _WeeklyCheckinScreenState();
}

class _WeeklyCheckinScreenState extends State<WeeklyCheckinScreen> {
  final _api = RunFeaturesApi.instance;
  late String _week = widget.weekStart ?? mondayKey(DateTime.now());
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _injuries = [];
  String? _error;
  bool _sending = false;

  // Formulario
  final Map<String, Map<String, dynamic>> _pains = {}; // injuryId|label → {level, changesGait, days}
  double? _sleep;
  bool _fever = false;
  bool _belowNeck = false;
  final List<Map<String, dynamic>> _events = [];
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _data = null;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _api.get('/coach/weekly', {'week': _week, 'tz': '${RunFeaturesApi.tzOffsetMin}'}),
        _api.get('/coach/profile'),
      ]);
      final d = results[0];
      final profile = results[1]['profile'] as Map?;
      _injuries = [
        for (final i in (profile?['injuries'] as List? ?? const []))
          if ((i as Map)['status'] != 'resolved') Map<String, dynamic>.from(i),
      ];
      _fillForm(d['checkin'] as Map?, profile);
      setState(() => _data = Map<String, dynamic>.from(d));
    } catch (e) {
      setState(() => _error = rfError(e));
    }
  }

  void _fillForm(Map? c, Map? profile) {
    _pains.clear();
    for (final i in _injuries) {
      _pains[i['_id'].toString()] = {'injuryId': i['_id'], 'label': injuryTitle(i), 'level': 0, 'changesGait': false, 'days': 0};
    }
    for (final p in (c?['pains'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(p as Map);
      final key = (m['injuryId'] ?? m['label']).toString();
      _pains[key] = {..._pains[key] ?? {}, ...m};
    }
    _sleep = (c?['sleepAvg'] as num?)?.toDouble() ?? (profile?['sleepHours'] as num?)?.toDouble();
    _fever = c?['sick']?['fever'] == true;
    _belowNeck = c?['sick']?['belowNeck'] == true;
    _events
      ..clear()
      ..addAll([for (final e in (c?['nextEvents'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)]);
    _notes.text = c?['notes']?.toString() ?? '';
  }

  void _moveWeek(int delta) {
    final d = DateTime.parse(_week).add(Duration(days: 7 * delta));
    if (d.isAfter(DateTime.now())) return;
    _week = mondayKey(d);
    _load();
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final d = await _api.post('/coach/weekly', {
        'weekStart': _week,
        'tzOffsetMin': RunFeaturesApi.tzOffsetMin,
        'pains': _pains.values.toList(),
        'sleepAvg': _sleep,
        'sick': {'fever': _fever, 'belowNeck': _belowNeck},
        'nextEvents': _events,
        'notes': _notes.text.trim(),
      });
      setState(() => _data = {...?_data, ...d});
      if (mounted) {
        await showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: AppTheme.surface,
          builder: (_) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.7,
            builder: (_, ctrl) => SingleChildScrollView(controller: ctrl, padding: const EdgeInsets.all(16), child: CoachReplyCard(verdict: d['decision']?['verdict'], reply: d['reply'] ?? '')),
          ),
        );
      }
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _addEvent() async {
    final e = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _EventDialog(weekStart: _week));
    if (e != null) setState(() => _events.add(e));
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final weekDate = DateTime.parse(_week);
    final canNext = weekDate.add(const Duration(days: 7)).isBefore(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Check-in del domingo')),
      body: d == null
          ? (_error != null ? RfEmpty(icon: Icons.event_busy, title: _error!, action: OutlinedButton(onPressed: _load, child: const Text('Reintentar'))) : const Center(child: CircularProgressIndicator()))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
              children: [
                Row(children: [
                  IconButton(tooltip: 'Semana anterior', onPressed: () => _moveWeek(-1), icon: const Icon(Icons.chevron_left)),
                  Expanded(
                    child: Text(
                      'Semana del ${fmtDay(weekDate)} al ${fmtDay(weekDate.add(const Duration(days: 6)))}',
                      textAlign: TextAlign.center,
                      style: AppTheme.titleMedium,
                    ),
                  ),
                  IconButton(tooltip: 'Semana siguiente', onPressed: canNext ? () => _moveWeek(1) : null, icon: const Icon(Icons.chevron_right)),
                ]),
                if (d['hasProfile'] == false)
                  RfCard(
                    color: AppTheme.gold.withValues(alpha: 0.15),
                    child: Text('Completa tu perfil de corredor (lesiones, FC suave, semana tipo) para que el coach decida con tus datos.', style: AppTheme.bodySmall),
                  ),
                const SizedBox(height: 8),
                if (d['reply'] != null && d['checkin'] != null) CoachReplyCard(verdict: d['decision']?['verdict'], reply: d['reply']),
                SnapshotView(snapshot: Map<String, dynamic>.from(d['snapshot'] as Map)),
                const SectionTitle('6. Cómo estás', hint: 'Si falta un dato, el coach trabaja con lo que haya.'),
                if (_injuries.isEmpty && _pains.isEmpty)
                  Text('No tienes lesiones registradas. Agrégalas en tu perfil para seguir su dolor semana a semana.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                for (final entry in _pains.entries) _PainInput(data: entry.value, onChanged: () => setState(() {})),
                const SizedBox(height: 8),
                Row(children: [
                  const Icon(Icons.bedtime, color: AppTheme.primary),
                  const SizedBox(width: 8),
                  Text('Sueño promedio: ${_sleep == null ? '—' : '${_sleep!.toStringAsFixed(1)} h'}', style: AppTheme.bodyMedium),
                ]),
                Slider(value: (_sleep ?? 6).clamp(2, 10), min: 2, max: 10, divisions: 16, label: '${(_sleep ?? 6).toStringAsFixed(1)} h', onChanged: (v) => setState(() => _sleep = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Fiebre'), value: _fever, onChanged: (v) => setState(() => _fever = v)),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Síntomas del cuello para abajo'),
                  subtitle: const Text('Pecho, tos con flema, dolor muscular general, estómago'),
                  value: _belowNeck,
                  onChanged: (v) => setState(() => _belowNeck = v),
                ),
                const SectionTitle('Carreras o eventos de la semana siguiente'),
                for (final e in _events)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Text(e['kind'] == 'trail' ? '⛰️' : '🏁', style: const TextStyle(fontSize: 22)),
                    title: Text('${e['name']} · ${e['km'] ?? '—'} km'),
                    subtitle: Text(fmtDay(e['date'])),
                    trailing: IconButton(tooltip: 'Quitar', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _events.remove(e))),
                  ),
                OutlinedButton.icon(onPressed: _addEvent, icon: const Icon(Icons.add), label: const Text('Agregar carrera o evento')),
                const SizedBox(height: 12),
                TextField(controller: _notes, maxLines: 3, decoration: const InputDecoration(labelText: 'Notas (opcional)', hintText: 'Cómo te sentiste, qué pasó en la semana…')),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _sending ? null : _send,
                  icon: _sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sports_score),
                  label: Text(d['checkin'] == null ? 'Pedir veredicto del coach' : 'Actualizar veredicto'),
                ),
              ],
            ),
    );
  }
}

class _PainInput extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback onChanged;
  const _PainInput({required this.data, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final level = (data['level'] as num?)?.toDouble() ?? 0;
    return RfCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('Dolor: ${data['label']}', style: AppTheme.titleMedium)),
            Text('${level.round()}/10', style: AppTheme.titleMedium.copyWith(color: painColor(level))),
          ]),
          Slider(
            value: level,
            max: 10,
            divisions: 10,
            activeColor: painColor(level),
            label: '${level.round()}',
            onChanged: (v) {
              data['level'] = v.round();
              onChanged();
            },
          ),
          if (level > 0) ...[
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Me cambia la pisada'),
              value: data['changesGait'] == true,
              onChanged: (v) {
                data['changesGait'] = v == true;
                onChanged();
              },
            ),
            Row(children: [
              const Text('Días con dolor esta semana:'),
              const Spacer(),
              DropdownButton<int>(
                value: (data['days'] as num?)?.toInt() ?? 0,
                items: [for (var i = 0; i <= 7; i++) DropdownMenuItem(value: i, child: Text('$i'))],
                onChanged: (v) {
                  data['days'] = v ?? 0;
                  onChanged();
                },
              ),
            ]),
          ],
          if (level >= 4 || data['changesGait'] == true || ((data['days'] as num?) ?? 0) > 3)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('🛑 Con esto se para de correr y se va al fisio.', style: AppTheme.bodySmall.copyWith(color: AppTheme.error, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}

/// Lo que la app junta sola (puntos 1–5 del reporte del domingo).
class SnapshotView extends StatelessWidget {
  final Map<String, dynamic> snapshot;
  const SnapshotView({super.key, required this.snapshot});

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final t = s['training'] as Map?;
    final sessions = (s['weekSessions'] as List? ?? const []).cast<Map>();
    final risk = s['injuryRisk'] as Map?;
    final shoes = (s['shoes'] as List? ?? const []).cast<Map>();
    final marathon = (t?['predictions'] as List? ?? const []).cast<Map>().where((p) => p['label'] == 'Maratón').firstOrNull;
    String n(dynamic v, [int d = 1]) => v == null ? '—' : (v as num).toStringAsFixed(d).replaceAll('.', ',');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('1. Entrenamiento', hint: 'Sesiones de Strava o manuales (Entrenamiento).'),
        if (t == null)
          Text('Sin sesiones de Entrenamiento esta semana. Importa de Strava en Explorar → Entrenamiento.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))
        else
          Wrap(spacing: 8, runSpacing: 8, children: [
            _Pill('ACWR', n(t['acwr'], 2), _acwrColor(t['acwr'] as num?)),
            _Pill('TSB', n(t['tsb']), _tsbColor(t['tsb'] as num?)),
            _Pill('CTL', n(t['ctl']), null),
            _Pill('ATL', n(t['atl']), null),
            _Pill('VDOT', n(t['vdot']), null),
            if (marathon != null) _Pill('Maratón (VDOT)', fmtSec(marathon['timeSec'] as num?), null),
          ]),
        if (t?['recommendation'] != null) ...[
          const SizedBox(height: 6),
          Text('App: ${t!['recommendation']['targetKm']} km la próxima semana. ${(t['recommendation']['reasons'] as List? ?? const []).take(1).join(' ')}', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
        ],
        const SectionTitle('2. Sesiones'),
        if (sessions.isEmpty) Text('Sin sesiones registradas.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
        for (final x in sessions)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '${fmtDay(x['date'])} · ${sessionTypeEs(x['type'] as String?)} · ${n(x['km'])} km · ${fmtPaceMin(x['paceMinKm'] as num?)}'
              '${x['avgHr'] != null ? ' · ${x['avgHr']} ppm' : ''}${x['rpe'] != null ? ' · RPE ${x['rpe']}' : ''}${x['feeling'] != null ? ' · sensación ${x['feeling']}/5' : ''}',
              style: AppTheme.bodySmall,
            ),
          ),
        const SectionTitle('3. Mi progreso', hint: 'Solo cuenta lo grabado con la app; si difiere, vale más Entrenamiento.'),
        Text('Riesgo de lesión: ${riskLabelEs(risk?['level'] as String?)}', style: AppTheme.bodyMedium),
        const SectionTitle('4. Km de la semana'),
        Text(
          'Hechos: ${n(s['kmDone'])} km${s['kmPlanned'] != null ? ' · la hoja decía ${n(s['kmPlanned'])} km' : ' · sin plan activo'}'
          '${s['kmTraining'] != null && s['kmApp'] != null && (s['kmApp'] as num) > 0 ? ' (app: ${n(s['kmApp'])} km)' : ''}',
          style: AppTheme.bodyMedium,
        ),
        const SectionTitle('5. Zapatillas'),
        if (shoes.isEmpty) Text('Sin zapatillas registradas (Explorar → Zapatillas).', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
        for (final z in shoes)
          Text(
            '${z['name']}: ${n(z['km'], 0)} km${(z['km'] as num) >= (z['limitKm'] as num? ?? 800) ? ' 🔴 cambio obligatorio' : (z['km'] as num) >= (z['warnKm'] as num? ?? 600) ? ' 🟠 cerca del límite' : ''}',
            style: AppTheme.bodyMedium,
          ),
      ],
    );
  }

  static Color? _acwrColor(num? v) => v == null ? null : (v > 1.5 ? AppTheme.error : v > 1.3 ? AppTheme.gold : v < 0.8 ? AppTheme.primary : AppTheme.tertiary);
  static Color? _tsbColor(num? v) => v == null ? null : (v < -30 ? AppTheme.error : v < -20 ? AppTheme.gold : AppTheme.tertiary);
}

class _Pill extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const _Pill(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: (color ?? AppTheme.surfaceAlt).withValues(alpha: color == null ? 1 : 0.18),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: color ?? AppTheme.border),
        ),
        child: Column(children: [
          Text(value, style: AppTheme.titleMedium.copyWith(color: color)),
          Text(label, style: AppTheme.bodySmall),
        ]),
      );
}

/// Respuesta del coach: veredicto, cambios día a día y una cosa a vigilar.
class CoachReplyCard extends StatelessWidget {
  final String? verdict;
  final String reply;
  const CoachReplyCard({super.key, required this.verdict, required this.reply});

  @override
  Widget build(BuildContext context) {
    final (label, color, emoji) = verdictStyle(verdict);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text('$emoji $label', style: AppTheme.titleLarge.copyWith(color: color)),
            const Spacer(),
            IconButton(
              tooltip: 'Copiar',
              icon: const Icon(Icons.copy, size: 20),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: reply));
                rfSnack(context, 'Copiado');
              },
            ),
            IconButton(tooltip: 'Compartir', icon: const Icon(Icons.share, size: 20), onPressed: () => Share.share(reply)),
          ]),
          SelectableText(reply, style: AppTheme.bodyMedium.copyWith(height: 1.4)),
        ],
      ),
    );
  }
}

class _EventDialog extends StatefulWidget {
  final String weekStart;
  const _EventDialog({required this.weekStart});

  @override
  State<_EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends State<_EventDialog> {
  final _name = TextEditingController();
  final _km = TextEditingController();
  String _kind = 'race';
  String? _date;

  @override
  Widget build(BuildContext context) {
    final next = DateTime.parse(widget.weekStart).add(const Duration(days: 7));
    return AlertDialog(
      title: const Text('Carrera o evento'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre', hintText: '10K Miraflores'), onChanged: (_) => setState(() {})),
        TextField(controller: _km, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Km', suffixText: 'km')),
        DropdownButtonFormField<String>(
          initialValue: _kind,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: const [
            DropdownMenuItem(value: 'race', child: Text('Carrera de calle')),
            DropdownMenuItem(value: 'trail', child: Text('Trail')),
            DropdownMenuItem(value: 'other', child: Text('Otro')),
          ],
          onChanged: (v) => setState(() => _kind = v ?? 'race'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_date == null ? 'Elige la fecha' : fmtDay(_date)),
          trailing: const Icon(Icons.edit_calendar),
          onTap: () async {
            final d = await showDatePicker(context: context, initialDate: next, firstDate: next, lastDate: next.add(const Duration(days: 6)));
            if (d != null) setState(() => _date = dateKey(d));
          },
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _date == null || _name.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                    'date': _date,
                    'name': _name.text.trim(),
                    'km': double.tryParse(_km.text.replaceAll(',', '.')),
                    'kind': _kind,
                  }),
          child: const Text('Agregar'),
        ),
      ],
    );
  }
}
