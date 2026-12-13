import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../config/breakpoints.dart';
import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../run_features/rf_common.dart';

/// Cambio porcentual "+12 %" entre periodos, o null si no hay base.
String? pctChange(num? now, num? before) {
  if (now == null || before == null || before == 0) return null;
  final p = ((now - before) / before * 100).round();
  return '${p >= 0 ? '+' : ''}$p %';
}

/// "hoy", "hace 3 d", "hace 5 sem" o "nunca".
String lastRunLabel(dynamic v, {DateTime? now}) {
  final d = parseDate(v);
  if (d == null) return 'nunca';
  final days = (now ?? DateTime.now()).difference(d).inDays;
  if (days <= 0) return 'hoy';
  if (days < 14) return 'hace $days d';
  return 'hace ${days ~/ 7} sem';
}

/// Dashboard del club: km por semana, periodo actual vs anterior, quién
/// corre cuánto y con qué constancia, a qué hora corre el club (útil para
/// programar salidas) y, para organizadores, quién dejó de correr.
class ClubDashboardScreen extends StatefulWidget {
  final String clubId;
  final String clubName;

  const ClubDashboardScreen({super.key, required this.clubId, required this.clubName});

  @override
  State<ClubDashboardScreen> createState() => _ClubDashboardScreenState();
}

class _ClubDashboardScreenState extends State<ClubDashboardScreen> {
  int _weeks = 12;
  int _sortColumn = 1;
  bool _sortAsc = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Dashboard · ${widget.clubName}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: DropdownButton<int>(
              value: _weeks,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: 8, child: Text('8 semanas')),
                DropdownMenuItem(value: 12, child: Text('12 semanas')),
                DropdownMenuItem(value: 26, child: Text('6 meses')),
                DropdownMenuItem(value: 52, child: Text('1 año')),
              ],
              onChanged: (v) => setState(() => _weeks = v ?? 12),
            ),
          ),
        ],
      ),
      body: LoadBuilder<Map<String, dynamic>>(
        key: ValueKey(_weeks),
        load: () => RunFeaturesApi.instance.clubDashboard(widget.clubId, weeks: _weeks),
        builder: (context, d, reload) {
          final dash = Map<String, dynamic>.from(d['dashboard'] as Map);
          return LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= Breakpoints.wide;
              final left = [_kpis(dash), _weekly(dash), _heatmap(dash)];
              final right = [_distances(dash), if (dash['inactive'] != null) _inactive(dash)];
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
                        const SizedBox(width: 16),
                        Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
                      ],
                    )
                  else ...[...left, ...right],
                  _membersTable(dash),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _section(String title, Widget child, {String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: RfCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: AppTheme.titleMedium),
            if (hint != null) Text(hint, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  Widget _kpis(Map dash) {
    final period = dash['period'] as Map;
    final cur = period['current'] as Map;
    final prev = period['previous'] as Map;
    final members = (dash['totals'] as Map)['members'];
    Widget kpi(String value, String label, String? delta, {bool lowerIsBetter = false}) {
      final up = delta?.startsWith('+') ?? false;
      final good = lowerIsBetter ? !up : up;
      return SizedBox(
        width: 150,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StatBlock(value: value, label: label),
            if (delta != null)
              Text(
                '$delta vs 28 d antes',
                style: AppTheme.mono(size: 11, color: delta == '+0 %' ? AppTheme.grey : (good ? AppTheme.tertiary : AppTheme.error)),
              ),
          ],
        ),
      );
    }

    return _section(
      'Últimos 28 días',
      Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          kpi(fmtKm(cur['km'] as num, decimals: 0).replaceAll(' km', ''), 'km del club', pctChange(cur['km'], prev['km'])),
          kpi('${cur['runs']}', 'carreras', pctChange(cur['runs'], prev['runs'])),
          kpi('${cur['activeRunners']}/$members', 'corredores activos', pctChange(cur['activeRunners'], prev['activeRunners'])),
          kpi(
            cur['avgPace'] == null ? '—' : fmtSec((cur['avgPace'] as num) * 60),
            'ritmo medio /km',
            pctChange(cur['avgPace'], prev['avgPace']),
            lowerIsBetter: true,
          ),
        ],
      ),
    );
  }

  Widget _weekly(Map dash) {
    final weekly = (dash['weekly'] as List).cast<Map>();
    final maxKm = weekly.fold<double>(0, (a, w) => (w['km'] as num).toDouble() > a ? (w['km'] as num).toDouble() : a);
    final every = (weekly.length / 6).ceil();
    return _section(
      'Km por semana',
      SizedBox(
        height: 200,
        child: BarChart(
          BarChartData(
            maxY: maxKm <= 0 ? 10 : maxKm * 1.15,
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: maxKm <= 0 ? 5 : (maxKm / 4).ceilToDouble(),
              getDrawingHorizontalLine: (_) => const FlLine(color: AppTheme.border, strokeWidth: 1),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 36,
                  getTitlesWidget: (v, m) => v == m.max ? const SizedBox.shrink() : Text('${v.round()}', style: AppTheme.mono(size: 10, color: AppTheme.grey)),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  getTitlesWidget: (v, _) {
                    final i = v.toInt();
                    if (i < 0 || i >= weekly.length || (weekly.length - 1 - i) % every != 0) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(fmtDay(weekly[i]['weekStart']), style: AppTheme.mono(size: 10, color: AppTheme.grey)),
                    );
                  },
                ),
              ),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => AppTheme.surfaceAlt,
                getTooltipItem: (group, groupIndex, rod, rodIndex) {
                  final w = weekly[group.x];
                  return BarTooltipItem(
                    'Semana del ${fmtDay(w['weekStart'])}\n${fmtKm(w['km'] as num)} · ${w['runs']} carreras · ${w['runners']} corredores',
                    AppTheme.bodySmall.copyWith(color: AppTheme.white),
                  );
                },
              ),
            ),
            barGroups: [
              for (var i = 0; i < weekly.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: (weekly[i]['km'] as num).toDouble(),
                      width: weekly.length > 20 ? 6 : 14,
                      color: i == weekly.length - 1 ? AppTheme.secondary : AppTheme.primary,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
      hint: 'La barra clara es la semana en curso.',
    );
  }

  Widget _heatmap(Map dash) {
    final h = dash['heatmap'] as Map;
    final hours = (h['hours'] as List).cast<String>();
    final days = (h['days'] as List).cast<String>();
    final counts = (h['counts'] as List).map((r) => (r as List).cast<num>()).toList();
    final max = counts.expand((r) => r).fold<num>(0, (a, b) => b > a ? b : a);
    return _section(
      '¿Cuándo corre el club?',
      Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 40),
              for (final hr in hours)
                Expanded(child: Text(hr, textAlign: TextAlign.center, style: AppTheme.mono(size: 10, color: AppTheme.grey))),
            ],
          ),
          const SizedBox(height: 4),
          for (var d = 0; d < 7; d++)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                children: [
                  SizedBox(width: 40, child: Text(days[d], style: AppTheme.mono(size: 11, color: AppTheme.grey))),
                  for (var b = 0; b < hours.length; b++)
                    Expanded(
                      child: Tooltip(
                        message: '${days[d]} ${hours[b]} h: ${counts[d][b]} carreras',
                        child: Container(
                          height: 26,
                          margin: const EdgeInsets.symmetric(horizontal: 1.5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: counts[d][b] == 0 ? AppTheme.surfaceAlt : AppTheme.primary.withValues(alpha: 0.18 + 0.82 * counts[d][b] / max),
                            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                          ),
                          child: counts[d][b] == 0 ? null : Text('${counts[d][b]}', style: AppTheme.mono(size: 10, color: Colors.white)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
      hint: 'Carreras por día y hora de inicio: úsalo para programar las salidas grupales.',
    );
  }

  Widget _distances(Map dash) {
    final list = (dash['distances'] as List).cast<Map>();
    final total = list.fold<num>(0, (a, b) => a + (b['runs'] as num));
    return _section(
      'Distancias',
      Column(
        children: [
          for (final b in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  SizedBox(width: 72, child: Text(b['label'].toString(), style: AppTheme.bodySmall)),
                  Expanded(child: RfProgressBar(percent: total == 0 ? 0 : (b['runs'] as num) * 100 / total, color: AppTheme.secondary)),
                  SizedBox(width: 40, child: Text('${b['runs']}', textAlign: TextAlign.right, style: AppTheme.mono(size: 12))),
                ],
              ),
            ),
          Text(
            '${(dash['totals'] as Map)['runs']} carreras · ${fmtKm((dash['totals'] as Map)['km'] as num, decimals: 0)} en $_weeks semanas',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
          ),
        ],
      ),
    );
  }

  Widget _inactive(Map dash) {
    final list = (dash['inactive'] as List).cast<Map>();
    return _section(
      'Sin correr hace ${dash['inactiveDays']} días o más',
      list.isEmpty
          ? Text('¡Todos están corriendo! 🎉', style: AppTheme.bodyMedium)
          : Column(
            children: [
              for (final m in list)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text((m['user'] as Map)['name'].toString(), style: AppTheme.bodyMedium)),
                      Text('última: ${lastRunLabel(m['lastRunAt'])}', style: AppTheme.mono(size: 11, color: AppTheme.gold)),
                    ],
                  ),
                ),
            ],
          ),
      hint: 'Solo lo ven los organizadores. Un mensaje a tiempo ayuda a que no abandonen.',
    );
  }

  Widget _membersTable(Map dash) {
    final weeks = dash['weeks'] as num;
    final rows = (dash['members'] as List).cast<Map>().toList();
    num? key(Map m) => switch (_sortColumn) {
      1 => m['km'] as num,
      2 => m['runs'] as num,
      3 => m['weeksActive'] as num,
      4 => m['avgPace'] as num?,
      5 => m['longestKm'] as num,
      6 => parseDate(m['lastRunAt'])?.millisecondsSinceEpoch,
      _ => null,
    };
    if (_sortColumn == 0) {
      rows.sort((a, b) => (a['user']['name'] as String).compareTo(b['user']['name'] as String) * (_sortAsc ? 1 : -1));
    } else {
      rows.sort((a, b) {
        final ka = key(a), kb = key(b);
        if (ka == null && kb == null) return 0;
        if (ka == null) return 1; // sin dato siempre al final
        if (kb == null) return -1;
        return ka.compareTo(kb) * (_sortAsc ? 1 : -1);
      });
    }
    void sort(int i, bool asc) => setState(() {
      _sortColumn = i;
      _sortAsc = asc;
    });
    DataColumn col(String label, {bool numeric = true}) => DataColumn(label: Text(label), numeric: numeric, onSort: sort);
    Widget trend(String? t) => switch (t) {
      'up' => const Icon(Icons.trending_up, size: 18, color: AppTheme.tertiary),
      'down' => const Icon(Icons.trending_down, size: 18, color: AppTheme.error),
      'new' => Text('nuevo', style: AppTheme.mono(size: 11, color: AppTheme.secondary)),
      _ => const Icon(Icons.trending_flat, size: 18, color: AppTheme.grey),
    };
    return _section(
      'Miembros',
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          sortColumnIndex: _sortColumn,
          sortAscending: _sortAsc,
          headingTextStyle: AppTheme.mono(size: 11, color: AppTheme.grey),
          dataTextStyle: AppTheme.bodyMedium,
          columnSpacing: 28,
          columns: [
            col('Miembro', numeric: false),
            col('Km'),
            col('Carreras'),
            col('Constancia'),
            col('Ritmo'),
            col('Más larga'),
            col('Última'),
            const DataColumn(label: Text('28 d')),
          ],
          rows: [
            for (final m in rows)
              DataRow(
                cells: [
                  DataCell(Text((m['user'] as Map)['name'].toString())),
                  DataCell(Text((m['km'] as num).toStringAsFixed(1), style: AppTheme.mono(size: 13))),
                  DataCell(Text('${m['runs']}', style: AppTheme.mono(size: 13))),
                  DataCell(Text('${m['weeksActive']}/$weeks sem', style: AppTheme.mono(size: 13))),
                  DataCell(Text(m['avgPace'] == null ? '—' : fmtSec((m['avgPace'] as num) * 60), style: AppTheme.mono(size: 13))),
                  DataCell(Text((m['longestKm'] as num) > 0 ? fmtKm(m['longestKm'] as num) : '—', style: AppTheme.mono(size: 13))),
                  DataCell(Text(lastRunLabel(m['lastRunAt']), style: AppTheme.bodySmall)),
                  DataCell(Tooltip(message: '${m['periodKm']} km vs ${m['prevPeriodKm']} km', child: trend(m['trend']?.toString()))),
                ],
              ),
          ],
        ),
      ),
      hint: 'Constancia = semanas con al menos una carrera. Toca una columna para ordenar.',
    );
  }
}
