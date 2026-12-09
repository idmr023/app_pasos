import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../config/theme.dart';
import '../../services/map_tile_cache.dart';
import '../../services/run_features_api.dart';
import '../../utils/run_analysis.dart';
import 'rf_common.dart';

/// Segmentos "rey de la montaña": tramos fijos con ranking. Se detectan solos
/// al terminar cada carrera.
class SegmentsScreen extends StatefulWidget {
  const SegmentsScreen({super.key});

  @override
  State<SegmentsScreen> createState() => _SegmentsScreenState();
}

class _SegmentsScreenState extends State<SegmentsScreen> {
  bool _nearby = false;
  Key _reloadKey = UniqueKey();

  Future<List<Map<String, dynamic>>> _load() async {
    Map<String, String>? q;
    if (_nearby) {
      final pos = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 10));
      q = {'lat': '${pos.latitude}', 'lng': '${pos.longitude}', 'radiusKm': '15'};
    }
    final d = await RunFeaturesApi.instance.get('/segments', q);
    return (d['segments'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Segmentos')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Míos'), icon: Icon(Icons.flag)),
                ButtonSegment(value: true, label: Text('Cerca de mí'), icon: Icon(Icons.near_me)),
              ],
              selected: {_nearby},
              onSelectionChanged: (v) => setState(() {
                _nearby = v.first;
                _reloadKey = UniqueKey();
              }),
            ),
          ),
          Expanded(
            child: LoadBuilder<List<Map<String, dynamic>>>(
              key: _reloadKey,
              load: _load,
              builder: (context, segs, reload) {
                if (segs.isEmpty) {
                  return ListView(children: [
                    RfEmpty(
                      icon: Icons.terrain,
                      title: _nearby ? 'No hay segmentos cerca' : 'Aún no tienes segmentos',
                      subtitle: 'Crea uno desde una carrera: Tracking → Mis carreras → abre una → 🚩 Crear segmento. '
                          'Elige el tramo (una subida, una vuelta al parque) y compite por ser el más rápido.',
                    ),
                  ]);
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: segs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => _SegmentTile(
                    seg: segs[i],
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => SegmentDetailScreen(segmentId: segs[i]['_id'].toString())));
                      await reload();
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentTile extends StatelessWidget {
  final Map<String, dynamic> seg;
  final VoidCallback onTap;
  const _SegmentTile({required this.seg, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final king = seg['king'] as Map?;
    return RfCard(
      onTap: onTap,
      child: Row(
        children: [
          Text(king?['isMe'] == true ? '👑' : '⛰️', style: const TextStyle(fontSize: 30)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(seg['name'].toString(), style: AppTheme.titleMedium),
                Text(
                  '${((seg['distance'] as num) / 1000).toStringAsFixed(2)} km · ${seg['effortCount']} intentos',
                  style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                ),
                if (king != null)
                  Text('Rey: ${king['isMe'] == true ? 'tú' : king['name']} · ${fmtSec(king['elapsedSec'] as num)}', style: AppTheme.bodySmall),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(fmtSec(seg['myBest'] as num?), style: AppTheme.titleLarge),
              Text('mi mejor', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
            ],
          ),
        ],
      ),
    );
  }
}

List<LatLng> _latLngs(dynamic pts) =>
    (pts as List).map((p) => LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble())).toList();

Widget _segmentMap(List<LatLng> pts, {List<LatLng> around = const []}) {
  final all = [...pts, ...around];
  return ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: SizedBox(
      height: 200,
      child: FlutterMap(
        options: MapOptions(
          initialCameraFit: CameraFit.coordinates(coordinates: all.isEmpty ? [const LatLng(-12.05, -77.04)] : all, padding: const EdgeInsets.all(24)),
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag),
        ),
        children: [
          TileLayer(urlTemplate: MapTileCache.urlTemplate, userAgentPackageName: MapTileCache.userAgentPackageName, maxZoom: 19),
          PolylineLayer(polylines: [
            if (around.length >= 2) Polyline(points: around, strokeWidth: 3, color: AppTheme.grey),
            if (pts.length >= 2) Polyline(points: pts, strokeWidth: 6, color: AppTheme.secondary),
          ]),
          if (pts.isNotEmpty)
            MarkerLayer(markers: [
              Marker(point: pts.first, width: 18, height: 18, child: const Icon(Icons.circle, color: AppTheme.tertiary, size: 16)),
              Marker(point: pts.last, width: 22, height: 22, child: const Icon(Icons.flag, color: Colors.white, size: 20)),
            ]),
        ],
      ),
    ),
  );
}

class SegmentDetailScreen extends StatefulWidget {
  final String segmentId;
  const SegmentDetailScreen({super.key, required this.segmentId});

  @override
  State<SegmentDetailScreen> createState() => _SegmentDetailScreenState();
}

class _SegmentDetailScreenState extends State<SegmentDetailScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Segmento')),
      body: LoadBuilder<Map<String, dynamic>>(
        load: () => RunFeaturesApi.instance.get('/segments/${widget.segmentId}'),
        builder: (context, d, reload) {
          final seg = Map<String, dynamic>.from(d['segment'] as Map);
          final board = (d['leaderboard'] as List).cast<Map>();
          final history = (d['myHistory'] as List).cast<Map>();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(child: Text(seg['name'].toString(), style: AppTheme.headlineMedium)),
                  if (seg['isMine'] == true)
                    IconButton(
                      tooltip: 'Eliminar segmento',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        try {
                          await RunFeaturesApi.instance.delete('/segments/${widget.segmentId}');
                          if (context.mounted) Navigator.pop(context);
                        } catch (e) {
                          if (context.mounted) rfSnack(context, rfError(e));
                        }
                      },
                    ),
                ],
              ),
              Text('${((seg['distance'] as num) / 1000).toStringAsFixed(2)} km · ${seg['effortCount']} intentos', style: AppTheme.bodySmall),
              const SizedBox(height: 10),
              _segmentMap(_latLngs(seg['points'])),
              const RfSectionTitle('👑 Ranking'),
              if (board.isEmpty) const Text('Nadie lo ha corrido todavía. ¡Sé el primero!'),
              for (final e in board)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: e['rank'] == 1 ? AppTheme.gold : AppTheme.surfaceAlt,
                    child: Text(e['rank'] == 1 ? '👑' : '${e['rank']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  title: Text(e['isMe'] == true ? 'Tú' : e['name'].toString(),
                      style: TextStyle(fontWeight: e['isMe'] == true ? FontWeight.w800 : FontWeight.w500)),
                  subtitle: Text(fmtDay(e['date'])),
                  trailing: Text(fmtSec(e['elapsedSec'] as num), style: AppTheme.titleMedium),
                ),
              if (history.isNotEmpty) ...[
                const RfSectionTitle('Mis intentos'),
                for (final h in history)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.timer_outlined),
                    title: Text(fmtSec(h['elapsedSec'] as num)),
                    trailing: Text(fmtDay(h['date'])),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Crear un segmento eligiendo un tramo de una carrera (desde "Mis carreras").
class CreateSegmentScreen extends StatefulWidget {
  final RunAnalysis run;
  const CreateSegmentScreen({super.key, required this.run});

  @override
  State<CreateSegmentScreen> createState() => _CreateSegmentScreenState();
}

class _CreateSegmentScreenState extends State<CreateSegmentScreen> {
  late RangeValues _range;
  final _name = TextEditingController();
  bool _busy = false;

  List<RunPoint> get _pts => widget.run.points;

  @override
  void initState() {
    super.initState();
    final n = _pts.length - 1;
    _range = RangeValues(n * 0.25, n * 0.6);
  }

  List<RunPoint> get _selected => _pts.sublist(_range.start.round(), _range.end.round() + 1);

  double get _selectedKm => _selected.isEmpty ? 0 : _selected.last.km - _selected.first.km;

  Future<void> _save() async {
    if (_name.text.trim().length < 3) {
      rfSnack(context, 'Ponle un nombre (mín. 3 letras)');
      return;
    }
    setState(() => _busy = true);
    try {
      final d = await RunFeaturesApi.instance.post('/segments', {
        'name': _name.text.trim(),
        'points': _selected.map((p) => [p.latLng.latitude, p.latLng.longitude]).toList(),
      });
      if (!mounted) return;
      final matched = (d['matchedRuns'] as num?)?.toInt() ?? 0;
      rfSnack(context, 'Segmento creado 🚩${matched > 0 ? ' · lo encontré en $matched de tus carreras' : ''}');
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => SegmentDetailScreen(segmentId: d['segment']['_id'].toString())));
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = _pts.map((p) => p.latLng).toList();
    final n = (_pts.length - 1).toDouble();
    final sel = _selected;
    return Scaffold(
      appBar: AppBar(title: const Text('Crear segmento')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _segmentMap(sel.map((p) => p.latLng).toList(), around: all),
          const SizedBox(height: 12),
          Text('Elige el tramo: ${(_selectedKm).toStringAsFixed(2)} km', style: AppTheme.titleMedium),
          RangeSlider(
            values: _range,
            min: 0,
            max: n,
            divisions: _pts.length > 1 ? _pts.length - 1 : null,
            onChanged: (v) => setState(() => _range = v),
          ),
          if (_selectedKm < 0.2) Text('Mínimo 200 m', style: AppTheme.bodySmall.copyWith(color: AppTheme.error)),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre (ej. Subida al Morro)'), maxLength: 60),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy || _selectedKm < 0.2 ? null : _save,
            icon: const Icon(Icons.flag),
            label: const Text('Crear segmento'),
          ),
          const SizedBox(height: 8),
          Text(
            'Cualquiera que pase por este tramo (en el mismo sentido) aparecerá en el ranking automáticamente.',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
          ),
        ],
      ),
    );
  }
}
