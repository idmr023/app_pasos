import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../config/theme.dart';
import '../../../services/run_features_api.dart';
import '../../../utils/gpx_picker.dart';
import '../rf_common.dart';
import 'event_common.dart';

/// Seguimiento en vivo del evento (organizadores): activar, ruta .gpx, salida y
/// meta, largada, enlace público `/e/:slug/vivo` y tiempos por GPS.
/// Los corredores entran desde Correr → "Correr un evento". Ver docs/PANEL.md.
class EventLiveCard extends StatefulWidget {
  final String clubId;
  final String eventId;

  /// `liveConfig` de GET /clubs/:id/events/:eid (organizador).
  final Map<String, dynamic> config;

  /// URL pública del evento (`/e/:slug`).
  final String? eventUrl;

  /// Recarga el panel tras un cambio.
  final Future<void> Function() onChanged;

  const EventLiveCard({
    super.key,
    required this.clubId,
    required this.eventId,
    required this.config,
    required this.eventUrl,
    required this.onChanged,
  });

  @override
  State<EventLiveCard> createState() => _EventLiveCardState();
}

class _EventLiveCardState extends State<EventLiveCard> {
  final _api = RunFeaturesApi.instance;
  bool _busy = false;

  String get _base => '/clubs/${widget.clubId}/events/${widget.eventId}';
  Map<String, dynamic> get _c => widget.config;
  bool get _enabled => _c['enabled'] == true;
  String? get _liveUrl => widget.eventUrl == null ? null : '${widget.eventUrl}/vivo';

  Future<void> _run(Future<String?> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final msg = await action();
      await widget.onChanged();
      if (msg != null && mounted) rfSnack(context, msg);
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _put(Map<String, dynamic> body, [String? msg]) async {
    await _api.put('$_base/live', body);
    return msg;
  }

  Future<void> _loadRoute() async {
    final route = await pickGpxRoute(context);
    if (route == null || !mounted) return;
    final r = route.points.length > 3000 ? route.simplified(3000) : route;
    await _run(() => _put({
          'route': {'name': r.name, 'points': r.points.map((p) => p.toJson()).toList()},
        }, 'Ruta cargada: la salida y la meta son su inicio y su final'));
  }

  Future<void> _markHere(String which) async {
    await _run(() async {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw Exception('Permite el acceso a tu ubicación para marcar la ${which == 'start' ? 'salida' : 'meta'}');
      }
      final pos = await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 20));
      return _put({
        which: {'lat': pos.latitude, 'lng': pos.longitude},
      }, which == 'start' ? 'Salida marcada aquí (±${pos.accuracy.round()} m)' : 'Meta marcada aquí (±${pos.accuracy.round()} m)');
    });
  }

  Future<void> _gun() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Dar la largada ahora?'),
        content: const Text('Desde este momento corre el reloj oficial: el tiempo de cada corredor se cuenta desde aquí hasta que cruza la meta.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('¡Largada!')),
        ],
      ),
    );
    if (ok == true) await _run(() => _put({'startedAt': 'now'}, '🏁 Largada registrada'));
  }

  Future<void> _gpsResults() => _run(() async {
        final r = await _api.post('$_base/results/gps');
        final saved = (r['saved'] as num?)?.toInt() ?? 0;
        final manual = (r['skippedManual'] as num?)?.toInt() ?? 0;
        final missing = (r['notFinished'] as num?)?.toInt() ?? 0;
        return '$saved tiempo${saved == 1 ? '' : 's'} por GPS'
            '${missing > 0 ? ' · $missing sin llegar a la meta' : ''}'
            '${manual > 0 ? ' · $manual cargado${manual == 1 ? '' : 's'} a mano (no se tocan)' : ''}';
      });

  @override
  Widget build(BuildContext context) {
    final route = _c['route'] as Map?;
    final startedAt = _c['startedAt'];
    final running = (_c['running'] as num?)?.toInt() ?? 0;
    final hasStart = _c['start'] != null;
    final hasFinish = _c['finish'] != null;
    final grey = AppTheme.bodySmall.copyWith(color: AppTheme.grey);

    return RfCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: Text('Seguimiento en vivo', style: AppTheme.titleMedium)),
            Switch(
              value: _enabled,
              onChanged: _busy ? null : (v) => _run(() => _put({'enabled': v}, v ? 'Seguimiento en vivo activado' : 'Seguimiento en vivo desactivado')),
            ),
          ]),
          Text(
            'Los inscritos corren con la app (Correr → Correr un evento) y el público los ve a todos en un mapa, '
            'busca por dorsal y les manda ánimos. Los tiempos salen del GPS.',
            style: grey,
          ),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(minHeight: 2)),
          if (_enabled) ...[
            const SizedBox(height: 10),
            _line(Icons.route, route != null ? 'Ruta: ${route['name']} · ${fmtKm(((route['totalDistance'] as num?) ?? 0) / 1000)}' : 'Sin ruta (opcional)', route != null),
            _line(Icons.play_circle_outline, hasStart ? 'Salida marcada' : 'Falta marcar la salida', hasStart),
            _line(Icons.sports_score, hasFinish ? 'Meta marcada' : 'Sin meta: el tiempo se toma al completar los km de la categoría', hasFinish),
            _line(Icons.timer_outlined, startedAt != null ? 'Largada: ${fmtDayTime(startedAt)}' : 'Aún no das la largada (se usa el tiempo neto)', startedAt != null),
            if (running > 0) _line(Icons.directions_run, '$running corriendo ahora', true),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(onPressed: _busy ? null : _loadRoute, icon: const Icon(Icons.upload_file, size: 18), label: Text(route != null ? 'Cambiar ruta .gpx' : 'Cargar ruta .gpx')),
              OutlinedButton.icon(onPressed: _busy ? null : () => _markHere('start'), icon: const Icon(Icons.my_location, size: 18), label: const Text('Salida aquí')),
              OutlinedButton.icon(onPressed: _busy ? null : () => _markHere('finish'), icon: const Icon(Icons.my_location, size: 18), label: const Text('Meta aquí')),
            ]),
            const SizedBox(height: 8),
            if (startedAt == null)
              FilledButton.icon(onPressed: _busy ? null : _gun, icon: const Icon(Icons.flag), label: const Text('Dar la largada ahora'))
            else
              TextButton(onPressed: _busy ? null : () => _run(() => _put({'startedAt': null}, 'Largada borrada')), child: const Text('Borrar la largada (me equivoqué)')),
            if (_liveUrl != null) ...[
              const SizedBox(height: 4),
              Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: () => copyEventLink(context, _liveUrl!), icon: const Icon(Icons.link, size: 18), label: const Text('Copiar enlace en vivo'))),
                const SizedBox(width: 8),
                IconButton(tooltip: 'Abrir', onPressed: () => openEventLink(context, _liveUrl!), icon: const Icon(Icons.open_in_new)),
              ]),
            ],
            TextButton.icon(onPressed: _busy ? null : _gpsResults, icon: const Icon(Icons.calculate_outlined, size: 18), label: const Text('Calcular tiempos por GPS')),
          ],
        ],
      ),
    );
  }

  Widget _line(IconData icon, String text, bool ok) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          Icon(icon, size: 16, color: ok ? AppTheme.tertiary : AppTheme.grey),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: AppTheme.bodySmall.copyWith(color: ok ? AppTheme.white : AppTheme.grey))),
        ]),
      );
}
