import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../config/breakpoints.dart';
import '../../config/theme.dart';
import '../../services/map_tile_cache.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../run_features/outings/outing_map.dart' show routeFromJson;
import '../run_features/rf_common.dart';

/// Colores de las carreras comparadas (1.ª, 2.ª, 3.ª).
const List<Color> kCompareColors = [AppTheme.primary, Color(0xFF4EA8DE), AppTheme.tertiary];

const int kMaxCompare = 3;

/// "+0:12" (más lento) / "−0:05" (más rápido) / "0:00".
String fmtGap(num sec) {
  final s = sec.round();
  if (s == 0) return '0:00';
  return '${s > 0 ? '+' : '−'}${fmtSec(s.abs())}';
}

/// Índice de la carrera con el km `km` más rápido, o null si ninguna lo tiene completo.
int? fastestAt(List<Map> runs, int km) {
  int? best;
  num? bestSec;
  for (var i = 0; i < runs.length; i++) {
    final splits = ((runs[i]['splits'] as List?) ?? const []).cast<Map>();
    final s = splits.where((x) => x['km'] == km && x['partial'] != true).firstOrNull;
    if (s == null) continue;
    final sec = s['sec'] as num;
    if (bestSec == null || sec < bestSec) {
      best = i;
      bestSec = sec;
    }
  }
  return best;
}

/// Comparar hasta 3 carreras (mías o de compañeros de club): rutas en el
/// mapa, ritmo y altitud por km, "fantasma" (cuánto adelante o atrás vas en
/// cada punto) y parciales lado a lado.
class RunCompareScreen extends StatefulWidget {
  final List<String> initialCodes;

  /// En el Panel de escritorio: sin botón atrás.
  final bool embedded;

  const RunCompareScreen({super.key, this.initialCodes = const [], this.embedded = false});

  @override
  State<RunCompareScreen> createState() => _RunCompareScreenState();
}

class _RunCompareScreenState extends State<RunCompareScreen> {
  final _api = RunFeaturesApi.instance;
  late final List<String> _codes = [...widget.initialCodes.take(kMaxCompare)];
  Map<String, dynamic>? _data;
  bool _loading = false;
  String? _error;
  late final Future<List<Map>> _mine = _loadMine();
  late final Future<List<Map>> _club = _loadClub();

  @override
  void initState() {
    super.initState();
    if (_codes.isNotEmpty) _compare();
  }

  Future<List<Map>> _loadMine() async {
    final d = await _api.mySessions();
    return (d['sessions'] as List).cast<Map>().where((s) => s['status'] == 'completed' && ((s['totalDistance'] as num?) ?? 0) > 0.2).toList();
  }

  Future<List<Map>> _loadClub() async {
    final d = await _api.feed();
    return (d['items'] as List).cast<Map>().where((s) => s['isMine'] != true && s['status'] == 'completed').toList();
  }

  Future<void> _compare() async {
    if (_codes.isEmpty) {
      setState(() => _data = null);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await _api.compareRuns(_codes);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = rfError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toggle(String code) {
    setState(() {
      if (_codes.contains(code)) {
        _codes.remove(code);
      } else if (_codes.length >= kMaxCompare) {
        rfSnack(context, 'Compara hasta $kMaxCompare carreras a la vez');
        return;
      } else {
        _codes.add(code);
      }
    });
    _compare();
  }

  Future<void> _openPicker() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.background,
      builder: (sheet) => SizedBox(height: MediaQuery.of(context).size.height * 0.8, child: StatefulBuilder(builder: (c, set) => _picker(onChanged: () => set(() {})))),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: const Text('Comparar carreras'),
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= Breakpoints.wide;
          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 340, child: _picker()),
                const VerticalDivider(width: 1, color: AppTheme.border),
                Expanded(child: _results(wide: true)),
              ],
            );
          }
          if (_codes.isEmpty) return _picker();
          return _results(wide: false);
        },
      ),
      floatingActionButton:
          MediaQuery.of(context).size.width < Breakpoints.wide && _codes.isNotEmpty
              ? FloatingActionButton.extended(onPressed: _openPicker, icon: const Icon(Icons.playlist_add_check), label: const Text('Elegir'))
              : null,
    );
  }

  // ---------- Selector ----------

  Widget _picker({VoidCallback? onChanged}) {
    Widget list(Future<List<Map>> future, {required bool club}) {
      return FutureBuilder<List<Map>>(
        future: future,
        builder: (context, snap) {
          if (snap.hasError) return Padding(padding: const EdgeInsets.all(16), child: Text(rfError(snap.error!)));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final items = snap.data!;
          if (items.isEmpty) {
            return RfEmpty(
              icon: club ? Icons.groups_outlined : Icons.directions_run,
              title: club ? 'Sin carreras del club' : 'Aún no tienes carreras',
              subtitle: club ? 'Aquí salen las carreras públicas de tus compañeros de las últimas 3 semanas.' : null,
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final s = items[i];
              final code = s['code'].toString();
              final idx = _codes.indexOf(code);
              final runner = s['runner'] as Map?;
              final String? name = club && runner != null ? runner['name']?.toString() : null;
              return ListTile(
                dense: true,
                onTap: () {
                  _toggle(code);
                  onChanged?.call();
                },
                leading: Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: idx >= 0 ? kCompareColors[idx] : Colors.transparent,
                    border: Border.all(color: idx >= 0 ? kCompareColors[idx] : AppTheme.borderStrong, width: 2),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  ),
                  child: idx >= 0 ? Text('${idx + 1}', style: AppTheme.mono(size: 11, weight: FontWeight.w700, color: Colors.white)) : null,
                ),
                title: Text(name != null ? '$name · ${s['title']}' : s['title'].toString(), overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${fmtDayTime(s['startedAt'])} · ${fmtKm(s['totalDistance'] as num?)} · ${fmtPaceMin(s['avgPace'] as num?)}',
                  style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                ),
              );
            },
          );
        },
      );
    }

    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'Elige hasta $kMaxCompare carreras. La primera es la referencia del "fantasma".',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
          ),
          const TabBar(tabs: [Tab(text: 'Mías'), Tab(text: 'Del club')]),
          Expanded(child: TabBarView(children: [list(_mine, club: false), list(_club, club: true)])),
        ],
      ),
    );
  }

  // ---------- Resultados ----------

  Widget _results({required bool wide}) {
    if (_codes.isEmpty) {
      return const RfEmpty(
        icon: Icons.compare_arrows,
        title: 'Compara tus carreras',
        subtitle: 'Elige dos o tres a la izquierda: el mismo recorrido en distintas semanas, tu fondo vs el de un compañero…',
      );
    }
    if (_data == null) {
      if (_error != null) return RfEmpty(icon: Icons.error_outline, title: 'No se pudo comparar', subtitle: _error);
      return const Center(child: CircularProgressIndicator());
    }
    final runs = (_data!['runs'] as List).cast<Map>();
    final gaps = (_data!['gaps'] as List).cast<Map>();
    final charts = <Widget>[
      _card('Ritmo por km', _paceChart(runs), hint: 'Más abajo = más rápido.'),
      if (runs.length > 1 && gaps.any((g) => (g['points'] as List).length > 1))
        _card(
          'Fantasma: ventaja frente a ${_label(runs[0])}',
          _gapChart(runs, gaps),
          hint: 'Sobre 0 = vas detrás (más lento); bajo 0 = vas adelante.',
        ),
      if (runs.any((r) => (r['elevation'] as List).length > 1)) _card('Altitud', _elevationChart(runs)),
    ];
    final mapAndSummary = <Widget>[_legend(runs), _summary(runs), _card('Recorridos', SizedBox(height: wide ? 340 : 240, child: _map(runs)))];
    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: mapAndSummary)),
                  const SizedBox(width: 16),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: charts)),
                ],
              )
            else ...[...mapAndSummary, ...charts],
            _card('Parciales', _splitsTable(runs), hint: 'En verde, el km más rápido de cada fila.'),
          ],
        ),
        if (_loading) const Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator(minHeight: 2)),
      ],
    );
  }

  String _label(Map r) => r['isMine'] == true ? fmtDay(r['startedAt']) : '${(r['runner'] as Map)['name']} ${fmtDay(r['startedAt'])}';

  Widget _card(String title, Widget child, {String? hint}) {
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

  Widget _legend(List<Map> runs) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < runs.length; i++)
            InputChip(
              avatar: CircleAvatar(backgroundColor: kCompareColors[i], radius: 6),
              label: Text('${runs[i]['title']} · ${_label(runs[i])}'),
              onDeleted: () => _toggle(runs[i]['code'].toString()),
            ),
        ],
      ),
    );
  }

  Widget _summary(List<Map> runs) {
    String num2(Map r, String k, String Function(num) f) => r[k] == null ? '—' : f(r[k] as num);
    final rows = <(String, String Function(Map))>[
      ('Distancia', (r) => fmtKm(r['distanceKm'] as num?, decimals: 2)),
      ('Tiempo total', (r) => num2(r, 'elapsedSec', fmtSec)),
      ('En movimiento', (r) => num2(r, 'movingSec', fmtSec)),
      ('Ritmo medio', (r) => fmtPaceMin(r['avgPace'] as num?)),
      ('Km más rápido', (r) => r['fastestKm'] == null ? '—' : '${fmtSec(r['fastestKm']['sec'] as num)} · km ${r['fastestKm']['km']}'),
      ('Desnivel +', (r) => r['elevationGain'] == null ? '—' : '${r['elevationGain']} m'),
    ];
    return _card(
      'Resumen',
      Table(
        columnWidths: const {0: FlexColumnWidth(1.2)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            children: [
              const SizedBox.shrink(),
              for (var i = 0; i < runs.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Container(height: 3, margin: const EdgeInsets.only(right: 12), color: kCompareColors[i]),
                ),
            ],
          ),
          for (final row in rows)
            TableRow(
              children: [
                Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(row.$1, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))),
                for (final r in runs) Padding(padding: const EdgeInsets.only(right: 10), child: Text(row.$2(r), style: AppTheme.mono(size: 13))),
              ],
            ),
        ],
      ),
    );
  }

  Widget _map(List<Map> runs) {
    final routes = [for (final r in runs) routeFromJson(r['route'])];
    final all = routes.expand((r) => r).toList();
    if (all.length < 2) return Center(child: Text('Sin recorrido GPS', style: AppTheme.bodySmall));
    return ClipRRect(
      borderRadius: AppTheme.corners,
      child: FlutterMap(
        key: ValueKey(_codes.join(',')),
        options: MapOptions(initialCameraFit: CameraFit.bounds(bounds: LatLngBounds.fromPoints(all), padding: const EdgeInsets.all(24))),
        children: [
          TileLayer(
            urlTemplate: MapTileCache.urlTemplate,
            userAgentPackageName: MapTileCache.userAgentPackageName,
            tileProvider: CachedTileProvider(),
            maxZoom: 19,
          ),
          PolylineLayer(
            polylines: [
              for (var i = routes.length - 1; i >= 0; i--)
                if (routes[i].length > 1) Polyline(points: routes[i], strokeWidth: 4, color: kCompareColors[i].withValues(alpha: 0.85)),
            ],
          ),
          MarkerLayer(
            markers: [
              for (var i = 0; i < routes.length; i++)
                if (routes[i].isNotEmpty)
                  Marker(
                    point: routes[i].first,
                    width: 14,
                    height: 14,
                    child: Container(decoration: BoxDecoration(color: kCompareColors[i], shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2))),
                  ),
            ],
          ),
          RichAttributionWidget(attributions: [TextSourceAttribution(MapTileCache.attribution)]),
        ],
      ),
    );
  }

  /// Cada cuántos km poner una etiqueta en el eje X (1, 2, 5 o 10).
  static double kmInterval(double maxKm) => maxKm > 40 ? 10 : maxKm > 20 ? 5 : maxKm > 10 ? 2 : 1;

  FlTitlesData _titles({required String Function(double) left, double? leftReserved, double maxKm = 10}) => FlTitlesData(
    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: leftReserved ?? 44,
        getTitlesWidget: (v, m) => v == m.max || v == m.min ? const SizedBox.shrink() : Text(left(v), style: AppTheme.mono(size: 10, color: AppTheme.grey)),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 22,
        interval: kmInterval(maxKm),
        // Solo km enteros: el primer valor del eje puede ser 0,1 y se encimaba con "1 km".
        getTitlesWidget:
            (v, m) => v == m.max || v % 1 != 0 ? const SizedBox.shrink() : Text('${v.toInt()} km', style: AppTheme.mono(size: 10, color: AppTheme.grey)),
      ),
    ),
  );

  double _maxKm(List<List<FlSpot>> series) => series.expand((s) => s).fold<double>(1, (a, p) => p.x > a ? p.x : a);

  LineChartBarData _line(List<FlSpot> spots, Color color, {bool area = false}) => LineChartBarData(
    spots: spots,
    color: color,
    barWidth: 2.5,
    isCurved: true,
    curveSmoothness: 0.2,
    preventCurveOverShooting: true,
    dotData: const FlDotData(show: false),
    belowBarData: BarAreaData(show: area, color: color.withValues(alpha: 0.12)),
  );

  LineTouchData _touch(String Function(double y) fmt) => LineTouchData(
    touchTooltipData: LineTouchTooltipData(
      getTooltipColor: (_) => AppTheme.surfaceAlt,
      getTooltipItems:
          (items) => [
            for (final s in items)
              LineTooltipItem('${s.x.toStringAsFixed(1)} km · ${fmt(s.y)}', AppTheme.mono(size: 11, color: kCompareColors[s.barIndex % kCompareColors.length])),
          ],
    ),
  );

  Widget _paceChart(List<Map> runs) {
    final series = [
      for (final r in runs) [for (final p in (r['pace'] as List).cast<Map>()) FlSpot((p['d'] as num).toDouble(), (p['pace'] as num).toDouble())],
    ];
    final ys = series.expand((s) => s.map((p) => p.y)).toList();
    if (ys.isEmpty) return Text('Sin datos de ritmo', style: AppTheme.bodySmall);
    ys.sort();
    // Recorta extremos (paradas) para que no aplasten la gráfica.
    final lo = ys[(ys.length * 0.02).floor()] - 0.2;
    final hi = ys[((ys.length - 1) * 0.98).floor()] + 0.2;
    return SizedBox(
      height: 220,
      child: LineChart(
        LineChartData(
          minY: lo,
          maxY: hi,
          clipData: const FlClipData.all(),
          gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => const FlLine(color: AppTheme.border, strokeWidth: 1)),
          borderData: FlBorderData(show: false),
          titlesData: _titles(left: (v) => fmtSec(v * 60), maxKm: _maxKm(series)),
          lineTouchData: _touch((y) => fmtPaceMin(y)),
          lineBarsData: [for (var i = 0; i < series.length; i++) _line(series[i], kCompareColors[i])],
        ),
      ),
    );
  }

  Widget _gapChart(List<Map> runs, List<Map> gaps) {
    final series = <(int, List<FlSpot>)>[];
    for (final g in gaps) {
      final i = runs.indexWhere((r) => r['code'] == g['code']);
      if (i < 0) continue;
      series.add((i, [for (final p in (g['points'] as List).cast<Map>()) FlSpot((p['d'] as num).toDouble(), (p['sec'] as num).toDouble())]));
    }
    final ys = series.expand((s) => s.$2.map((p) => p.y)).toList();
    final m = ys.fold<double>(10, (a, b) => b.abs() > a ? b.abs() : a) * 1.15;
    return SizedBox(
      height: 200,
      child: LineChart(
        LineChartData(
          minY: -m,
          maxY: m,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: m,
            getDrawingHorizontalLine: (v) => FlLine(color: v == 0 ? AppTheme.grey : AppTheme.border, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: _titles(left: (v) => fmtGap(v), maxKm: _maxKm([for (final x in series) x.$2])),
          lineTouchData: _touch((y) => fmtGap(y)),
          lineBarsData: [for (final s in series) _line(s.$2, kCompareColors[s.$1], area: true)],
        ),
      ),
    );
  }

  Widget _elevationChart(List<Map> runs) {
    final series = [
      for (final r in runs) [for (final p in (r['elevation'] as List).cast<Map>()) FlSpot((p['d'] as num).toDouble(), (p['ele'] as num).toDouble())],
    ];
    final ys = series.expand((s) => s.map((p) => p.y));
    final lo = ys.reduce((a, b) => a < b ? a : b);
    final hi = ys.reduce((a, b) => a > b ? a : b);
    return SizedBox(
      height: 160,
      child: LineChart(
        LineChartData(
          minY: lo - 5,
          maxY: hi + 5,
          gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => const FlLine(color: AppTheme.border, strokeWidth: 1)),
          borderData: FlBorderData(show: false),
          titlesData: _titles(left: (v) => '${v.round()} m', leftReserved: 48, maxKm: _maxKm(series)),
          lineTouchData: _touch((y) => '${y.round()} m'),
          lineBarsData: [for (var i = 0; i < series.length; i++) if (series[i].length > 1) _line(series[i], kCompareColors[i], area: true)],
        ),
      ),
    );
  }

  Widget _splitsTable(List<Map> runs) {
    final maxKm = runs.fold<int>(0, (a, r) {
      final n = ((r['splits'] as List?) ?? const []).length;
      return n > a ? n : a;
    });
    if (maxKm == 0) return Text('Sin parciales', style: AppTheme.bodySmall);
    Widget cell(Map? s, {bool best = false, num? vs}) {
      if (s == null) return Text('—', style: AppTheme.mono(size: 13, color: AppTheme.darkGrey));
      final sec = s['sec'] as num;
      final pace = s['partial'] == true ? sec / ((s['meters'] as num) / 1000) : sec;
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(text: fmtSec(pace), style: AppTheme.mono(size: 13, color: best ? AppTheme.tertiary : AppTheme.white, weight: best ? FontWeight.w700 : FontWeight.w500)),
            if (vs != null && s['partial'] != true)
              TextSpan(text: '  ${fmtGap(sec - vs)}', style: AppTheme.mono(size: 10, color: sec - vs > 0 ? AppTheme.error : AppTheme.tertiary)),
          ],
        ),
      );
    }

    return Table(
      columnWidths: const {0: FixedColumnWidth(56)},
      children: [
        TableRow(
          children: [
            Text('Km', style: AppTheme.mono(size: 11, color: AppTheme.grey)),
            for (var i = 0; i < runs.length; i++)
              Padding(padding: const EdgeInsets.only(bottom: 6, right: 12), child: Container(height: 3, color: kCompareColors[i])),
          ],
        ),
        for (var k = 0; k < maxKm; k++)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text('${k + 1}', style: AppTheme.mono(size: 12, color: AppTheme.grey)),
              ),
              for (var i = 0; i < runs.length; i++)
                Builder(
                  builder: (_) {
                    final splits = ((runs[i]['splits'] as List?) ?? const []).cast<Map>();
                    final s = k < splits.length ? splits[k] : null;
                    final base = ((runs[0]['splits'] as List?) ?? const []).cast<Map>();
                    final vs = i > 0 && k < base.length && base[k]['partial'] != true ? base[k]['sec'] as num : null;
                    return cell(s, best: runs.length > 1 && fastestAt(runs, k + 1) == i, vs: vs);
                  },
                ),
            ],
          ),
      ],
    );
  }
}

/// Botón para abrir el comparador desde el detalle de una carrera.
class CompareRunButton extends StatelessWidget {
  final String code;

  const CompareRunButton({super.key, required this.code});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Comparar con otra carrera',
      icon: const Icon(Icons.compare_arrows),
      onPressed: () => pushScreen(context, RunCompareScreen(initialCodes: [code])),
    );
  }
}
