import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../config/theme.dart';
import '../../models/exercise_progress.dart';
import '../../models/workout.dart';
import '../../providers/gym_provider.dart';
import '../../widgets/ui_kit.dart';

/// Lo hecho en un ejercicio, para el resumen y el texto a compartir.
class WorkoutRecapItem {
  final String name;
  final List<WorkoutSet> sets;
  final String unit;
  final bool timed;
  const WorkoutRecapItem({required this.name, required this.sets, this.unit = 'kg', this.timed = false});

  /// "60×8 · 60×8 · 62,5×6" (sin calentamientos).
  String get line {
    final working = sets.where((s) => s.type != SetType.warmup);
    return working.map((s) {
      if (timed) return '${s.seconds} s';
      if (s.weightKg <= 0) return '${s.reps}';
      final w = unit == 'lb' ? s.weightKg / 0.453592 : s.weightKg;
      return '${formatKg((w * 10).round() / 10)}×${s.reps}';
    }).join(' · ');
  }
}

/// Resumen al terminar: duración, volumen, series, récords, comparación con la
/// sesión anterior de la misma rutina y qué hacer la próxima vez.
class WorkoutSummaryScreen extends StatelessWidget {
  final String routineName;
  final int durationSec;
  final List<WorkoutRecapItem> recap;

  const WorkoutSummaryScreen({
    super.key,
    required this.routineName,
    required this.durationSec,
    required this.recap,
  });

  static String fmtDuration(int s) {
    final h = s ~/ 3600, m = (s % 3600) ~/ 60;
    return h > 0 ? '$h h ${m.toString().padLeft(2, '0')} min' : '$m min';
  }

  /// "+12 %" / "−5 %" / null si no hay con qué comparar.
  static String? deltaPct(num now, num before) {
    if (before <= 0) return null;
    final pct = ((now - before) / before * 100).round();
    if (pct == 0) return 'igual';
    return pct > 0 ? '+$pct %' : '−${pct.abs()} %';
  }

  String _shareText(Map<String, dynamic>? summary) {
    final volume = (summary?['volumeKg'] as num?)?.toDouble() ?? 0;
    final b = StringBuffer('💪 $routineName — ${fmtDuration(durationSec)}');
    if (volume > 0) b.write(' · ${formatKg(volume)} kg levantados');
    b.writeln();
    for (final r in recap) {
      if (r.line.isNotEmpty) b.writeln('• ${r.name}: ${r.line}');
    }
    final records = (summary?['newRecords'] as List?) ?? const [];
    if (records.isNotEmpty) {
      b.writeln('🏆 ${records.length == 1 ? 'Nuevo récord' : '${records.length} récords nuevos'}');
    }
    b.write('Registrado con HybridPace');
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final gym = context.watch<GymProvider>();
    final summary = gym.lastSummary;
    final volume = (summary?['volumeKg'] as num?)?.toDouble() ?? 0;
    final sets = (summary?['sets'] as num?)?.toInt() ?? recap.fold<int>(0, (n, r) => n + r.sets.length);
    final records = ((summary?['newRecords'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
    final prev = summary?['previous'] as Map<String, dynamic>?;
    final prevVolume = (prev?['volumeKg'] as num?)?.toDouble() ?? 0;
    final prevDuration = (prev?['duration'] as num?)?.toInt() ?? 0;
    final prevDate = DateTime.tryParse(prev?['date']?.toString() ?? '')?.toLocal();
    final next = gym.lastProgression.where((e) => e.value.message.isNotEmpty).toList();

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              children: [
                const Icon(Icons.emoji_events, size: 48, color: AppTheme.gold),
                const SizedBox(height: 12),
                Text('Entrenamiento completado', style: AppTheme.headlineMedium),
                Text(routineName, style: AppTheme.bodyMedium),
                const SizedBox(height: 20),
                Row(children: [
                  Expanded(child: StatBlock(value: fmtDuration(durationSec), label: 'Duración')),
                  Expanded(child: StatBlock(value: formatKg(volume), unit: 'kg', label: 'Volumen')),
                  Expanded(child: StatBlock(value: '$sets', label: 'Series')),
                ]),
                if (gym.lastXpGained > 0) ...[
                  const SizedBox(height: 12),
                  Text('+${gym.lastXpGained} XP', style: AppTheme.titleMedium.copyWith(color: AppTheme.gold)),
                ],
                if (prev != null) ...[
                  const SectionLabel('Contra la sesión anterior', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: AppTheme.panel(),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (prevDate != null)
                        Text('${prevDate.day.toString().padLeft(2, '0')}/${prevDate.month.toString().padLeft(2, '0')}/${prevDate.year}',
                            style: AppTheme.mono(size: 12, color: AppTheme.grey)),
                      const SizedBox(height: 4),
                      _CompareLine(label: 'Volumen', now: '${formatKg(volume)} kg', before: '${formatKg(prevVolume)} kg', delta: deltaPct(volume, prevVolume)),
                      _CompareLine(label: 'Duración', now: fmtDuration(durationSec), before: fmtDuration(prevDuration), delta: null),
                    ]),
                  ),
                ],
                if (records.isNotEmpty) ...[
                  const SectionLabel('Récords nuevos', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
                  for (final r in records)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(children: [
                        const Icon(Icons.emoji_events, size: 16, color: AppTheme.gold),
                        const SizedBox(width: 8),
                        Expanded(child: Text(r['exerciseName']?.toString() ?? '', style: AppTheme.bodyLarge)),
                        Text('${formatKg((r['weightKg'] as num?)?.toDouble() ?? 0)} kg',
                            style: AppTheme.mono(size: 13, weight: FontWeight.w700, color: AppTheme.gold)),
                      ]),
                    ),
                ],
                const SectionLabel('Lo que hiciste', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
                for (final r in recap)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.name, style: AppTheme.bodyLarge),
                      Text(r.line.isEmpty ? 'Solo calentamiento' : r.line, style: AppTheme.mono(size: 12, color: AppTheme.grey)),
                    ]),
                  ),
                if (next.isNotEmpty) ...[
                  const SectionLabel('Próxima sesión', padding: EdgeInsets.fromLTRB(0, 24, 0, 8)),
                  for (final e in next)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('• ${_nameFor(e.key, gym)}${e.value.message}', style: AppTheme.bodyMedium),
                    ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(children: [
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.share, size: 18),
                    label: const Text('Compartir'),
                    onPressed: () => Share.share(_shareText(summary)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: ElevatedButton(onPressed: () => Navigator.pop(context), child: const Text('Listo')),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  String _nameFor(String exerciseId, GymProvider gym) {
    final name = gym.progressFor(exerciseId)?.exerciseName ?? '';
    return name.isEmpty ? '' : '$name: ';
  }
}

class _CompareLine extends StatelessWidget {
  final String label, now, before;
  final String? delta;
  const _CompareLine({required this.label, required this.now, required this.before, this.delta});

  @override
  Widget build(BuildContext context) {
    final up = delta != null && delta!.startsWith('+');
    final down = delta != null && delta!.startsWith('−');
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(children: [
        SizedBox(width: 80, child: Text(label, style: AppTheme.bodySmall)),
        Expanded(child: Text('$before → $now', style: AppTheme.mono(size: 13))),
        if (delta != null)
          Text(delta!, style: AppTheme.mono(size: 13, weight: FontWeight.w700, color: up ? AppTheme.tertiary : (down ? AppTheme.error : AppTheme.grey))),
      ]),
    );
  }
}
