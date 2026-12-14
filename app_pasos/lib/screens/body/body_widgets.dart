import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../widgets/ui_kit.dart';
import '../run_features/rf_common.dart';

// Piezas de "Peso y medidas" (Sprint 8) que usan la pantalla del atleta y el
// detalle del atleta en el panel del coach. Backend: GET /api/body y
// GET /clubs/:id/groups/:gid/athletes/:uid (campo `body`). Ver docs/BODY.md.

/// "−0,4" / "+1,2" / "0,0" con coma decimal. null → "—".
String fmtDelta(num? v, {int decimals = 1}) {
  if (v == null) return '—';
  final s = v.abs().toStringAsFixed(decimals).replaceAll('.', ',');
  if (v.abs() < 0.05) return s;
  return '${v < 0 ? '−' : '+'}$s';
}

/// "72,4" con coma decimal. null → "—".
String fmtKg(num? v, {int decimals = 1}) => v == null ? '—' : v.toStringAsFixed(decimals).replaceAll('.', ',');

/// Acepta "72,4" o "72.4"; vacío → null.
double? parseBodyNum(String s) {
  final t = s.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

/// Color de un cambio de peso según el objetivo: hacia el objetivo = verde,
/// en contra = ámbar, sin objetivo = gris.
Color deltaColor(num? delta, Map? goal) {
  if (delta == null || delta.abs() < 0.05 || goal == null) return AppTheme.white;
  final wantsLess = goal['direction'] == 'lose';
  return (delta < 0) == wantsLess ? AppTheme.tertiary : AppTheme.gold;
}

/// Cifras del resumen: tendencia, cambios, ritmo e IMC.
class BodyStatsRow extends StatelessWidget {
  final Map summary;
  const BodyStatsRow({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    final goal = summary['goal'] as Map?;
    final latest = summary['latest'] as Map?;
    return Wrap(spacing: 22, runSpacing: 10, children: [
      StatBlock(value: fmtKg(summary['trend'] as num?), unit: 'kg', label: 'tendencia', large: true),
      if (latest != null) StatBlock(value: fmtKg(latest['weightKg'] as num?), unit: 'kg', label: 'último · ${fmtDay(latest['date'])}'),
      StatBlock(value: fmtDelta(summary['change7'] as num?), unit: 'kg', label: '7 días', color: deltaColor(summary['change7'] as num?, goal)),
      StatBlock(value: fmtDelta(summary['change30'] as num?), unit: 'kg', label: '30 días', color: deltaColor(summary['change30'] as num?, goal)),
      StatBlock(value: fmtDelta(summary['ratePerWeek'] as num?, decimals: 2), unit: 'kg/sem', label: 'ritmo'),
      if (summary['bmi'] != null) StatBlock(value: fmtKg(summary['bmi'] as num?), label: 'IMC · ${summary['bmiLabel']}'),
    ]);
  }
}

/// Pesajes (puntos) + tendencia (línea) + objetivo (línea punteada).
class BodyTrendChart extends StatelessWidget {
  final List<Map> entries;
  final num? goalKg;
  final double height;
  const BodyTrendChart({super.key, required this.entries, this.goalKg, this.height = 200});

  @override
  Widget build(BuildContext context) {
    final pts = entries.where((e) => e['weightKg'] != null).toList();
    if (pts.length < 2) {
      return SizedBox(
        height: 80,
        child: Center(child: Text('Con 2 pesajes aparece la gráfica.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))),
      );
    }
    final d0 = DateTime.parse(pts.first['date'].toString());
    double x(Map e) => DateTime.parse(e['date'].toString()).difference(d0).inDays.toDouble();
    final weights = [for (final e in pts) FlSpot(x(e), (e['weightKg'] as num).toDouble())];
    final trend = [for (final e in pts) if (e['trend'] != null) FlSpot(x(e), (e['trend'] as num).toDouble())];
    final ys = [...weights.map((s) => s.y), if (goalKg != null) goalKg!.toDouble()];
    final minY = (ys.reduce(math.min) - 1).floorToDouble();
    final maxY = (ys.reduce(math.max) + 1).ceilToDouble();
    final maxX = math.max(1.0, weights.last.x);
    String label(double v) {
      final d = d0.add(Duration(days: v.round()));
      return fmtDay(d);
    }

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          borderData: FlBorderData(show: false),
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: math.max(1, ((maxY - minY) / 4).roundToDouble()),
            getDrawingHorizontalLine: (_) => const FlLine(color: AppTheme.border, strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 34,
                interval: math.max(1, ((maxY - minY) / 4).roundToDouble()),
                getTitlesWidget: (v, meta) => (v == meta.min || v == meta.max)
                    ? const SizedBox.shrink()
                    : Text(v.toStringAsFixed(0), style: AppTheme.mono(size: 10, color: AppTheme.grey)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: math.max(1, (maxX / 3).roundToDouble()),
                getTitlesWidget: (v, meta) => Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(label(v), style: AppTheme.mono(size: 10, color: AppTheme.grey)),
                ),
              ),
            ),
          ),
          extraLinesData: ExtraLinesData(horizontalLines: [
            if (goalKg != null)
              HorizontalLine(
                y: goalKg!.toDouble(),
                color: AppTheme.tertiary,
                strokeWidth: 1,
                dashArray: const [4, 4],
                label: HorizontalLineLabel(
                  show: true,
                  alignment: Alignment.topRight,
                  style: AppTheme.mono(size: 10, color: AppTheme.tertiary),
                  labelResolver: (l) => 'objetivo ${fmtKg(l.y)}',
                ),
              ),
          ]),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => AppTheme.surfaceAlt,
              getTooltipItems: (items) => [
                for (final s in items)
                  LineTooltipItem(
                    s.barIndex == 0 ? '${label(s.x)} · ${fmtKg(s.y)} kg' : 'tendencia ${fmtKg(s.y)}',
                    AppTheme.mono(size: 11, color: s.barIndex == 0 ? AppTheme.white : AppTheme.primary),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: weights,
              barWidth: 0,
              color: Colors.transparent,
              dotData: FlDotData(
                show: true,
                getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(radius: 2.5, color: AppTheme.grey, strokeWidth: 0),
              ),
            ),
            LineChartBarData(
              spots: trend,
              isCurved: false,
              barWidth: 2,
              color: AppTheme.primary,
              dotData: const FlDotData(show: false),
            ),
          ],
        ),
      ),
    );
  }
}

/// Objetivo: cuánto falta, avance y fecha estimada al ritmo actual.
class BodyGoalCard extends StatelessWidget {
  final Map goal;
  final VoidCallback? onEdit;
  const BodyGoalCard({super.key, required this.goal, this.onEdit});

  @override
  Widget build(BuildContext context) {
    final reached = goal['reached'] == true;
    final remaining = goal['remaining'] as num;
    final percent = goal['percent'] as num?;
    final eta = goal['eta'];
    final goalDate = goal['goalDate'];
    final needed = goal['neededRate'] as num?;
    final onTrack = goal['onTrack'] as bool?;
    final verb = goal['direction'] == 'lose' ? 'bajar' : 'subir';
    final lines = <String>[
      if (reached) '¡Llegaste! Ahora toca mantenerlo.' else 'Te falta $verb ${fmtKg(remaining.abs())} kg.',
      if (!reached && eta != null) 'Al ritmo actual llegas hacia el ${fmtDay(eta)}.',
      if (!reached && eta == null) 'Todavía no hay ritmo hacia el objetivo (o va en contra).',
      if (!reached && goalDate != null && needed != null)
        'Para el ${fmtDay(goalDate)} necesitas ${fmtDelta(needed, decimals: 2)} kg por semana.',
    ];
    final color = reached ? AppTheme.tertiary : onTrack == false ? AppTheme.gold : AppTheme.tertiary;
    return RfCard(
      onTap: onEdit,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Objetivo · ${fmtKg(goal['goalKg'] as num?)} kg', style: AppTheme.titleMedium)),
          if (percent != null) Text('$percent %', style: AppTheme.mono(color: color)),
        ]),
        if (percent != null) ...[
          const SizedBox(height: 8),
          RfProgressBar(percent: percent.toDouble(), color: color),
        ],
        const SizedBox(height: 8),
        for (final l in lines) Text(l, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
      ]),
    );
  }
}

/// Medidas: último valor y cambio contra hace ~30 días.
class BodyMeasuresList extends StatelessWidget {
  final List<Map> measures;
  const BodyMeasuresList({super.key, required this.measures});

  @override
  Widget build(BuildContext context) {
    return RowGroup(
      margin: EdgeInsets.zero,
      children: [
        for (final m in measures)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Expanded(child: Text(m['label'].toString(), style: AppTheme.bodyMedium)),
              Text(
                '${fmtKg(m['value'] as num?)} ${m['key'] == 'bodyFatPct' ? '%' : 'cm'}',
                style: AppTheme.mono(color: AppTheme.white),
              ),
              SizedBox(
                width: 110,
                child: Text(
                  m['change'] == null ? '' : '${fmtDelta(m['change'] as num?)} desde ${fmtDay(m['since'])}',
                  textAlign: TextAlign.right,
                  style: AppTheme.mono(size: 11, color: AppTheme.grey),
                ),
              ),
            ]),
          ),
      ],
    );
  }
}
