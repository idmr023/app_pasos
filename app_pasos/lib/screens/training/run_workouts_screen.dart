import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../utils/run_workout_format.dart';
import '../import/smart_import_screen.dart';
import '../run_features/rf_common.dart';
import 'gpx_upload_screen.dart';
import 'training_log_screen.dart';
import 'training_session_screen.dart';

const _typeIcons = <String, IconData>{
  'easy': Icons.directions_run,
  'long': Icons.route,
  'tempo': Icons.speed,
  'intervals': Icons.repeat,
  'fartlek': Icons.shuffle,
  'hills': Icons.terrain,
  'recovery': Icons.spa_outlined,
  'race': Icons.emoji_events_outlined,
  'technique': Icons.accessibility_new,
  'other': Icons.more_horiz,
};

/// Rutinas de correr: plantillas (rodaje, series, tempo…) que se registran
/// con un .gpx o a mano, y muestran cómo mejora el ritmo cada vez que se repiten.
class RunWorkoutsScreen extends StatefulWidget {
  const RunWorkoutsScreen({super.key});

  @override
  State<RunWorkoutsScreen> createState() => _RunWorkoutsScreenState();
}

class _RunWorkoutsScreenState extends State<RunWorkoutsScreen> {
  final _key = GlobalKey<LoadBuilderState<List<Map<String, dynamic>>>>();

  Future<List<Map<String, dynamic>>> _load() async {
    final r = await RunFeaturesApi.instance.get('/run-workouts');
    return (r['workouts'] as List? ?? []).cast<Map<String, dynamic>>();
  }

  Future<void> _create() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const RunWorkoutEditorScreen()));
    if (saved == true) _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rutinas de correr'),
        backgroundColor: AppTheme.surface,
        foregroundColor: AppTheme.white,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Importar con tu IA',
            icon: const Icon(Icons.auto_awesome),
            onPressed: () async {
              final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const SmartImportScreen()));
              if (saved == true) _key.currentState?.reload();
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        backgroundColor: AppTheme.primary,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('Nueva', style: TextStyle(color: Colors.white)),
      ),
      body: LoadBuilder<List<Map<String, dynamic>>>(
        key: _key,
        load: _load,
        builder: (context, list, reload) {
          if (list.isEmpty) {
            return RfEmpty(
              icon: Icons.directions_run,
              title: 'Anota tus rutinas de correr',
              subtitle: 'Ej.: «Series 6×800» o «Rodaje 8K». Registra cada vez que la haces (con .gpx o a mano) y mira cómo mejora tu ritmo.',
              action: FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('Crear rutina')),
            );
          }
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, i) => _card(list[i], reload),
            ),
          );
        },
      ),
    );
  }

  Widget _card(Map<String, dynamic> w, Future<void> Function() reload) {
    final est = (w['estimate'] as Map?)?.cast<String, dynamic>() ?? {};
    final times = (w['timesDone'] as num?) ?? 0;
    return RfCard(
      onTap: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => RunWorkoutDetailScreen(workoutId: w['_id'].toString())));
        reload();
      },
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(
          backgroundColor: AppTheme.primary.withValues(alpha: 0.15),
          child: Icon(_typeIcons[w['type']] ?? Icons.directions_run, color: AppTheme.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(w['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 2),
            Text(w['summary']?.toString() ?? '', style: TextStyle(fontSize: 13, color: AppTheme.white.withValues(alpha: 0.75))),
            const SizedBox(height: 6),
            Text(
              [
                runWorkoutTypes[w['type']] ?? '',
                '≈ ${est['km'] ?? '?'} km · ${est['min'] ?? '?'} min',
                times == 0 ? 'sin registros' : '×$times${w['lastDone'] != null ? ' · última ${fmtDay(w['lastDone'])}' : ''}',
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: AppTheme.white.withValues(alpha: 0.5)),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Detalle: pasos, tendencia, gráfico de ritmo e historial; registrar o editar.
class RunWorkoutDetailScreen extends StatefulWidget {
  final String workoutId;
  const RunWorkoutDetailScreen({super.key, required this.workoutId});

  @override
  State<RunWorkoutDetailScreen> createState() => _RunWorkoutDetailScreenState();
}

class _RunWorkoutDetailScreenState extends State<RunWorkoutDetailScreen> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();

  Future<Map<String, dynamic>> _load() => RunFeaturesApi.instance.get('/run-workouts/${widget.workoutId}');

  Future<void> _go(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    _key.currentState?.reload();
  }

  Future<void> _delete(Map<String, dynamic> w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Eliminar rutina?'),
        content: Text('«${w['name']}» se borra. Las sesiones registradas se quedan en Entrenamiento.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Eliminar', style: TextStyle(color: AppTheme.error))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await RunFeaturesApi.instance.delete('/run-workouts/${widget.workoutId}');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return LoadBuilder<Map<String, dynamic>>(
      key: _key,
      load: _load,
      builder: (context, data, reload) {
        final w = (data['workout'] as Map).cast<String, dynamic>();
        final history = (data['history'] as List? ?? []).cast<Map<String, dynamic>>();
        final trend = (data['trend'] as Map?)?.cast<String, dynamic>();
        final steps = (w['steps'] as List? ?? []).map((s) => RunStep.fromJson((s as Map).cast<String, dynamic>())).toList();
        final est = (w['estimate'] as Map?)?.cast<String, dynamic>() ?? {};
        return Scaffold(
          appBar: AppBar(
            title: Text(w['name'].toString()),
            backgroundColor: AppTheme.surface,
            foregroundColor: AppTheme.white,
            elevation: 0,
            actions: [
              IconButton(
                tooltip: 'Editar',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _go(RunWorkoutEditorScreen(initial: w)),
              ),
              IconButton(tooltip: 'Eliminar', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(w)),
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _go(GpxUploadScreen(runWorkoutId: widget.workoutId)),
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Subir .gpx'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _go(TrainingLogScreen(runWorkoutId: widget.workoutId, runWorkoutName: w['name'].toString())),
                    icon: const Icon(Icons.edit_note),
                    label: const Text('A mano'),
                  ),
                ),
              ]),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              RfCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${runWorkoutTypes[w['type']] ?? ''} · ≈ ${est['km'] ?? '?'} km · ${est['min'] ?? '?'} min',
                    style: TextStyle(color: AppTheme.white.withValues(alpha: 0.6)),
                  ),
                  const SizedBox(height: 8),
                  for (final s in steps) _stepLine(s),
                  if ((w['notes'] ?? '').toString().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(w['notes'].toString(), style: TextStyle(fontStyle: FontStyle.italic, color: AppTheme.white.withValues(alpha: 0.7))),
                  ],
                ]),
              ),
              const SizedBox(height: 16),
              const RfSectionTitle('Progreso'),
              if (trend != null)
                RfCard(
                  color: AppTheme.primary.withValues(alpha: 0.12),
                  child: Text(trend['text'].toString(), style: const TextStyle(fontSize: 15)),
                )
              else
                Text(
                  history.isEmpty
                      ? 'Aún no la registras. Súbele un .gpx o anótala a mano.'
                      : 'Hazla al menos 2 veces para ver la tendencia.',
                  style: TextStyle(color: AppTheme.white.withValues(alpha: 0.6)),
                ),
              if (history.where((h) => h['paceMinKm'] != null).length >= 2) ...[
                const SizedBox(height: 12),
                SizedBox(height: 180, child: _PaceChart(history: history)),
              ],
              const SizedBox(height: 16),
              if (history.isNotEmpty) RfSectionTitle('Historial (${history.length})'),
              for (final h in history.reversed) _historyTile(h),
            ]),
          ),
        );
      },
    );
  }

  Widget _stepLine(RunStep s) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.only(top: 6, right: 8),
          decoration: BoxDecoration(color: _kindColor(s.kind), shape: BoxShape.circle),
        ),
        Expanded(
          child: Text(
            '${runStepKinds[s.kind]}: ${summarizeRunSteps([s])}${s.note.isNotEmpty ? ' — ${s.note}' : ''}',
          ),
        ),
      ]),
    );
  }

  Widget _historyTile(Map<String, dynamic> h) {
    final feeling = (h['feeling'] as num?)?.toInt();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(h['source'] == 'gpx' ? Icons.route : (h['source'] == 'strava' ? Icons.sync : Icons.edit_note)),
      title: Text('${fmtDay(h['date'])} · ${fmtKm(h['km'] as num?, decimals: 2)}'),
      subtitle: Text([
        '${fmtPaceMinKm(h['paceMinKm'] as num?)}/km',
        if (h['avgHr'] != null) '${(h['avgHr'] as num).round()} ppm',
        if (h['rpe'] != null) 'RPE ${h['rpe']}',
        if (feeling != null && feeling >= 1 && feeling <= 5) const ['😫', '😕', '😐', '🙂', '🤩'][feeling - 1],
      ].join(' · ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _go(TrainingSessionScreen(sessionId: h['_id'].toString())),
    );
  }
}

Color _kindColor(String kind) => switch (kind) {
      'warmup' => AppTheme.gold,
      'interval' => AppTheme.secondary,
      'cooldown' => AppTheme.tertiary,
      _ => AppTheme.primary,
    };

/// Ritmo de cada vez (abajo = más rápido, por eso el eje va invertido).
class _PaceChart extends StatelessWidget {
  final List<Map<String, dynamic>> history;
  const _PaceChart({required this.history});

  @override
  Widget build(BuildContext context) {
    final pts = history.where((h) => h['paceMinKm'] != null).toList();
    final spots = [for (var i = 0; i < pts.length; i++) FlSpot(i.toDouble(), -(pts[i]['paceMinKm'] as num).toDouble())];
    final ys = spots.map((s) => s.y);
    final minY = ys.reduce((a, b) => a < b ? a : b) - 0.25;
    final maxY = ys.reduce((a, b) => a > b ? a : b) + 0.25;
    return LineChart(LineChartData(
      minY: minY,
      maxY: maxY,
      gridData: const FlGridData(show: false),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            interval: 1,
            reservedSize: 22,
            getTitlesWidget: (v, meta) {
              final i = v.round();
              if (i < 0 || i >= pts.length || v != i.toDouble()) return const SizedBox.shrink();
              if (pts.length > 6 && i % (pts.length ~/ 6 + 1) != 0 && i != pts.length - 1) return const SizedBox.shrink();
              return Text(fmtDay(pts[i]['date']), style: const TextStyle(fontSize: 9, color: AppTheme.grey));
            },
          ),
        ),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 36,
            getTitlesWidget: (v, meta) {
              if (v == meta.min || v == meta.max) return const SizedBox.shrink();
              return Text(fmtPaceMinKm(-v), style: const TextStyle(fontSize: 10, color: AppTheme.grey));
            },
          ),
        ),
      ),
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipItems: (items) => items
              .map((it) => LineTooltipItem('${fmtPaceMinKm(-it.y)}/km', const TextStyle(color: Colors.white, fontSize: 12)))
              .toList(),
        ),
      ),
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: true,
          preventCurveOverShooting: true,
          color: AppTheme.secondary,
          barWidth: 3,
          dotData: const FlDotData(show: true),
          belowBarData: BarAreaData(show: true, color: AppTheme.secondary.withValues(alpha: 0.1)),
        ),
      ],
    ));
  }
}

/// Crear o editar una rutina de correr paso a paso.
class RunWorkoutEditorScreen extends StatefulWidget {
  final Map<String, dynamic>? initial;
  const RunWorkoutEditorScreen({super.key, this.initial});

  @override
  State<RunWorkoutEditorScreen> createState() => _RunWorkoutEditorScreenState();
}

class _RunWorkoutEditorScreenState extends State<RunWorkoutEditorScreen> {
  late final _name = TextEditingController(text: widget.initial?['name']?.toString() ?? '');
  late final _notes = TextEditingController(text: widget.initial?['notes']?.toString() ?? '');
  late String _type = widget.initial?['type']?.toString() ?? 'easy';
  late final List<RunStep> _steps = (widget.initial?['steps'] as List?)
          ?.map((s) => RunStep.fromJson((s as Map).cast<String, dynamic>()))
          .toList() ??
      [RunStep(kind: 'run', distanceKm: 8, target: 'suave')];
  bool _saving = false;

  bool get _editing => widget.initial != null;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// Plantillas rápidas para no empezar de cero.
  void _applyPreset(String preset) {
    setState(() {
      _steps.clear();
      switch (preset) {
        case 'series':
          _type = 'intervals';
          if (_name.text.isEmpty) _name.text = 'Series 6×800';
          _steps.addAll([
            RunStep(kind: 'warmup', durationMin: 15, target: 'suave'),
            RunStep(kind: 'interval', repeat: 6, distanceKm: 0.8, target: '4:30', restDurationMin: 2, restTarget: 'trote'),
            RunStep(kind: 'cooldown', durationMin: 10, target: 'suave'),
          ]);
        case 'tempo':
          _type = 'tempo';
          if (_name.text.isEmpty) _name.text = 'Tempo 20 min';
          _steps.addAll([
            RunStep(kind: 'warmup', durationMin: 15, target: 'suave'),
            RunStep(kind: 'run', durationMin: 20, target: 'umbral'),
            RunStep(kind: 'cooldown', durationMin: 10, target: 'suave'),
          ]);
        case 'long':
          _type = 'long';
          if (_name.text.isEmpty) _name.text = 'Fondo 18K';
          _steps.add(RunStep(kind: 'run', distanceKm: 18, target: 'conversacional'));
        default:
          _type = 'easy';
          if (_name.text.isEmpty) _name.text = 'Rodaje 8K';
          _steps.add(RunStep(kind: 'run', distanceKm: 8, target: 'suave'));
      }
    });
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return rfSnack(context, 'Ponle nombre a la rutina');
    if (_steps.isEmpty) return rfSnack(context, 'Agrega al menos un paso');
    if (_steps.any((s) => !s.isValid)) return rfSnack(context, 'Cada paso necesita distancia o tiempo');
    final body = {
      'name': _name.text.trim(),
      'type': _type,
      'notes': _notes.text.trim(),
      'steps': _steps.map((s) => s.toJson()).toList(),
    };
    setState(() => _saving = true);
    try {
      if (_editing) {
        await RunFeaturesApi.instance.put('/run-workouts/${widget.initial!['_id']}', body);
      } else {
        await RunFeaturesApi.instance.post('/run-workouts', body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editStep([int? index]) async {
    final step = await showModalBottomSheet<RunStep>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(4))),
      builder: (_) => _StepSheet(initial: index == null ? null : _steps[index]),
    );
    if (step == null) return;
    setState(() => index == null ? _steps.add(step) : _steps[index] = step);
  }

  @override
  Widget build(BuildContext context) {
    final est = estimateRunSteps(_steps);
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Editar rutina' : 'Nueva rutina de correr'),
        backgroundColor: AppTheme.surface,
        foregroundColor: AppTheme.white,
        elevation: 0,
        actions: [
          TextButton(onPressed: _saving ? null : _save, child: const Text('Guardar')),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!_editing) ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in const [('easy', 'Rodaje'), ('series', 'Series'), ('tempo', 'Tempo'), ('long', 'Fondo')])
              ActionChip(label: Text(p.$2), avatar: const Icon(Icons.bolt, size: 16), onPressed: () => _applyPreset(p.$1)),
          ]),
          const SizedBox(height: 12),
        ],
        TextField(controller: _name, maxLength: 60, decoration: const InputDecoration(labelText: 'Nombre')),
        DropdownButtonFormField<String>(
          initialValue: _type,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [for (final e in runWorkoutTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _type = v ?? 'easy'),
        ),
        const SizedBox(height: 16),
        RfSectionTitle('Pasos', trailing: Text('≈ ${est.km} km · ${est.min} min', style: const TextStyle(color: AppTheme.grey))),
        if (_steps.isEmpty) Text('Sin pasos', style: TextStyle(color: AppTheme.white.withValues(alpha: 0.5))),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorder: (a, b) => setState(() {
            if (b > a) b--;
            _steps.insert(b, _steps.removeAt(a));
          }),
          children: [
            for (var i = 0; i < _steps.length; i++)
              Card(
                key: ObjectKey(_steps[i]),
                color: AppTheme.surfaceAlt,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: ReorderableDragStartListener(index: i, child: Icon(Icons.drag_indicator, color: _kindColor(_steps[i].kind))),
                  title: Text(runStepKinds[_steps[i].kind] ?? _steps[i].kind),
                  subtitle: Text(summarizeRunSteps([_steps[i]])),
                  onTap: () => _editStep(i),
                  trailing: IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => setState(() => _steps.removeAt(i)),
                  ),
                ),
              ),
          ],
        ),
        TextButton.icon(onPressed: () => _editStep(), icon: const Icon(Icons.add), label: const Text('Agregar paso')),
        if (_steps.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(summarizeRunSteps(_steps), style: TextStyle(color: AppTheme.white.withValues(alpha: 0.7))),
        ],
        const SizedBox(height: 16),
        TextField(controller: _notes, maxLines: 3, maxLength: 500, decoration: const InputDecoration(labelText: 'Notas (opcional)')),
      ]),
    );
  }
}

/// Formulario de un paso: tipo, repeticiones, distancia o tiempo, ritmo y recuperación.
class _StepSheet extends StatefulWidget {
  final RunStep? initial;
  const _StepSheet({this.initial});

  @override
  State<_StepSheet> createState() => _StepSheetState();
}

class _StepSheetState extends State<_StepSheet> {
  late String _kind = widget.initial?.kind ?? 'run';
  late bool _byDistance = widget.initial == null || widget.initial!.distanceKm != null;
  late bool _restByDistance = widget.initial?.restDistanceKm != null;
  late final _repeat = TextEditingController(text: '${widget.initial?.repeat ?? 6}');
  late final _amount = TextEditingController(text: _initialAmount());
  late final _target = TextEditingController(text: widget.initial?.target ?? '');
  late final _rest = TextEditingController(
    text: _num(widget.initial?.restDistanceKm != null ? widget.initial!.restDistanceKm! * 1000 : widget.initial?.restDurationMin),
  );
  late final _restTarget = TextEditingController(text: widget.initial?.restTarget ?? '');
  late final _note = TextEditingController(text: widget.initial?.note ?? '');

  String _initialAmount() {
    final s = widget.initial;
    if (s == null) return '';
    if (s.distanceKm != null) return _num(s.isInterval ? s.distanceKm! * 1000 : s.distanceKm);
    return _num(s.durationMin);
  }

  static String _num(double? v) {
    if (v == null) return '';
    return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  }

  static double? _parse(String t) => double.tryParse(t.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    for (final c in [_repeat, _amount, _target, _rest, _restTarget, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    final amount = _parse(_amount.text);
    if (amount == null || amount <= 0) {
      rfSnack(context, 'Pon la distancia o el tiempo');
      return;
    }
    final interval = _kind == 'interval';
    // En series la distancia se escribe en metros (800), en el resto en km (8).
    final distKm = _byDistance ? (interval ? amount / 1000 : amount) : null;
    final rest = interval ? _parse(_rest.text) : null;
    Navigator.pop(
      context,
      RunStep(
        kind: _kind,
        repeat: interval ? (int.tryParse(_repeat.text) ?? 1).clamp(1, 50) : 1,
        distanceKm: distKm,
        durationMin: _byDistance ? null : amount,
        target: _target.text,
        restDistanceKm: rest != null && _restByDistance ? rest / 1000 : null,
        restDurationMin: rest != null && !_restByDistance ? rest : null,
        restTarget: interval ? _restTarget.text : '',
        note: _note.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final interval = _kind == 'interval';
    final unit = _byDistance ? (interval ? 'm' : 'km') : 'min';
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 8, children: [
            for (final e in runStepKinds.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: _kind == e.key,
                onSelected: (_) => setState(() {
                  // Al pasar de km a metros (o al revés) no se reinterpreta el número escrito.
                  _kind = e.key;
                }),
              ),
          ]),
          const SizedBox(height: 12),
          if (interval)
            TextField(
              controller: _repeat,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Repeticiones', suffixText: '×'),
            ),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _amount,
                autofocus: widget.initial == null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: _byDistance ? 'Distancia' : 'Tiempo', suffixText: unit),
              ),
            ),
            const SizedBox(width: 12),
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: true, label: Text('Dist.')), ButtonSegment(value: false, label: Text('Tiempo'))],
              selected: {_byDistance},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _byDistance = s.first),
            ),
          ]),
          TextField(
            controller: _target,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Ritmo u objetivo', hintText: '4:30, suave, Z2, umbral…'),
          ),
          if (interval) ...[
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _rest,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'Recuperación', suffixText: _restByDistance ? 'm' : 'min'),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<bool>(
                segments: const [ButtonSegment(value: true, label: Text('m')), ButtonSegment(value: false, label: Text('min'))],
                selected: {_restByDistance},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _restByDistance = s.first),
              ),
            ]),
            TextField(controller: _restTarget, maxLength: 40, decoration: const InputDecoration(labelText: 'Cómo recuperar', hintText: 'trote, caminando, parado')),
          ],
          TextField(controller: _note, maxLength: 120, decoration: const InputDecoration(labelText: 'Nota (opcional)')),
          const SizedBox(height: 8),
          FilledButton(onPressed: _done, child: const Text('Listo')),
        ]),
      ),
    );
  }
}
