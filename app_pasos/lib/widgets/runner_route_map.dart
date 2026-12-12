import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../config/theme.dart';
import '../providers/tracking_provider.dart';
import '../services/map_tile_cache.dart';

/// Mapa del corredor: ruta .gpx planificada (gris), lo ya corrido (color),
/// salida/meta y su posición en vivo. Sigue al corredor; "rumbo arriba"
/// gira el mapa según hacia dónde va. Las teselas salen del caché en disco
/// ([MapTileCache]), así que con la ruta descargada funciona sin datos.
class RunnerRouteMap extends StatefulWidget {
  final TrackingProvider provider;
  final VoidCallback? onExpand;
  final bool showDownloadStatus;

  /// Imagen satelital en vez del mapa de calles (sin caché sin conexión).
  final bool satellite;

  const RunnerRouteMap({
    super.key,
    required this.provider,
    this.satellite = false,
    this.onExpand,
    this.showDownloadStatus = true,
  });

  @override
  State<RunnerRouteMap> createState() => _RunnerRouteMapState();
}

class _RunnerRouteMapState extends State<RunnerRouteMap> {
  final MapController _controller = MapController();
  final CachedTileProvider _tiles = CachedTileProvider();
  bool _ready = false;
  bool _follow = true;
  bool _headingUp = false;
  double _heading = 0;
  LatLng? _lastCentered;

  LatLng? get _runner {
    final loc = widget.provider.currentRunnerLocation;
    final lat = loc?['latitude'];
    final lng = loc?['longitude'];
    if (lat is num && lng is num) return LatLng(lat.toDouble(), lng.toDouble());
    return null;
  }

  /// Rumbo solo si se está moviendo (quieto, el GPS da rumbos al azar).
  void _updateHeading() {
    final loc = widget.provider.currentRunnerLocation;
    final speed = (loc?['speed'] as num?)?.toDouble() ?? 0;
    final heading = (loc?['heading'] as num?)?.toDouble();
    if (heading != null && heading.isFinite && speed > 1.0) _heading = heading;
  }

  void _syncCamera() {
    if (!_ready || !_follow) return;
    final target = _runner;
    if (target == null) return;
    final rotation = _headingUp ? -_heading : 0.0;
    if (target == _lastCentered && (_controller.camera.rotation - rotation).abs() < 1) {
      return;
    }
    _lastCentered = target;
    _controller.moveAndRotate(target, _controller.camera.zoom, rotation);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    _updateHeading();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncCamera();
    });

    final planned = p.plannedRoutePoints;
    final ran = p.routePoints;
    final runner = _runner;
    final start = runner ?? (planned.isNotEmpty ? planned.first : null);

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        children: [
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: start ?? const LatLng(-12.0464, -77.0428),
              // Zoom 16: el máximo que se guarda para usar sin conexión.
              initialZoom: 16,
              maxZoom: 19,
              backgroundColor: const Color(0xFF1B1F2E),
              onMapReady: () {
                _ready = true;
                _syncCamera();
              },
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.pinchZoom |
                    InteractiveFlag.drag |
                    InteractiveFlag.doubleTapZoom,
              ),
              onPositionChanged: (pos, hasGesture) {
                if (hasGesture && _follow) setState(() => _follow = false);
              },
            ),
            children: [
              if (widget.satellite)
                TileLayer(
                  urlTemplate: MapTileCache.satelliteTemplate,
                  userAgentPackageName: MapTileCache.userAgentPackageName,
                  maxZoom: 19,
                )
              else
                TileLayer(
                  urlTemplate: MapTileCache.urlTemplate,
                  userAgentPackageName: MapTileCache.userAgentPackageName,
                  tileProvider: _tiles,
                  maxZoom: 19,
                ),
              if (planned.length > 1)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: planned,
                      strokeWidth: 8,
                      color: Colors.white.withValues(alpha: 0.45),
                      borderStrokeWidth: 1.5,
                      borderColor: Colors.black.withValues(alpha: 0.35),
                    ),
                  ],
                ),
              if (ran.length > 1)
                PolylineLayer(
                  polylines: [
                    Polyline(points: ran, strokeWidth: 5, color: AppTheme.primary),
                  ],
                ),
              MarkerLayer(
                rotate: true,
                markers: [
                  if (planned.length > 1)
                    Marker(
                      point: planned.first,
                      width: 26,
                      height: 26,
                      child: const Icon(Icons.play_circle_fill,
                          color: AppTheme.tertiary, size: 24),
                    ),
                  if (planned.length > 1)
                    Marker(
                      point: planned.last,
                      width: 32,
                      height: 32,
                      child: const Icon(Icons.sports_score,
                          color: AppTheme.error, size: 30),
                    ),
                ],
              ),
              if (runner != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: runner,
                      width: 40,
                      height: 40,
                      child: _RunnerDot(
                        // El marcador gira junto con el mapa (rotate: false),
                        // así que el rumbo respecto al norte basta.
                        headingDeg: _heading,
                        offRoute: p.offRoute,
                      ),
                    ),
                  ],
                ),
              RichAttributionWidget(
                alignment: AttributionAlignment.bottomLeft,
                attributions: [TextSourceAttribution(MapTileCache.attribution)],
              ),
            ],
          ),
          Positioned(
            right: 8,
            top: 8,
            child: Column(
              children: [
                if (widget.onExpand != null)
                  _MapButton(
                    icon: Icons.open_in_full,
                    tooltip: 'Mapa a pantalla completa',
                    onTap: widget.onExpand!,
                  ),
                _MapButton(
                  icon: _headingUp ? Icons.navigation : Icons.explore_outlined,
                  tooltip: _headingUp ? 'Norte arriba' : 'Rumbo arriba',
                  active: _headingUp,
                  onTap: () => setState(() {
                    _headingUp = !_headingUp;
                    _follow = true;
                    _lastCentered = null;
                    if (!_headingUp && _ready) _controller.rotate(0);
                  }),
                ),
                if (!_follow)
                  _MapButton(
                    icon: Icons.my_location,
                    tooltip: 'Seguirme',
                    onTap: () => setState(() {
                      _follow = true;
                      _lastCentered = null;
                    }),
                  ),
              ],
            ),
          ),
          if (p.offRoute && p.routeProgress != null)
            Positioned(
              left: 8,
              right: 56,
              top: 8,
              child: _Pill(
                color: AppTheme.error,
                icon: Icons.wrong_location,
                text: 'Fuera de la ruta · ${p.routeProgress!.offRouteMeters.round()} m',
              ),
            ),
          if (widget.showDownloadStatus && p.plannedRoute != null)
            Positioned(
              left: 8,
              bottom: 22,
              child: _DownloadStatus(provider: p),
            ),
        ],
      ),
    );
  }
}

class _RunnerDot extends StatelessWidget {
  final double headingDeg;
  final bool offRoute;
  const _RunnerDot({required this.headingDeg, required this.offRoute});

  @override
  Widget build(BuildContext context) {
    final color = offRoute ? AppTheme.error : AppTheme.primary;
    return Transform.rotate(
      angle: headingDeg * math.pi / 180,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 10),
          ],
        ),
        child: const Icon(Icons.navigation, color: Colors.white, size: 20),
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  const _MapButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: active ? AppTheme.primary : AppTheme.surface.withValues(alpha: 0.9),
        shape: const CircleBorder(),
        child: IconButton(
          icon: Icon(icon, size: 20, color: Colors.white),
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String text;
  const _Pill({required this.color, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DownloadStatus extends StatelessWidget {
  final TrackingProvider provider;
  const _DownloadStatus({required this.provider});

  @override
  Widget build(BuildContext context) {
    final p = provider;
    if (p.mapDownloading) {
      final pct = p.mapTilesTotal == 0 ? 0 : (100 * p.mapTilesDone / p.mapTilesTotal).round();
      return _Pill(
        color: AppTheme.surface,
        icon: Icons.download,
        text: 'Guardando mapa sin conexión $pct%',
      );
    }
    final r = p.mapDownloadResult;
    if (r == null) return const SizedBox.shrink();
    if (r.complete) {
      return const _Pill(
        color: AppTheme.surface,
        icon: Icons.offline_pin,
        text: 'Mapa disponible sin datos',
      );
    }
    return _Pill(
      color: AppTheme.surface,
      icon: Icons.cloud_off,
      text: 'Mapa incompleto sin datos (${r.total - r.failed}/${r.total})',
    );
  }
}
