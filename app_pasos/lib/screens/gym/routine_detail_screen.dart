import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../models/exercise_progress.dart';
import '../../models/routine.dart';
import '../../models/workout.dart';
import '../../providers/gym_provider.dart';
import '../../widgets/screen_top_bar.dart';
import '../../widgets/ui_kit.dart';
import '../../data/warmups.dart';
import 'routine_builder_screen.dart';
import 'warmup_player_screen.dart';
import 'workout_screen.dart';

/// Detalle de una rutina: sus ejercicios con el último registro, la nota fija
/// y el peso de hoy. Arriba a la derecha, editar y eliminar; abajo, iniciar.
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<GymProvider>().loadProgress(
            widget.routine.exercises.map((e) => e.exerciseId).toSet().toList(),
          );
    });
  }

  /// La rutina vigente en el provider (cambia al editarla).
  Routine _current(GymProvider gym) => gym.routines.firstWhere(
        (r) => r.id == widget.routine.id,
        orElse: () => widget.routine,
      );

  Future<void> _edit(Routine routine) async {
    await pushScreen(context, RoutineBuilderScreen(editRoutine: routine));
  }

  Future<void> _delete(Routine routine) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar rutina'),
        content: Text('Se eliminará «${routine.name}». Tus entrenamientos ya guardados no se borran.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.error),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final gym = context.read<GymProvider>();
    final deleted = await gym.deleteRoutine(routine.id);
    if (!mounted) return;
    if (deleted) {
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(gym.error ?? 'No se pudo eliminar'), backgroundColor: AppTheme.error),
      );
    }
  }

  void _start(Routine routine) {
    if (routine.exercises.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WorkoutScreen(
          routineName: routine.name,
          // Copias: el entrenamiento puede sumar series sin tocar la rutina.
          exercises: routine.exercises.map((e) => e.copy()).toList(),
          routineId: routine.id,
        ),
      ),
    );
  }

  /// Calentar primero (sugerido por los ejercicios) y al terminar, entrenar.
  Future<void> _warmupThenStart(Routine routine, Warmup warmup) async {
    final done = await pushScreen<bool>(
      context,
      WarmupPlayerScreen(warmup: warmup, finishLabel: 'Empezar entrenamiento'),
    );
    if (done == true && mounted) _start(routine);
  }

  @override
  Widget build(BuildContext context) {
    final gym = context.watch<GymProvider>();
    final routine = _current(gym);
    final warmup = suggestWarmupFor(routine.exercises.map((e) => e.exerciseName));
    final totalSets = routine.exercises.fold<int>(0, (s, e) => s + e.sets);
    // Estimación: 45 s por serie + el descanso de cada una.
    final estMin = (routine.exercises.fold<int>(0, (s, e) => s + e.sets * (45 + e.restTime)) / 60).round();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            ScreenTopBar(
              title: routine.name,
              actions: [
                IconButton(
                  tooltip: 'Editar rutina',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _edit(routine),
                ),
                IconButton(
                  tooltip: 'Eliminar rutina',
                  icon: const Icon(Icons.delete_outline, color: AppTheme.error),
                  onPressed: () => _delete(routine),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  Row(children: [
                    Expanded(child: StatBlock(value: '${routine.exercises.length}', label: 'Ejercicios')),
                    Expanded(child: StatBlock(value: '$totalSets', label: 'Series')),
                    Expanded(child: StatBlock(value: '~$estMin', unit: 'min', label: 'Duración')),
                  ]),
                  const SizedBox(height: 20),
                  if (routine.exercises.isEmpty)
                    Text('Esta rutina no tiene ejercicios. Toca el lápiz para agregarlos.', style: AppTheme.bodyMedium)
                  else
                    for (var i = 0; i < routine.exercises.length; i++)
                      _ExerciseTile(
                        index: i,
                        exercise: routine.exercises[i],
                        progress: gym.progressFor(routine.exercises[i].exerciseId),
                        imageUrl: _imageFor(gym, routine.exercises[i].exerciseId),
                      ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (routine.exercises.isNotEmpty)
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      icon: const Icon(Icons.self_improvement, size: 18),
                      label: Text('Calentar primero: ${warmup.title.toLowerCase()} (~${warmup.minutes} min)'),
                      onPressed: () => _warmupThenStart(routine, warmup),
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Iniciar entrenamiento'),
                    onPressed: routine.exercises.isEmpty ? null : () => _start(routine),
                  ),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  String _imageFor(GymProvider gym, String exerciseId) {
    for (final e in gym.exercises) {
      if (e.id == exerciseId) return e.imageUrl;
    }
    return '';
  }
}

class _ExerciseTile extends StatelessWidget {
  final int index;
  final RoutineExercise exercise;
  final ExerciseProgress? progress;
  final String imageUrl;

  const _ExerciseTile({
    required this.index,
    required this.exercise,
    required this.progress,
    required this.imageUrl,
  });

  @override
  Widget build(BuildContext context) {
    final ex = exercise;
    final p = progress;
    final range = ex.repsMin != null && ex.repsMax != null ? '${ex.repsMin}-${ex.repsMax}' : ex.reps;
    final unit = p?.unit ?? 'kg';
    String w(double kg) => unit == 'lb' ? '${(kg / 0.453592).toStringAsFixed(1)} lb' : '${formatKg(kg)} kg';

    final last = p?.lastSets.where((s) => s.type != SetType.warmup).toList() ?? const <WorkoutSet>[];
    final lastTxt = last.isEmpty
        ? null
        : ex.isTimed
            ? last.map((s) => '${s.seconds} s').join(' · ')
            : last.map((s) => s.weightKg > 0 ? '${formatKg(unit == 'lb' ? s.weightKg / 0.453592 : s.weightKg)}×${s.reps}' : '${s.reps}').join(' · ');
    final todayKg = p == null || p.isCalibrating ? 0.0 : p.weightForSet(1);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: AppTheme.panel(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Thumb(url: imageUrl, index: index),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ex.exerciseName.isNotEmpty ? ex.exerciseName : 'Ejercicio', style: AppTheme.titleMedium),
                const SizedBox(height: 2),
                Text('${ex.sets} × $range · descanso ${ex.restTime} s', style: AppTheme.bodySmall),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  if (todayKg > 0) _Chip('Hoy ${w(todayKg)}', accent: true),
                  if (p != null && p.isCalibrating && !ex.isTimed) const _Chip('Calibrando'),
                  if (!ex.isTimed && ex.incrementKg > 0) _Chip('Sube +${formatKg(ex.incrementKg)} kg'),
                ]),
                if (lastTxt != null) ...[
                  const SizedBox(height: 6),
                  Text('Última vez: $lastTxt', style: AppTheme.mono(size: 12, color: AppTheme.grey)),
                ],
                if (p != null && p.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.sticky_note_2_outlined, size: 14, color: AppTheme.gold),
                    const SizedBox(width: 6),
                    Expanded(child: Text(p.note, style: AppTheme.bodySmall.copyWith(color: AppTheme.white))),
                  ]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final String url;
  final int index;
  const _Thumb({required this.url, required this.index});

  @override
  Widget build(BuildContext context) {
    final fallback = Center(child: Text('${index + 1}', style: AppTheme.mono(size: 16, weight: FontWeight.w700, color: AppTheme.primary)));
    return Container(
      width: 52,
      height: 52,
      decoration: AppTheme.panel(color: AppTheme.surfaceAlt),
      clipBehavior: Clip.antiAlias,
      child: url.isEmpty
          ? fallback
          : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, errorWidget: (_, __, ___) => fallback),
    );
  }
}

class _Chip extends StatelessWidget {
  final String text;
  final bool accent;
  const _Chip(this.text, {this.accent = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: AppTheme.panel(
        r: AppTheme.radiusSmall,
        color: accent ? AppTheme.primary.withValues(alpha: 0.12) : AppTheme.surfaceAlt,
        borderColor: accent ? AppTheme.primary.withValues(alpha: 0.5) : AppTheme.border,
      ),
      child: Text(text, style: AppTheme.mono(size: 11, color: accent ? AppTheme.secondary : AppTheme.grey)),
    );
  }
}
