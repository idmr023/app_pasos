import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/theme.dart';
import '../../services/medal_image.dart';
import '../../services/run_features_api.dart';
import 'rf_common.dart';

/// Dashboard de progreso: récords, km por semana, tendencia de ritmo, ACWR,
/// estacionalidad, hora del día y riesgo de lesión (GET /runs/stats y /runs/records).
class ProgressDashboardScreen extends StatelessWidget {
  const ProgressDashboardScreen({super.key});

  Future<Map<String, dynamic>> _load() async {
    final api = RunFeaturesApi.instance;
    final res = await Future.wait([api.stats(), api.records()]);
    return {'stats': res[0]['stats'], 'records': res[1]['records']};
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mi progreso')),
      body: LoadBuilder<Map<String, dynamic>>(
        load: _load,
        builder: (context, data, reload) {
          final s = Map<String, dynamic>.from(data['stats'] as Map);
          final records = (data['records'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          final totals = Map<String, dynamic>.from(s['totals'] as Map);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _InjuryCard(risk: Map<String, dynamic>.from(s['injuryRisk'] as Map)),
              const SizedBox(height: 12),
              Row(
                children: [
                  _Stat('Carreras', '${totals['runs']}'),
                  _Stat('Km (400 d)', (totals['km'] as num).toStringAsFixed(0)),
                  _Stat('Horas', '${totals['hours']}'),
                  _Stat('Ritmo', fmtSec(((totals['avgPace'] as num?) ?? 0) * 60)),
                ],
              ),
              const RfSectionTitle('🏅 Récords personales'),
              _RecordsRow(records: records),
              RfSectionTitle('Km por semana', trailing: _Acwr(acwr: (s['acwr'] as num?)?.toDouble())),
              _WeeklyChart(weekly: (s['weekly'] as List).cast<Map>()),
              RfSectionTitle('Tendencia de ritmo', trailing: _TrendChip(trend: Map<String, dynamic>.from(s['paceTrend'] as Map))),
              _PaceChart(weekly: (s['weekly'] as List).cast<Map>()),
              const RfSectionTitle('¿En qué meses corres más?'),
              _MonthChart(byMonth: (s['byMonth'] as List).cast<Map>()),
              RfSectionTitle(
                '¿A qué hora corres?',
                trailing: s['favoriteHour'] == null
                    ? null
                    : Text('Favorita: ${s['favoriteHour']}:00', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              ),
              _HourChart(byHour: (s['byHour'] as List).cast<num>()),
            ],
          );
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  const _Stat(this.label, this.value);

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          children: [
            Text(value, style: AppTheme.titleLarge),
            Text(label, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          ],
        ),
      );
}

class _InjuryCard extends StatelessWidget {
  final Map<String, dynamic> risk;
  const _InjuryCard({required this.risk});

  @override
  Widget build(BuildContext context) {
    final level = risk['level'] as String? ?? 'unknown';
    final (color, title) = switch (level) {
      'high' => (AppTheme.error, 'Riesgo de lesión ALTO'),
      'moderate' => (AppTheme.gold, 'Riesgo de lesión moderado'),
      'low' => (AppTheme.tertiary, 'Riesgo de lesión bajo'),
      _ => (AppTheme.grey, 'Riesgo de lesión: sin datos'),
    };
    final tips = (risk['tips'] as List?)?.cast<String>() ?? const [];
    return RfCard(
      color: color.withValues(alpha: 0.12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.health_and_safety, color: color),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: AppTheme.titleMedium.copyWith(color: color))),
            ],
          ),
          const SizedBox(height: 6),
          Text(risk['message']?.toString() ?? '', style: AppTheme.bodyMedium),
          if (level != 'unknown') ...[
            const SizedBox(height: 6),
            Text(
              '7 días: ${fmtKm(risk['acuteKm'] as num?)} · media: ${fmtKm(risk['baseWeeklyKm'] as num?)}/sem'
              '${risk['loadChangePct'] != null ? ' (${(risk['loadChangePct'] as num) >= 0 ? '+' : ''}${risk['loadChangePct']} %)' : ''}',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
          ],
          for (final t in tips) Text('• $t', style: AppTheme.bodySmall),
        ],
      ),
    );
  }
}

class _RecordsRow extends StatelessWidget {
  final List<Map<String, dynamic>> records;
  const _RecordsRow({required this.records});

  Future<void> _share(BuildContext context, Map<String, dynamic> r) async {
    try {
      final sec = (r['seconds'] as num).toInt();
      final km = (r['distance'] as num) / 1000;
      final bytes = await renderMedalImage(
        label: r['label'].toString(),
        time: fmtSec(sec),
        pace: fmtPaceMin(sec / 60 / km),
        date: fmtDay(r['achievedAt']),
      );
      await Share.shareXFiles(
        [XFile.fromData(bytes, mimeType: 'image/png', name: 'record_${r['label']}.png')],
        text: 'Mi récord en ${r['label']}: ${fmtSec(sec)} 🏅 #HybridPace',
      );
    } catch (e) {
      if (context.mounted) rfSnack(context, 'No se pudo compartir');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: records.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final r = records[i];
          final has = r['seconds'] != null;
          return SizedBox(
            width: 104,
            child: RfCard(
              padding: const EdgeInsets.all(10),
              color: has ? AppTheme.gold.withValues(alpha: 0.12) : null,
              onTap: has ? () => _share(context, r) : null,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(r['label'].toString(), style: AppTheme.titleMedium.copyWith(color: has ? AppTheme.gold : AppTheme.grey)),
                  Text(has ? fmtSec(r['seconds'] as num) : '—', style: AppTheme.titleLarge),
                  Text(has ? fmtDay(r['achievedAt']) : 'pendiente', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Acwr extends StatelessWidget {
  final double? acwr;
  const _Acwr({this.acwr});

  @override
  Widget build(BuildContext context) {
    if (acwr == null) return const SizedBox.shrink();
    final color = acwr! > 1.5 ? AppTheme.error : acwr! > 1.3 || acwr! < 0.8 ? AppTheme.gold : AppTheme.tertiary;
    return Tooltip(
      message: 'Carga de 7 días ÷ media semanal de 28 días. Ideal: 0.8–1.3',
      child: Chip(
        label: Text('ACWR ${acwr!.toStringAsFixed(2)}'),
        backgroundColor: color.withValues(alpha: 0.2),
        side: BorderSide.none,
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class _TrendChip extends StatelessWidget {
  final Map<String, dynamic> trend;
  const _TrendChip({required this.trend});

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (trend['direction']) {
      'improving' => ('Mejorando 📈', AppTheme.tertiary),
      'worsening' => ('Más lento 📉', AppTheme.gold),
      'stable' => ('Estable', AppTheme.primary),
      _ => ('Pocos datos', AppTheme.grey),
    };
    return Chip(label: Text(text), backgroundColor: color.withValues(alpha: 0.2), side: BorderSide.none, visualDensity: VisualDensity.compact);
  }
}

FlTitlesData _titles({required Widget Function(double, TitleMeta) bottom, bool left = true}) => FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: left,
          reservedSize: 34,
          getTitlesWidget: (v, m) => Text(m.formattedValue, style: const TextStyle(fontSize: 11, color: AppTheme.grey)),
        ),
      ),
      bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 22, getTitlesWidget: bottom)),
    );

Widget _small(String s) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(s, style: const TextStyle(fontSize: 11, color: AppTheme.grey)),
    );

class _WeeklyChart extends StatelessWidget {
  final List<Map> weekly;
  const _WeeklyChart({required this.weekly});

  @override
  Widget build(BuildContext context) {
    return RfCard(
      child: SizedBox(
        height: 180,
        child: BarChart(
          BarChartData(
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: _titles(
              bottom: (v, _) {
                final i = v.toInt();
                if (i < 0 || i >= weekly.length || (weekly.length - 1 - i) % 2 != 0) return const SizedBox.shrink();
                return _small(fmtDay(weekly[i]['weekStart']));
              },
            ),
            barGroups: [
              for (var i = 0; i < weekly.length; i++)
                BarChartGroupData(x: i, barRods: [
                  BarChartRodData(
                    toY: (weekly[i]['km'] as num).toDouble(),
                    width: 12,
                    color: i == weekly.length - 1 ? AppTheme.secondary : AppTheme.primary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaceChart extends StatelessWidget {
  final List<Map> weekly;
  const _PaceChart({required this.weekly});

  @override
  Widget build(BuildContext context) {
    final spots = <FlSpot>[
      for (var i = 0; i < weekly.length; i++)
        if (weekly[i]['avgPace'] != null) FlSpot(i.toDouble(), (weekly[i]['avgPace'] as num).toDouble()),
    ];
    if (spots.length < 2) {
      return const RfCard(child: Text('Corre al menos 2 semanas para ver tu tendencia de ritmo.'));
    }
    return RfCard(
      child: SizedBox(
        height: 160,
        child: LineChart(
          LineChartData(
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            minX: 0,
            maxX: (weekly.length - 1).toDouble(),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 40,
                  getTitlesWidget: (v, _) => Text(fmtSec(v * 60), style: const TextStyle(fontSize: 11, color: AppTheme.grey)),
                ),
              ),
            ),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipItems: (items) => items.map((s) => LineTooltipItem(fmtPaceMin(s.y), const TextStyle(color: Colors.white))).toList(),
              ),
            ),
            lineBarsData: [
              LineChartBarData(spots: spots, isCurved: true, color: AppTheme.tertiary, barWidth: 3, dotData: const FlDotData(show: true)),
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthChart extends StatelessWidget {
  final List<Map> byMonth;
  const _MonthChart({required this.byMonth});

  static const _m = ['E', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];

  @override
  Widget build(BuildContext context) {
    return RfCard(
      child: SizedBox(
        height: 140,
        child: BarChart(
          BarChartData(
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: _titles(left: false, bottom: (v, _) => _small(_m[v.toInt() % 12])),
            barGroups: [
              for (var i = 0; i < 12; i++)
                BarChartGroupData(x: i, barRods: [
                  BarChartRodData(
                    toY: (byMonth[i]['km'] as num).toDouble(),
                    width: 14,
                    color: const Color(0xFF7F00FF),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _HourChart extends StatelessWidget {
  final List<num> byHour;
  const _HourChart({required this.byHour});

  @override
  Widget build(BuildContext context) {
    return RfCard(
      child: SizedBox(
        height: 120,
        child: BarChart(
          BarChartData(
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: _titles(left: false, bottom: (v, _) => v.toInt() % 6 == 0 ? _small('${v.toInt()}h') : const SizedBox.shrink()),
            barGroups: [
              for (var i = 0; i < 24; i++)
                BarChartGroupData(x: i, barRods: [
                  BarChartRodData(toY: byHour[i].toDouble(), width: 6, color: AppTheme.secondary, borderRadius: BorderRadius.circular(2)),
                ]),
            ],
          ),
        ),
      ),
    );
  }
}
