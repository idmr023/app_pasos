import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../data/warmups.dart';
import '../../services/run_features_api.dart';
import '../../utils/run_workout_format.dart';
import '../gym/warmup_player_screen.dart';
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

const _sportIcons = <String, IconData>{
  'run': Icons.directions_run,
  'trail': Icons.terrain,
  'ride': Icons.directions_bike,
  'swim': Icons.pool,
};

String _sportOf(Map<String, dynamic> w) => (w['sport'] ?? 'run').toString();

/// "≈ 8 km · 50 min"; al nadar en metros.
String _fmtEstimate(Map<String, dynamic> est, String sport) {
  final km = est['km'] as num?;
  final dist = km == null ? '?' : (sport == 'swim' ? '${(km * 1000).round()} m' : '$km km');
  return '≈ $dist · ${est['min'] ?? '?'} min';
}

/// Nombre del tipo de rutina según el deporte ("Rodaje suave" no aplica al nadar).
String workoutTypeLabel(String? type, String sport) {
  if (type == 'easy') return switch (sport) { 'ride' => 'Rodada suave', 'swim' => 'Nado suave', _ => 'Rodaje suave' };
  if (type == 'hills' && sport == 'swim') return 'Fuerza';
  return runWorkoutTypes[type] ?? '';
}

/// Tipos que tienen sentido en cada deporte.
List<String> _typesFor(String sport) => sport == 'swim'
    ? const ['easy', 'long', 'tempo', 'intervals', 'technique', 'recovery', 'race', 'other']
    : runWorkoutTypes.keys.toList();

/// Rutinas de correr, trail, bici y natación: plantillas (rodaje, series,
/// tempo…) que se registran con un .gpx o a mano, y muestran cómo mejora el
/// ritmo (o la velocidad en bici) cada vez que se repiten.
class RunWorkoutsScreen extends StatefulWidget {
  /// Filtro inicial por deporte (null = todas).
  final String? sport;
  const RunWorkoutsScreen({super.key, this.sport});

  @override
  State<RunWorkoutsScreen> createState() => _RunWorkoutsScreenState();
}

class _RunWorkoutsScreenState extends State<RunWorkoutsScreen> {
  final _key = GlobalKey<LoadBuilderState<List<Map<String, dynamic>>>>();

  /// Filtro por deporte (null = todos).
  late String? _sport = widget.sport;

  Future<List<Map<String, dynamic>>> _load() async {
    final r = await RunFeaturesApi.instance.get(_sport == null ? '/run-workouts' : '/run-workouts?sport=$_sport');
    return (r['workouts'] as List? ?? []).cast<Map<String, dynamic>>();
  }

  Future<void> _create() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => RunWorkoutEditorScreen(sport: _sport ?? 'run')));
    if (saved == true) _key.currentState?.reload();
  }

  Widget _filters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(children: [
        for (final e in <String?, String>{null: 'Todas', ...runWorkoutSports}.entries)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              avatar: e.key == null ? null : Icon(_sportIcons[e.key], size: 16),
              label: Text(e.value),
              selected: _sport == e.key,
              onSelected: (_) {
                setState(() => _sport = e.key);
                _key.currentState?.reload();
              },
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rutinas: correr, bici, nado'),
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
      body: Column(children: [
        _filters(),
        Expanded(
          child: LoadBuilder<List<Map<String, dynamic>>>(
            key: _key,
            load: _load,
            builder: (context, list, reload) {
              if (list.isEmpty) {
                return RfEmpty(
                  icon: _sportIcons[_sport] ?? Icons.directions_run,
                  title: _sport == null ? 'Anota tus rutinas' : 'Sin rutinas de ${runWorkoutSports[_sport]!.toLowerCase()}',
                  subtitle: 'Ej.: «Series 6×800», «Rodada 2 h en Z2» o «Nado 8×100». Registra cada vez que la haces '
                      '(con .gpx o a mano) y mira cómo mejoras.',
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
        ),
      ]),
    );
  }

  Widget _card(Map<String, dynamic> w, Future<void> Function() reload) {
    final est = (w['estimate'] as Map?)?.cast<String, dynamic>() ?? {};
    final times = (w['timesDone'] as num?) ?? 0;
    final sport = _sportOf(w);
    return RfCard(
      onTap: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => RunWorkoutDetailScreen(workoutId: w['_id'].toString())));
        reload();
      },
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(
          backgroundColor: AppTheme.primary.withValues(alpha: 0.15),
          child: Icon(
            sport == 'run' ? (_typeIcons[w['type']] ?? Icons.directions_run) : (_sportIcons[sport] ?? Icons.directions_run),
            color: AppTheme.primary,
          ),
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
                if (sport != 'run') runWorkoutSports[sport] ?? sport,
                workoutTypeLabel(w['type']?.toString(), sport),
                _fmtEstimate(est, sport),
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
        final sport = _sportOf(w);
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
                    label: const Text('Subir actividad'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _go(TrainingLogScreen(
                      runWorkoutId: widget.workoutId,
                      runWorkoutName: w['name'].toString(),
                      sport: sport,
                    )),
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
                    [
                      runWorkoutSports[sport] ?? sport,
                      workoutTypeLabel(w['type']?.toString(), sport),
                      if (w['poolLengthM'] != null) 'Piscina ${w['poolLengthM']} m',
                      _fmtEstimate(est, sport),
                    ].join(' · '),
                    style: TextStyle(color: AppTheme.white.withValues(alpha: 0.6)),
                  ),
                  const SizedBox(height: 8),
                  for (final s in steps) _stepLine(s, sport),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    icon: const Icon(Icons.self_improvement, size: 18),
                    label: Text('Calentamiento: ${warmupForSport(sport).title.toLowerCase()} (~${warmupForSport(sport).minutes} min)'),
                    onPressed: () => _go(WarmupPlayerScreen(warmup: warmupForSport(sport))),
                  ),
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
                SizedBox(height: 180, child: _PaceChart(history: history, sport: sport)),
              ],
              const SizedBox(height: 16),
              if (history.isNotEmpty) RfSectionTitle('Historial (${history.length})'),
              for (final h in history.reversed) _historyTile(h, sport),
            ]),
          ),
        );
      },
    );
  }

  Widget _stepLine(RunStep s, String sport) {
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
            '${runStepKinds[s.kind]}: ${summarizeRunSteps([s], sport: sport)}${s.note.isNotEmpty ? ' — ${s.note}' : ''}',
          ),
        ),
      ]),
    );
  }

  Widget _historyTile(Map<String, dynamic> h, String sport) {
    final feeling = (h['feeling'] as num?)?.toInt();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(h['source'] == 'gpx' ? Icons.route : (h['source'] == 'strava' ? Icons.sync : Icons.edit_note)),
      title: Text('${fmtDay(h['date'])} · ${sport == 'swim' ? '${(((h['km'] as num?) ?? 0) * 1000).round()} m' : fmtKm(h['km'] as num?, decimals: 2)}'),
      subtitle: Text([
        fmtSportPace(h['paceMinKm'] as num?, sport),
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
      'drill' => AppTheme.grey,
      _ => AppTheme.primary,
    };

/// Ritmo de cada vez (abajo = más rápido, por eso el eje va invertido). En
/// bici es la velocidad (arriba = más rápido); al nadar, el ritmo por 100 m.
class _PaceChart extends StatelessWidget {
  final List<Map<String, dynamic>> history;
  final String sport;
  const _PaceChart({required this.history, this.sport = 'run'});

  /// Valor del eje Y: más arriba = mejor.
  double _y(num paceMinKm) => switch (sport) {
        'ride' => 60 / paceMinKm,
        'swim' => -paceMinKm / 10,
        _ => -paceMinKm.toDouble(),
      };

  String _label(double y) => switch (sport) {
        'ride' => '${y.toStringAsFixed(1).replaceAll('.', ',')} km/h',
        'swim' => '${fmtPaceMinKm(-y)}/100 m',
        _ => '${fmtPaceMinKm(-y)}/km',
      };

  String _axis(double y) => switch (sport) {
        'ride' => y.toStringAsFixed(0),
        _ => fmtPaceMinKm(-y),
      };

  @override
  Widget build(BuildContext context) {
    final pts = history.where((h) => h['paceMinKm'] != null).toList();
    final spots = [for (var i = 0; i < pts.length; i++) FlSpot(i.toDouble(), _y(pts[i]['paceMinKm'] as num))];
    final ys = spots.map((s) => s.y);
    final pad = sport == 'ride' ? 1.0 : (sport == 'swim' ? 0.05 : 0.25);
    final minY = ys.reduce((a, b) => a < b ? a : b) - pad;
    final maxY = ys.reduce((a, b) => a > b ? a : b) + pad;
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
              return Text(fmtDay(pts[i]['date']), style: const TextStyle(fontSize: 11, color: AppTheme.grey));
            },
          ),
        ),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 36,
            getTitlesWidget: (v, meta) {
              if (v == meta.min || v == meta.max) return const SizedBox.shrink();
              return Text(_axis(v), style: const TextStyle(fontSize: 11, color: AppTheme.grey));
            },
          ),
        ),
      ),
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipItems: (items) => items
              .map((it) => LineTooltipItem(_label(it.y), const TextStyle(color: Colors.white, fontSize: 12)))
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

/// Plantilla rápida del editor: id, nombre del chip, tipo, nombre sugerido y pasos.
typedef _Preset = ({String id, String label, String type, String name, List<RunStep> Function() steps});

/// Plantillas por deporte para no empezar de cero.
List<_Preset> _presetsFor(String sport) => switch (sport) {
      'trail' => [
          (id: 'easy', label: 'Rodaje', type: 'easy', name: 'Trail 12K', steps: () => [RunStep(distanceKm: 12, target: 'suave', elevationGainM: 400)]),
          (
            id: 'hills',
            label: 'Cuestas',
            type: 'hills',
            name: 'Cuestas 8×2 min',
            steps: () => [
                  RunStep(kind: 'warmup', durationMin: 15, target: 'suave'),
                  RunStep(kind: 'interval', repeat: 8, durationMin: 2, target: 'fuerte subiendo', restDurationMin: 2, restTarget: 'bajando trote'),
                  RunStep(kind: 'cooldown', durationMin: 10, target: 'suave'),
                ]
          ),
          (id: 'long', label: 'Fondo', type: 'long', name: 'Fondo de montaña', steps: () => [RunStep(durationMin: 180, target: 'Z2', elevationGainM: 1200)]),
        ],
      'ride' => [
          (id: 'easy', label: 'Rodada Z2', type: 'easy', name: 'Rodada 1 h Z2', steps: () => [RunStep(durationMin: 60, target: 'Z2')]),
          (
            id: 'intervals',
            label: 'Series',
            type: 'intervals',
            name: 'Bici 5×4 min',
            steps: () => [
                  RunStep(kind: 'warmup', durationMin: 15, target: 'suave'),
                  RunStep(kind: 'interval', repeat: 5, durationMin: 4, target: 'Z4', restDurationMin: 3, restTarget: 'suave'),
                  RunStep(kind: 'cooldown', durationMin: 10, target: 'suave'),
                ]
          ),
          (id: 'long', label: 'Fondo', type: 'long', name: 'Fondo 3 h', steps: () => [RunStep(durationMin: 180, target: 'Z2', elevationGainM: 800)]),
          (
            id: 'hills',
            label: 'Subidas',
            type: 'hills',
            name: 'Subidas 4×8 min',
            steps: () => [
                  RunStep(kind: 'warmup', durationMin: 20, target: 'suave'),
                  RunStep(kind: 'interval', repeat: 4, durationMin: 8, target: 'Z4 sentado', restDurationMin: 5, restTarget: 'bajando'),
                  RunStep(kind: 'cooldown', durationMin: 10, target: 'suave'),
                ]
          ),
        ],
      'swim' => [
          (
            id: 'intervals',
            label: 'Series 8×100',
            type: 'intervals',
            name: 'Nado 8×100',
            steps: () => [
                  RunStep(kind: 'warmup', distanceKm: 0.3, stroke: 'free', target: 'suave'),
                  RunStep(kind: 'drill', distanceKm: 0.2, stroke: 'kick', equipment: ['board']),
                  RunStep(kind: 'interval', repeat: 8, distanceKm: 0.1, stroke: 'free', target: '1:50', sendOffSec: 130),
                  RunStep(kind: 'cooldown', distanceKm: 0.2, stroke: 'choice', target: 'suave'),
                ]
          ),
          (
            id: 'technique',
            label: 'Técnica',
            type: 'technique',
            name: 'Técnica de crol',
            steps: () => [
                  RunStep(kind: 'warmup', distanceKm: 0.2, stroke: 'free', target: 'suave'),
                  RunStep(kind: 'drill', distanceKm: 0.2, stroke: 'kick', equipment: ['board', 'fins']),
                  RunStep(kind: 'drill', distanceKm: 0.2, stroke: 'free', note: 'un brazo / respiración bilateral'),
                  RunStep(kind: 'interval', repeat: 4, distanceKm: 0.1, stroke: 'free', equipment: ['pull'], target: 'técnica', restDurationMin: 0.5),
                  RunStep(kind: 'cooldown', distanceKm: 0.1, stroke: 'back', target: 'suave'),
                ]
          ),
          (id: 'long', label: 'Continuo', type: 'long', name: 'Nado continuo 1500', steps: () => [RunStep(distanceKm: 1.5, stroke: 'free', target: 'suave')]),
        ],
      _ => [
          (id: 'easy', label: 'Rodaje', type: 'easy', name: 'Rodaje 8K', steps: () => [RunStep(distanceKm: 8, target: 'suave')]),
          (
            id: 'series',
            label: 'Series',
            type: 'intervals',
            name: 'Series 6×800',
            steps: () => [
                  RunStep(kind: 'warmup', durationMin: 15, target: 'suave'),
                  RunStep(kind: 'interval', repeat: 6, distanceKm: 0.8, target: '4:30', restDurationMin: 2, restTarget: 'trote'),
                  RunStep(kind: 'cooldown', durationMin: 10, target: 'suave'),
                ]
          ),
          (
            id: 'tempo',
            label: 'Tempo',
            type: 'tempo',
            name: 'Tempo 20 min',
            steps: () => [
                  RunStep(kind: 'warmup', durationMin: 15, target: 'suave'),
                  RunStep(durationMin: 20, target: 'umbral'),
                  RunStep(kind: 'cooldown', durationMin: 10, target: 'suave'),
                ]
          ),
          (id: 'long', label: 'Fondo', type: 'long', name: 'Fondo 18K', steps: () => [RunStep(distanceKm: 18, target: 'conversacional')]),
        ],
    };

/// Crear o editar una rutina de correr, trail, bici o natación paso a paso.
class RunWorkoutEditorScreen extends StatefulWidget {
  final Map<String, dynamic>? initial;

  /// Deporte con el que empieza una rutina nueva.
  final String sport;
  const RunWorkoutEditorScreen({super.key, this.initial, this.sport = 'run'});

  @override
  State<RunWorkoutEditorScreen> createState() => _RunWorkoutEditorScreenState();
}

class _RunWorkoutEditorScreenState extends State<RunWorkoutEditorScreen> {
  late final _name = TextEditingController(text: widget.initial?['name']?.toString() ?? '');
  late final _notes = TextEditingController(text: widget.initial?['notes']?.toString() ?? '');
  late String _sport = widget.initial == null ? widget.sport : _sportOf(widget.initial!);
  late String _type = widget.initial?['type']?.toString() ?? _presetsFor(_sport).first.type;
  late int? _pool = (widget.initial?['poolLengthM'] as num?)?.toInt() ?? (_sport == 'swim' ? 25 : null);
  late final List<RunStep> _steps = (widget.initial?['steps'] as List?)
          ?.map((s) => RunStep.fromJson((s as Map).cast<String, dynamic>()))
          .toList() ??
      _presetsFor(_sport).first.steps();
  bool _saving = false;

  /// Si el usuario ya tocó los pasos, cambiar de deporte no los reemplaza.
  bool _touched = false;

  /// Nombre que puso una plantilla (se reemplaza al elegir otra).
  String? _presetName;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    if (!_editing && _name.text.isEmpty) {
      _presetName = _presetsFor(_sport).first.name;
      _name.text = _presetName!;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _applyPreset(_Preset p) {
    setState(() {
      _type = p.type;
      if (_name.text.isEmpty || _name.text == _presetName) {
        _name.text = p.name;
        _presetName = p.name;
      }
      _steps
        ..clear()
        ..addAll(p.steps());
      _touched = false;
    });
  }

  void _setSport(String sport) {
    if (sport == _sport) return;
    setState(() {
      _sport = sport;
      _pool = sport == 'swim' ? (_pool ?? 25) : null;
      if (!_typesFor(sport).contains(_type)) _type = 'easy';
    });
    // Rutina nueva sin tocar: arranca con la primera plantilla del deporte.
    if (!_editing && !_touched) _applyPreset(_presetsFor(sport).first);
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return rfSnack(context, 'Ponle nombre a la rutina');
    if (_steps.isEmpty) return rfSnack(context, 'Agrega al menos un paso');
    if (_steps.any((s) => !s.isValid)) return rfSnack(context, 'Cada paso necesita distancia o tiempo');
    final body = {
      'name': _name.text.trim(),
      'sport': _sport,
      if (_sport == 'swim') 'poolLengthM': _pool,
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
      builder: (_) => _StepSheet(initial: index == null ? null : _steps[index], sport: _sport),
    );
    if (step == null) return;
    setState(() {
      _touched = true;
      index == null ? _steps.add(step) : _steps[index] = step;
    });
  }

  @override
  Widget build(BuildContext context) {
    final est = estimateRunSteps(_steps, sport: _sport);
    final dist = _sport == 'swim' ? '${(est.km * 1000).round()} m' : '${est.km} km';
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Editar rutina' : 'Nueva rutina'),
        backgroundColor: AppTheme.surface,
        foregroundColor: AppTheme.white,
        elevation: 0,
        actions: [
          TextButton(onPressed: _saving ? null : _save, child: const Text('Guardar')),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<String>(
          segments: [
            for (final e in runWorkoutSports.entries)
              ButtonSegment(value: e.key, icon: Icon(_sportIcons[e.key], size: 18), label: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          selected: {_sport},
          showSelectedIcon: false,
          onSelectionChanged: (v) => _setSport(v.first),
        ),
        const SizedBox(height: 12),
        if (!_editing) ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in _presetsFor(_sport))
              ActionChip(label: Text(p.label), avatar: const Icon(Icons.bolt, size: 16), onPressed: () => _applyPreset(p)),
          ]),
          const SizedBox(height: 12),
        ],
        TextField(controller: _name, maxLength: 60, decoration: const InputDecoration(labelText: 'Nombre')),
        DropdownButtonFormField<String>(
          key: ValueKey('type-$_sport-$_type'),
          initialValue: _type,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [for (final t in _typesFor(_sport)) DropdownMenuItem(value: t, child: Text(workoutTypeLabel(t, _sport)))],
          onChanged: (v) => setState(() => _type = v ?? 'easy'),
        ),
        if (_sport == 'swim') ...[
          const SizedBox(height: 12),
          Row(children: [
            const Text('Piscina'),
            const SizedBox(width: 12),
            SegmentedButton<int>(
              segments: const [ButtonSegment(value: 25, label: Text('25 m')), ButtonSegment(value: 50, label: Text('50 m'))],
              selected: {_pool ?? 25},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _pool = v.first),
            ),
          ]),
        ],
        const SizedBox(height: 16),
        RfSectionTitle('Pasos', trailing: Text('≈ $dist · ${est.min} min', style: const TextStyle(color: AppTheme.grey))),
        if (_steps.isEmpty) Text('Sin pasos', style: TextStyle(color: AppTheme.white.withValues(alpha: 0.5))),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorder: (a, b) => setState(() {
            if (b > a) b--;
            _steps.insert(b, _steps.removeAt(a));
            _touched = true;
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
                  subtitle: Text(summarizeRunSteps([_steps[i]], sport: _sport)),
                  onTap: () => _editStep(i),
                  trailing: IconButton(
                    tooltip: 'Quitar paso',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => setState(() {
                      _steps.removeAt(i);
                      _touched = true;
                    }),
                  ),
                ),
              ),
          ],
        ),
        TextButton.icon(onPressed: () => _editStep(), icon: const Icon(Icons.add), label: const Text('Agregar paso')),
        if (_steps.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(summarizeRunSteps(_steps, sport: _sport), style: TextStyle(color: AppTheme.white.withValues(alpha: 0.7))),
        ],
        const SizedBox(height: 16),
        TextField(controller: _notes, maxLines: 3, maxLength: 500, decoration: const InputDecoration(labelText: 'Notas (opcional)')),
      ]),
    );
  }
}

/// Formulario de un paso: tipo, repeticiones, distancia o tiempo, ritmo y
/// recuperación; más desnivel (trail y bici) o estilo, material y "sales
/// cada" (natación).
class _StepSheet extends StatefulWidget {
  final RunStep? initial;
  final String sport;
  const _StepSheet({this.initial, this.sport = 'run'});

  @override
  State<_StepSheet> createState() => _StepSheetState();
}

class _StepSheetState extends State<_StepSheet> {
  bool get _swim => widget.sport == 'swim';
  bool get _hasGain => widget.sport == 'trail' || widget.sport == 'ride';

  late String _kind = widget.initial?.kind ?? 'run';
  late bool _byDistance = widget.initial == null ? widget.sport != 'ride' : widget.initial!.distanceKm != null;
  late bool _restByDistance = widget.initial?.restDistanceKm != null;
  late String _stroke = widget.initial?.stroke ?? (_swim ? 'free' : '');
  late final Set<String> _equipment = {...?widget.initial?.equipment};
  late final _repeat = TextEditingController(text: '${widget.initial?.repeat ?? (_swim ? 8 : 6)}');
  late final _amount = TextEditingController(text: _initialAmount());
  late final _target = TextEditingController(text: widget.initial?.target ?? '');
  late final _rest = TextEditingController(text: _initialRest());
  late final _restTarget = TextEditingController(text: widget.initial?.restTarget ?? '');
  late final _note = TextEditingController(text: widget.initial?.note ?? '');
  late final _gain = TextEditingController(text: widget.initial?.elevationGainM?.toString() ?? '');
  late final _sendOff = TextEditingController(
    text: widget.initial?.sendOffSec == null ? '' : fmtClockSec(widget.initial!.sendOffSec!),
  );

  /// En series y al nadar la distancia va en metros (800); si no, en km (8).
  bool get _meters => _swim || _kind == 'interval';

  String _initialAmount() {
    final s = widget.initial;
    if (s == null) return '';
    if (s.distanceKm != null) return _num((_swim || s.isInterval) ? s.distanceKm! * 1000 : s.distanceKm);
    return _num(s.durationMin);
  }

  /// Al nadar la recuperación por tiempo va en segundos.
  String _initialRest() {
    final s = widget.initial;
    if (s == null) return '';
    if (s.restDistanceKm != null) return _num(s.restDistanceKm! * 1000);
    if (s.restDurationMin == null) return '';
    return _num(_swim ? (s.restDurationMin! * 60).roundToDouble() : s.restDurationMin);
  }

  static String _num(double? v) {
    if (v == null) return '';
    return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  }

  static double? _parse(String t) => double.tryParse(t.trim().replaceAll(',', '.'));

  /// "1:50" o "110" → 110 s.
  static int? _parseClock(String t) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(t.trim());
    if (m != null) return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
    final n = int.tryParse(t.trim());
    return n != null && n > 0 ? n : null;
  }

  @override
  void dispose() {
    for (final c in [_repeat, _amount, _target, _rest, _restTarget, _note, _gain, _sendOff]) {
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
    final distKm = _byDistance ? (_meters ? amount / 1000 : amount) : null;
    final rest = interval ? _parse(_rest.text) : null;
    final restMin = rest != null && !_restByDistance ? (_swim ? rest / 60 : rest) : null;
    Navigator.pop(
      context,
      RunStep(
        kind: _kind,
        repeat: interval ? (int.tryParse(_repeat.text) ?? 1).clamp(1, 50) : 1,
        distanceKm: distKm,
        durationMin: _byDistance ? null : amount,
        target: _target.text,
        restDistanceKm: rest != null && _restByDistance ? rest / 1000 : null,
        restDurationMin: restMin,
        restTarget: interval ? _restTarget.text : '',
        note: _note.text,
        elevationGainM: _hasGain ? _parse(_gain.text)?.round() : null,
        stroke: _swim ? _stroke : '',
        equipment: _swim ? _equipment.toList() : [],
        sendOffSec: _swim && interval ? _parseClock(_sendOff.text) : null,
      ),
    );
  }

  String get _targetHint => switch (widget.sport) {
        'ride' => '28 km/h, Z2, 200 W, RPE 7…',
        'swim' => '1:45 (por 100 m), suave, fuerte…',
        'trail' => 'suave, Z2, fuerte subiendo…',
        _ => '4:30, suave, Z2, umbral…',
      };

  @override
  Widget build(BuildContext context) {
    final interval = _kind == 'interval';
    final unit = _byDistance ? (_meters ? 'm' : 'km') : 'min';
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in stepKindsFor(widget.sport))
              ChoiceChip(
                label: Text(runStepKinds[k] ?? k),
                selected: _kind == k,
                // Al pasar de km a metros (o al revés) no se reinterpreta el número escrito.
                onSelected: (_) => setState(() => _kind = k),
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
          if (_swim) ...[
            const SizedBox(height: 12),
            Text('Estilo', style: TextStyle(color: AppTheme.white.withValues(alpha: 0.7))),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in swimStrokes.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: _stroke == e.key,
                  onSelected: (sel) => setState(() => _stroke = sel ? e.key : ''),
                ),
            ]),
            const SizedBox(height: 12),
            Text('Material', style: TextStyle(color: AppTheme.white.withValues(alpha: 0.7))),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in swimEquipment.entries)
                FilterChip(
                  label: Text(e.value),
                  selected: _equipment.contains(e.key),
                  onSelected: (sel) => setState(() => sel ? _equipment.add(e.key) : _equipment.remove(e.key)),
                ),
            ]),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: _target,
            maxLength: 40,
            decoration: InputDecoration(labelText: 'Ritmo u objetivo', hintText: _targetHint),
          ),
          if (_hasGain)
            TextField(
              controller: _gain,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Desnivel positivo (opcional)', suffixText: 'm D+'),
            ),
          if (interval && _swim)
            TextField(
              controller: _sendOff,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(
                labelText: 'Sales cada (opcional)',
                hintText: '2:00',
                helperText: 'Tiempo de cada repetición con el descanso incluido',
              ),
            ),
          if (interval) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _rest,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Recuperación',
                    suffixText: _restByDistance ? 'm' : (_swim ? 's' : 'min'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<bool>(
                segments: [
                  const ButtonSegment(value: true, label: Text('m')),
                  ButtonSegment(value: false, label: Text(_swim ? 's' : 'min')),
                ],
                selected: {_restByDistance},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _restByDistance = s.first),
              ),
            ]),
            TextField(
              controller: _restTarget,
              maxLength: 40,
              decoration: InputDecoration(
                labelText: 'Cómo recuperar',
                hintText: _swim ? 'parado en la pared, nado suave' : 'trote, caminando, parado',
              ),
            ),
          ],
          TextField(controller: _note, maxLength: 120, decoration: const InputDecoration(labelText: 'Nota (opcional)')),
          const SizedBox(height: 8),
          FilledButton(onPressed: _done, child: const Text('Listo')),
        ]),
      ),
    );
  }
}
