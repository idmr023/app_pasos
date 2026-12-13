import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../config/breakpoints.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/map_tile_cache.dart';
import '../../services/run_features_api.dart';
import '../run_features/outings/outing_map.dart' show kLimaCenter, routeFromJson;
import '../run_features/rf_common.dart';
import '../tracking/tracking_spectator_screen.dart';

/// Colores para distinguir corredores en el mapa (estables por código de sala).
const List<Color> kRunnerColors = [
  AppTheme.primary,
  Color(0xFF4EA8DE),
  AppTheme.tertiary,
  AppTheme.gold,
  Color(0xFFB57EDC),
  Color(0xFFE86FA0),
  Color(0xFF3CC8C8),
  Color(0xFFFF8A4C),
];

Color runnerColor(String code) => kRunnerColors[code.codeUnits.fold<int>(0, (a, b) => a + b) % kRunnerColors.length];

/// Iniciales para el marcador ("María Huamán" → "MH").
String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts[1][0] : '')).toUpperCase();
}

/// Un corredor en vivo con su recorrido acumulado.
class LiveRunner {
  final String code;
  final String name;
  final String title;
  final double distanceKm;
  final double? pace;
  final int elapsedSec;
  final bool stale;
  final LatLng? position;
  final List<LatLng> trail;

  const LiveRunner({
    required this.code,
    required this.name,
    required this.title,
    required this.distanceKm,
    required this.pace,
    required this.elapsedSec,
    required this.stale,
    required this.position,
    required this.trail,
  });
}

/// Recorrido máximo que se guarda por corredor (≈ 2 h a 1 punto cada 4 s).
const int kMaxLiveTrail = 2000;

/// Une la respuesta de `GET /clubs/:id/live` con lo que ya se tenía: si el
/// corredor viene `full` se reemplaza su recorrido; si no, se agregan los
/// puntos nuevos. Quien ya no aparece terminó su carrera y se quita.
Map<String, LiveRunner> mergeLiveRunners(Map<String, LiveRunner> prev, List runners) {
  final out = <String, LiveRunner>{};
  for (final r in runners.cast<Map>()) {
    final code = r['code'].toString();
    final pts = routeFromJson(r['trail']);
    final before = prev[code];
    var trail = r['full'] == true || before == null ? pts : [...before.trail, ...pts];
    if (trail.length > kMaxLiveTrail) trail = trail.sublist(trail.length - kMaxLiveTrail);
    final pos = r['position'] as List?;
    out[code] = LiveRunner(
      code: code,
      name: (r['runner'] as Map?)?['name']?.toString() ?? 'Corredor',
      title: r['title']?.toString() ?? '',
      distanceKm: (r['distanceKm'] as num?)?.toDouble() ?? 0,
      pace: (r['pace'] as num?)?.toDouble(),
      elapsedSec: (r['elapsedSec'] as num?)?.toInt() ?? 0,
      stale: r['stale'] == true,
      position: pos == null || pos.length < 2 ? before?.position : LatLng((pos[0] as num).toDouble(), (pos[1] as num).toDouble()),
      trail: trail,
    );
  }
  return out;
}

/// Mapa en vivo del club: todos los miembros que corren ahora con su
/// recorrido, km, ritmo de los últimos minutos y tiempo. Se actualiza cada
/// 15 s pidiendo solo los puntos nuevos.
class ClubLiveMapScreen extends StatefulWidget {
  final String clubId;
  final String clubName;

  const ClubLiveMapScreen({super.key, required this.clubId, required this.clubName});

  static const Duration refreshEvery = Duration(seconds: 15);

  @override
  State<ClubLiveMapScreen> createState() => _ClubLiveMapScreenState();
}

class _ClubLiveMapScreenState extends State<ClubLiveMapScreen> {
  final _api = RunFeaturesApi.instance;
  final _map = MapController();
  final _tiles = CachedTileProvider();
  Map<String, LiveRunner> _runners = {};
  String? _since;
  DateTime? _fetchedAt;
  String? _selected;
  String? _error;
  bool _loading = true;
  bool _fitted = false;
  bool _mapReady = false;
  Timer? _poll;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(ClubLiveMapScreen.refreshEvery, (_) => _load());
    // El reloj de cada corredor avanza entre consultas.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _runners.isNotEmpty) setState(() {});
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await _api.clubLive(widget.clubId, since: _since, known: _runners.keys);
      if (!mounted) return;
      setState(() {
        _runners = mergeLiveRunners(_runners, d['runners'] as List);
        _since = d['now']?.toString();
        _fetchedAt = DateTime.now();
        _error = null;
        if (_selected != null && !_runners.containsKey(_selected)) _selected = null;
      });
      if (!_fitted) _fitAll();
      if (_selected != null) _follow(_runners[_selected]!);
    } catch (e) {
      if (mounted) setState(() => _error = rfError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _fitAll() {
    if (!_mapReady) return;
    final pts = [for (final r in _runners.values) ...r.trail, for (final r in _runners.values) if (r.position != null) r.position!];
    if (pts.isEmpty) return;
    _fitted = true;
    if (pts.length == 1 || LatLngBounds.fromPoints(pts).southWest == LatLngBounds.fromPoints(pts).northEast) {
      _map.move(pts.first, 16);
    } else {
      _map.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(pts), padding: const EdgeInsets.all(48), maxZoom: 17));
    }
  }

  void _follow(LiveRunner r) {
    if (_mapReady && r.position != null) _map.move(r.position!, _map.camera.zoom < 15 ? 16 : _map.camera.zoom);
  }

  void _select(LiveRunner r) {
    setState(() => _selected = _selected == r.code ? null : r.code);
    if (_selected != null) _follow(r);
  }

  void _watch(LiveRunner r) {
    final user = context.read<AuthProvider>().user;
    final name = (user?.displayName.isNotEmpty ?? false) ? user!.displayName : user?.username;
    Navigator.push(context, MaterialPageRoute(builder: (_) => TrackingSpectatorScreen(roomCode: r.code, spectatorName: name)));
  }

  int _elapsed(LiveRunner r) => r.elapsedSec + (_fetchedAt == null ? 0 : DateTime.now().difference(_fetchedAt!).inSeconds);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('En vivo · ${widget.clubName}'),
        actions: [
          IconButton(tooltip: 'Ver a todos', icon: const Icon(Icons.fit_screen), onPressed: _runners.isEmpty ? null : _fitAll),
          IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= Breakpoints.wide;
          final map = _mapView();
          final list = _list();
          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [Expanded(child: map), const VerticalDivider(width: 1, color: AppTheme.border), SizedBox(width: 340, child: list)],
            );
          }
          return Column(children: [Expanded(flex: 3, child: map), const Divider(height: 1, color: AppTheme.border), Expanded(flex: 2, child: list)]);
        },
      ),
    );
  }

  Widget _mapView() {
    final runners = _runners.values.toList();
    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: kLimaCenter,
            initialZoom: 12,
            onMapReady: () {
              _mapReady = true;
              if (!_fitted) _fitAll();
            },
          ),
          children: [
            TileLayer(
              urlTemplate: MapTileCache.urlTemplate,
              userAgentPackageName: MapTileCache.userAgentPackageName,
              tileProvider: _tiles,
              maxZoom: 19,
            ),
            PolylineLayer(
              polylines: [
                // El seleccionado al final: se dibuja encima de los demás.
                for (final r in [...runners.where((r) => r.code != _selected), ...runners.where((r) => r.code == _selected)])
                  if (r.trail.length > 1)
                    Polyline(
                      points: r.trail,
                      strokeWidth: r.code == _selected ? 6 : 4,
                      color: runnerColor(r.code).withValues(alpha: r.stale ? 0.45 : 0.9),
                    ),
              ],
            ),
            MarkerLayer(
              markers: [
                for (final r in runners)
                  if (r.position != null)
                    Marker(
                      point: r.position!,
                      width: r.code == _selected ? 150 : 40,
                      height: r.code == _selected ? 64 : 40,
                      alignment: Alignment.center,
                      child: GestureDetector(onTap: () => _select(r), child: _marker(r)),
                    ),
              ],
            ),
            RichAttributionWidget(attributions: [TextSourceAttribution(MapTileCache.attribution)]),
          ],
        ),
        if (!_loading && runners.isEmpty)
          Center(
            child: Container(
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.all(16),
              decoration: AppTheme.panel(color: AppTheme.background.withValues(alpha: 0.9)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.directions_run, color: AppTheme.darkGrey, size: 36),
                  const SizedBox(height: 8),
                  Text('Nadie del club está corriendo ahora', style: AppTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Cuando un miembro inicie una carrera pública aparecerá aquí con su recorrido.',
                    textAlign: TextAlign.center,
                    style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                  ),
                ],
              ),
            ),
          ),
        if (_error != null)
          Positioned(
            left: 12,
            right: 12,
            top: 12,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: AppTheme.accentPanel(accent: AppTheme.error),
              child: Text('Sin conexión: $_error', style: AppTheme.bodySmall),
            ),
          ),
      ],
    );
  }

  Widget _marker(LiveRunner r) {
    final color = runnerColor(r.code);
    final dot = Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: r.stale ? AppTheme.surfaceAlt : color,
        shape: BoxShape.circle,
        border: Border.all(color: r.stale ? color : Colors.white, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 6)],
      ),
      child: Text(initialsOf(r.name), style: AppTheme.mono(size: 12, weight: FontWeight.w700, color: r.stale ? color : Colors.white)),
    );
    if (r.code != _selected) return dot;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: AppTheme.background, borderRadius: AppTheme.corners, border: Border.all(color: color)),
          child: Text('${r.name.split(' ').first} · ${fmtKm(r.distanceKm, decimals: 2)}', style: AppTheme.mono(size: 11), overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(height: 2),
        dot,
      ],
    );
  }

  Widget _list() {
    final runners = _runners.values.toList();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppTheme.error, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                runners.isEmpty ? 'Nadie corriendo' : '${runners.length} corriendo ahora',
                style: AppTheme.titleMedium,
              ),
            ),
            Text('cada ${ClubLiveMapScreen.refreshEvery.inSeconds} s', style: AppTheme.mono(size: 11, color: AppTheme.darkGrey)),
          ],
        ),
        const SizedBox(height: 12),
        for (final r in runners)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: RfCard(
              padding: const EdgeInsets.all(12),
              color: r.code == _selected ? AppTheme.surfaceAlt : null,
              onTap: () => _select(r),
              child: Row(
                children: [
                  Container(width: 4, height: 44, color: runnerColor(r.code)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.name, style: AppTheme.titleMedium, overflow: TextOverflow.ellipsis),
                        Text(
                          [fmtKm(r.distanceKm, decimals: 2), fmtPaceMin(r.pace), fmtSec(_elapsed(r))].join(' · '),
                          style: AppTheme.mono(size: 12, color: AppTheme.white),
                        ),
                        Text(
                          r.stale ? 'Sin señal hace un rato' : r.title,
                          style: AppTheme.bodySmall.copyWith(color: r.stale ? AppTheme.gold : AppTheme.grey),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  TextButton(onPressed: () => _watch(r), child: const Text('Ver')),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
