import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../models/exercise_progress.dart';
import '../../models/routine.dart';
import '../../providers/gym_provider.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/neon_button.dart';
import '../../widgets/screen_top_bar.dart';
import 'routine_builder_screen.dart';
import 'workout_screen.dart';

const double _kgPerLb = 0.453592;

/// Minutos aproximados de una rutina: ~40 s por serie más el descanso.
int estimatedRoutineMinutes(List<RoutineExercise> exercises) {
  var secs = 0;
  for (final e in exercises) {
    final work = e.isTimed ? e.targetSeconds : 40;
    secs += e.sets * (work + e.restTime);
  }
  return (secs / 60).round();
}

/// Descanso legible: 90 → "1:30 min", 120 → "2 min", 45 → "45 s".
String formatRest(int secs) {
  if (secs < 60) return '$secs s';
  final m = secs ~/ 60, s = secs % 60;
  return s == 0 ? '$m min' : '$m:${s.toString().padLeft(2, '0')} min';
}

/// Ver una rutina: ejercicios, series, descanso y el peso actual de cada uno.
/// Desde aquí se empieza el entrenamiento o se pasa a editarla.
class RoutineDetailScreen extends StatefulWidget {
  final Routine routine;
  const RoutineDetailScreen({super.key, required this.routine});

  @override
  State<RoutineDetailScreen> createState() => _RoutineDetailScreenState();
}

class _RoutineDetailScreenState extends State<RoutineDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadProgress());
  }

  Future<void> _loadProgress() async {
    final ids = _routine.exercises.map((e) => e.exerciseId).toSet().toList();
    await context.read<GymProvider>().loadProgress(ids);
  }

  /// La versión más reciente de la rutina (cambia si se edita).
  Routine get _routine {
    final list = context.read<GymProvider>().routines.where((r) => r.id == widget.routine.id);
    return list.isNotEmpty ? list.first : widget.routine;
  }

  Future<void> _edit() async {
    final gym = context.read<GymProvider>();
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RoutineBuilderScreen(editRoutine: _routine)),
    );
    if (!mounted) return;
    // Si se borró desde el editor, volver a la lista.
    if (!gym.routines.any((r) => r.id == widget.routine.id)) {
      Navigator.pop(context);
      return;
    }
    setState(() {});
    _loadProgress();
  }

  Future<void> _start() async {
    final r = _routine;
    if (r.exercises.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WorkoutScreen(routineName: r.name, exercises: r.exercises, routineId: r.id),
      ),
    );
    if (mounted) _loadProgress();
  }

  Future<void> _editWeight(RoutineExercise ex, ExerciseProgress? p) async {
    final lb = p?.unit == 'lb';
    final current = p?.currentWeightKg ?? 0;
    final shown = lb ? current / _kgPerLb : current;
    final controller = TextEditingController(text: shown > 0 ? formatKg((shown * 10).round() / 10) : '');
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ex.exerciseName.isNotEmpty ? ex.exerciseName : 'Peso'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Peso actual', suffixText: lb ? 'lb' : 'kg'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text.replaceAll(',', '.'))),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value < 0 || !mounted) return;
    final kg = lb ? value * _kgPerLb : value;
    final saved = await context.read<GymProvider>().updateProgress(
      ex.exerciseId,
      {'currentWeightKg': double.parse(kg.toStringAsFixed(2)), 'exerciseName': ex.exerciseName},
    );
    if (!mounted) return;
    if (saved == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo guardar el peso'), backgroundColor: AppTheme.error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final gym = context.watch<GymProvider>();
    final r = _routine;
    final totalSets = r.exercises.fold<int>(0, (s, e) => s + e.sets);
    final minutes = estimatedRoutineMinutes(r.exercises);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            ScreenTopBar(
              title: r.name.toUpperCase(),
              actions: [
                IconButton(
                  tooltip: 'Editar rutina',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _edit,
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _chip(Icons.fitness_center, '${r.exercises.length} ejercicios'),
                      _chip(Icons.repeat, '$totalSets series'),
                      if (minutes > 0) _chip(Icons.timer_outlined, '~$minutes min'),
                      if (r.isWarmup) _chip(Icons.whatshot, 'Calentamiento', color: AppTheme.tertiary),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (r.exercises.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('Esta rutina no tiene ejercicios. Toca el lápiz para agregarlos.',
                          style: AppTheme.bodyMedium, textAlign: TextAlign.center),
                    ),
                  for (var i = 0; i < r.exercises.length; i++)
                    _exerciseCard(gym, i + 1, r.exercises[i]),
                ],
              ),
            ),
            if (r.exercises.isNotEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: const BoxDecoration(
                  color: AppTheme.background,
                  border: Border(top: BorderSide(color: AppTheme.border)),
                ),
                child: NeonButton(
                  label: 'Empezar entrenamiento',
                  icon: Icons.play_arrow,
                  onPressed: _start,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String text, {Color color = AppTheme.grey}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Text(text, style: AppTheme.bodySmall.copyWith(color: color)),
      ]),
    );
  }

  Widget _exerciseCard(GymProvider gym, int number, RoutineExercise ex) {
    final p = gym.progressFor(ex.exerciseId);
    final matched = gym.exercises.where((e) => e.id == ex.exerciseId);
    final imageUrl = matched.isNotEmpty ? matched.first.imageUrl : '';
    final range = ex.repsMin != null && ex.repsMax != null && !ex.isTimed ? '${ex.repsMin}-${ex.repsMax}' : ex.reps;
    final lb = p?.unit == 'lb';
    String fmt(double kg) => lb ? '${(kg / _kgPerLb).toStringAsFixed(1)} lb' : '${formatKg(kg)} kg';

    final String weightText;
    final Color weightColor;
    if (ex.isTimed) {
      weightText = p != null && p.currentWeightKg > 0 ? fmt(p.currentWeightKg) : 'Peso corporal';
      weightColor = AppTheme.grey;
    } else if (p != null && p.currentWeightKg > 0) {
      final next = p.weightForSet(1);
      weightText = next > 0 && (next - p.currentWeightKg).abs() > 0.01
          ? '${fmt(p.currentWeightKg)} → hoy ${fmt(next)}'
          : fmt(p.currentWeightKg);
      weightColor = AppTheme.primary;
    } else {
      weightText = 'Sin peso: se calibra al entrenar';
      weightColor = AppTheme.darkGrey;
    }
    final hint = [p?.next?.message ?? '', p?.loadNote ?? ''].where((s) => s.isNotEmpty).join(' · ');

    return GlassCard(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              width: 56,
              height: 56,
              child: imageUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => _thumbPlaceholder(number),
                    )
                  : _thumbPlaceholder(number),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ex.exerciseName.isNotEmpty ? ex.exerciseName : 'Ejercicio',
                    style: AppTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text('${ex.sets} series × $range${ex.isTimed ? '' : ' reps'} · descanso ${formatRest(ex.restTime)}',
                    style: AppTheme.bodySmall),
                const SizedBox(height: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: ex.isTimed ? null : () => _editWeight(ex, p),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.monitor_weight_outlined, size: 16, color: weightColor),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(weightText,
                            style: AppTheme.bodyMedium.copyWith(color: weightColor, fontWeight: FontWeight.w700)),
                      ),
                      if (!ex.isTimed) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.edit, size: 13, color: AppTheme.darkGrey),
                      ],
                    ]),
                  ),
                ),
                if (hint.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(hint, style: AppTheme.bodySmall.copyWith(fontSize: 11)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumbPlaceholder(int number) => Container(
        color: AppTheme.primary.withValues(alpha: 0.1),
        alignment: Alignment.center,
        child: Text('$number', style: AppTheme.titleMedium.copyWith(color: AppTheme.primary)),
      );
}
