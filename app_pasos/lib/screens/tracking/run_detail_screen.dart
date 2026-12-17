import 'dart:convert';

import '../../utils/live_speed.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:latlong2/latlong.dart';

import 'package:app_pasos/config/api.dart';
import 'package:app_pasos/config/http_client.dart';
import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/screens/share_aura/cover_editor_screen.dart';
import 'package:app_pasos/screens/run_features/segments_screen.dart';
import 'package:app_pasos/screens/tracking/route_3d_screen.dart';
import 'package:app_pasos/screens/tracking/run_compare_screen.dart';
import 'package:app_pasos/services/map_tile_cache.dart';
import 'package:app_pasos/services/tracking_trash_api.dart';
import 'package:app_pasos/utils/run_analysis.dart';

/// Detalle de una carrera grabada ("Mis carreras"): mapa coloreado por ritmo,
/// totales, parciales por km, gráfico de ritmo y perfil de elevación.
/// Devuelve `true` al cerrar si la carrera se movió a la papelera.
class RunDetailScreen extends StatefulWidget {
  /// Fila de `GET /tracking/sessions` (code, title, startedAt, endedAt,
  /// totalDistance, avgPace, cheersCount…).
  final Map<String, dynamic> session;

  /// Espectador viendo una carrera ajena ya finalizada: sin eliminar.
  final bool readOnly;

  /// Abre la galería de portadas en cuanto carga el recorrido.
  final bool openCover;

  const RunDetailScreen({super.key, required this.session, this.readOnly = false, this.openCover = false});

  @override
  State<RunDetailScreen> createState() => _RunDetailScreenState();
}

class _RunDetailScreenState extends State<RunDetailScreen> {
  final CachedTileProvider _tiles = CachedTileProvider();
  RunAnalysis? _run;
  String? _error;
  late bool _coverPending = widget.openCover;

  Map<String, dynamic> get _s => widget.session;
  String get _code => _s['code'].toString();
  String get _title => _s['title']?.toString() ?? 'Carrera en Vivo';

  DateTime? _date(dynamic v) =>
      v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final token = await const FlutterSecureStorage().read(key: 'auth_token');
      final r = await apiHttp
          .get(
            Uri.parse('${ApiConfig.baseUrl}/tracking/$_code/history?full=true&limit=5000'),
            headers: {if (token != null) 'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw Exception('Error del servidor (${r.statusCode})');
      final locs = (json.decode(r.body)['locations'] as List?) ?? const [];
      final start = _date(_s['startedAt']), end = _date(_s['endedAt']);
      final run = RunAnalysis.fromLocations(
        locs,
        sessionDistanceKm: (_s['totalDistance'] as num?)?.toDouble(),
        sessionDuration: start != null && end != null ? end.difference(start) : null,
      );
      if (!mounted) return;
      setState(() => _run = run);
      if (_coverPending) {
        _coverPending = false;
        _openCover(run);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'No se pudo cargar el recorrido. Revisa tu conexión.');
      }
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar carrera'),
        content: const Text('Irá a la papelera. Podrás recuperarla durante 15 días.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await TrackingTrashApi.moveToTrash(_code);
      messenger.showSnackBar(const SnackBar(content: Text('Movida a la papelera')));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  void _open3d(RunAnalysis run) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Route3DScreen.fromRun(run, title: _title, date: _date(_s['startedAt']), roomCode: _code),
      ),
    );
  }

  /// Recap de ánimos (para el diseño "Ánimos del Público"). Best-effort: si
  /// falla, usa solo el conteo de la lista.
  Future<Map<String, dynamic>?> _loadCheers() async {
    final count = (_s['cheersCount'] as num?)?.toInt() ?? 0;
    if (count <= 0) return null;
    try {
      final token = await const FlutterSecureStorage().read(key: 'auth_token');
      final r = await apiHttp.get(
        Uri.parse('${ApiConfig.baseUrl}/tracking/$_code/cheers'),
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 6));
      if (r.statusCode == 200) {
        final cheers = json.decode(r.body)['cheers'];
        if (cheers is Map) return Map<String, dynamic>.from(cheers);
      }
    } catch (_) {}
    return {'total': count};
  }

  Future<void> _openCover(RunAnalysis run) async {
    final cheers = await _loadCheers();
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CoverEditorScreen.forRun(
          distanceKm: run.distanceKm,
          duration: run.duration,
          pace: run.avgPace > 0 ? formatPace(run.avgPace) : null,
          routePoints: run.points.map((p) => p.latLng).toList(),
          routeTimes: run.points.map((p) => p.time).toList(),
          cheers: cheers,
          title: _title,
          date: _date(_s['startedAt']),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    return Scaffold(
      appBar: AppBar(
        title: Text(_title, overflow: TextOverflow.ellipsis),
        actions: [
          if (widget.session['code'] != null) CompareRunButton(code: widget.session['code'].toString()),
          IconButton(
            tooltip: 'Ver en 3D',
            icon: const Icon(Icons.view_in_ar),
            onPressed: run == null || run.points.length < 2 ? null : () => _open3d(run),
          ),
          IconButton(
            tooltip: 'Crear portada',
            icon: const Icon(Icons.auto_awesome),
            onPressed: run == null ? null : () => _openCover(run),
          ),
          if (!widget.readOnly)
            IconButton(
              tooltip: 'Crear segmento',
              icon: const Icon(Icons.flag_outlined),
              onPressed: run == null || run.points.length < 5
                  ? null
                  : () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => CreateSegmentScreen(run: run)),
                      ),
            ),
          if (!widget.readOnly)
            IconButton(
              tooltip: 'Eliminar',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
        ],
      ),
      body: _error != null
          ? _message(_error!, retry: true)
          : run == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    if (run.points.length >= 2)
                      SizedBox(height: 280, child: _map(run))
                    else
                      _message('Esta carrera no tiene recorrido GPS guardado.'),
                    _header(),
                    _stats(run),
                    if (run.points.length >= 2)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: FilledButton.icon(
                          key: const ValueKey('runDetail3d'),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.secondary,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: () => _open3d(run),
                          icon: const Icon(Icons.view_in_ar),
                          label: const Text('Ver en 3D y compartir en historias'),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: OutlinedButton.icon(
                        key: const ValueKey('runDetailCover'),
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        onPressed: () => _openCover(run),
                        icon: const Icon(Icons.auto_awesome_outlined),
                        label: const Text('Crear portada'),
                      ),
                    ),
                    if (run.splits.isNotEmpty) _splits(run),
                    if (run.paceSeries.length >= 2)
                      _chart(
                        title: 'Ritmo',
                        hint: 'Más arriba = más rápido',
                        points: run.paceSeries,
                        color: AppTheme.primary,
                        invert: true,
                        label: (v) => formatPace(v),
                      ),
                    if (run.elevation.length >= 2)
                      _chart(
                        title: 'Elevación',
                        hint: '+${run.elevationGain.round()} m de subida (GPS, aproximado)',
                        points: run.elevation,
                        color: AppTheme.secondary,
                        label: (v) => '${v.round()} m',
                      ),
                  ],
                ),
    );
  }

  Widget _message(String text, {bool retry = false}) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center, style: AppTheme.bodyMedium),
            if (retry) ...[
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('Reintentar')),
            ],
          ],
        ),
      );

  // ---- Mapa: cada km pintado de verde (más rápido) a rojo (más lento).

  Color _paceColor(RunAnalysis run, double pace) {
    final fast = run.fastest?.pace, slow = run.slowest?.pace;
    if (fast == null || slow == null || slow - fast < 0.05) return AppTheme.primary;
    final t = ((pace - fast) / (slow - fast)).clamp(0.0, 1.0);
    return Color.lerp(const Color(0xFF2ECC71), const Color(0xFFE74C3C), t)!;
  }

  List<Polyline> _coloredRoute(RunAnalysis run) {
    final lines = <Polyline>[];
    var current = <LatLng>[];
    RunSplit? currentSplit;
    for (final p in run.points) {
      final s = run.splitAt(p.km);
      if (currentSplit != null && s != currentSplit && current.isNotEmpty) {
        lines.add(Polyline(
          points: [...current, p.latLng],
          strokeWidth: 5,
          color: _paceColor(run, currentSplit.pace),
        ));
        current = [];
      }
      currentSplit = s;
      current.add(p.latLng);
    }
    if (current.length >= 2) {
      lines.add(Polyline(
        points: current,
        strokeWidth: 5,
        color: currentSplit == null ? AppTheme.primary : _paceColor(run, currentSplit.pace),
      ));
    }
    return lines;
  }

  Widget _map(RunAnalysis run) {
    final pts = run.points.map((p) => p.latLng).toList();
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(pts),
          padding: const EdgeInsets.all(32),
        ),
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag | InteractiveFlag.doubleTapZoom,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: MapTileCache.urlTemplate,
          userAgentPackageName: 'com.hybridpace.app',
          tileProvider: _tiles,
          maxZoom: 19,
        ),
        PolylineLayer(polylines: _coloredRoute(run)),
        MarkerLayer(markers: [
          Marker(
            point: pts.first,
            width: 30,
            height: 30,
            child: const Icon(Icons.play_circle_fill, color: AppTheme.tertiary, size: 28),
          ),
          Marker(
            point: pts.last,
            width: 32,
            height: 32,
            child: const Icon(Icons.sports_score, color: AppTheme.error, size: 30),
          ),
        ]),
        RichAttributionWidget(attributions: [TextSourceAttribution(MapTileCache.attribution)]),
      ],
    );
  }

  // ---- Totales

  Widget _header() {
    final d = _date(_s['startedAt']);
    String two(int n) => n.toString().padLeft(2, '0');
    final when = d == null
        ? ''
        : '${two(d.day)}/${two(d.month)}/${d.year} · ${two(d.hour)}:${two(d.minute)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(when, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
    );
  }

  Widget _stats(RunAnalysis run) {
    final cheers = (_s['cheersCount'] as num?)?.toInt() ?? 0;
    final fastest = run.fastest;
    final ride = _s['sport'] == 'ride';
    final tiles = <(String, String)>[
      ('Distancia', '${run.distanceKm.toStringAsFixed(2)} km'),
      ('Tiempo', formatRunDuration(run.duration)),
      // En bici, velocidad (km/h) en vez de ritmo.
      if (ride)
        ('Velocidad media', liveSpeedOrPace(run.avgPace, 'ride').value)
      else
        ('Ritmo medio', '${formatPace(run.avgPace)} /km'),
      if (fastest != null)
        ride
            ? ('Mejor km', '${liveSpeedOrPace(fastest.pace, 'ride').value} (km ${fastest.number})')
            : ('Mejor km', '${formatPace(fastest.pace)} (km ${fastest.number})'),
      if (run.elevation.length >= 2) ('Subida', '+${run.elevationGain.round()} m'),
      if (cheers > 0) ('Ánimos', '🔥 $cheers'),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        runSpacing: 12,
        children: [
          for (final t in tiles)
            FractionallySizedBox(
              widthFactor: 0.5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.$1, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                  const SizedBox(height: 2),
                  Text(t.$2, style: AppTheme.titleLarge),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ---- Parciales por km

  Widget _splits(RunAnalysis run) {
    final fastest = run.fastest, slowest = run.slowest;
    // Barra más larga = km más rápido (velocidad relativa).
    final maxSpeed = run.splits.map((s) => 1 / s.pace).reduce((a, b) => a > b ? a : b);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Parciales', style: AppTheme.titleMedium),
          const SizedBox(height: 8),
          for (final s in run.splits)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: Text(
                      s.partial ? '${s.km.toStringAsFixed(2)} km' : 'Km ${s.number}',
                      style: AppTheme.bodySmall,
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Text(
                      formatPace(s.pace),
                      style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: (1 / s.pace) / maxSpeed,
                        minHeight: 10,
                        backgroundColor: Colors.white.withValues(alpha: 0.05),
                        color: _paceColor(run, s.pace),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 28,
                    child: Text(
                      s == fastest ? '⚡' : (s == slowest && fastest != slowest ? '🐢' : ''),
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Text(
            _s['sport'] == 'ride' ? 'Tiempo de cada km. ⚡ km más rápido · 🐢 más lento' : 'Ritmo en min/km. ⚡ km más rápido · 🐢 más lento',
            style: AppTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  // ---- Gráficos (ritmo invertido: un ritmo más bajo es más rápido y va arriba).

  Widget _chart({
    required String title,
    required String hint,
    required List<ChartPoint> points,
    required Color color,
    required String Function(double) label,
    bool invert = false,
  }) {
    final sign = invert ? -1.0 : 1.0;
    final spots = [for (final p in points) FlSpot(p.km, sign * p.value)];
    final ys = spots.map((s) => s.y);
    final minY = ys.reduce((a, b) => a < b ? a : b);
    final maxY = ys.reduce((a, b) => a > b ? a : b);
    final pad = ((maxY - minY) * 0.15).clamp(invert ? 0.1 : 5.0, 200.0);
    final axis = TextStyle(color: AppTheme.darkGrey, fontSize: 11);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTheme.titleMedium),
          Text(hint, style: AppTheme.bodySmall),
          const SizedBox(height: 12),
          SizedBox(
            height: 160,
            child: LineChart(
              LineChartData(
                minY: minY - pad,
                maxY: maxY + pad,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => AppTheme.surfaceAlt,
                    getTooltipItems: (items) => items
                        .map((it) => LineTooltipItem(
                              'km ${it.x.toStringAsFixed(1)}\n${label(sign * it.y)}',
                              const TextStyle(color: Colors.white, fontSize: 12),
                            ))
                        .toList(),
                  ),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      getTitlesWidget: (v, meta) {
                        // Solo extremos para no amontonar etiquetas.
                        if (v != meta.min && v != meta.max) return const SizedBox.shrink();
                        return Text(label(sign * v), style: axis);
                      },
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 20,
                      getTitlesWidget: (v, meta) => Text('${v.round()}', style: axis),
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    isCurved: true,
                    preventCurveOverShooting: true,
                    barWidth: 2,
                    color: color,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(show: true, color: color.withValues(alpha: 0.18)),
                  ),
                ],
              ),
            ),
          ),
          Text('km', style: AppTheme.bodySmall),
        ],
      ),
    );
  }
}
