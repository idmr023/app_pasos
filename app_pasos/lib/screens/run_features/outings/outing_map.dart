import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../config/theme.dart';
import '../../../services/map_tile_cache.dart';

/// Lima, para cuando todavía no hay punto de encuentro.
const LatLng kLimaCenter = LatLng(-12.0464, -77.0428);

/// Mapa de una salida grupal: punto de encuentro (pin naranja) y ruta.
/// Con [onTap] sirve para elegir el punto tocando el mapa.
class OutingMap extends StatefulWidget {
  final LatLng? meetingPoint;
  final List<LatLng> route;
  final ValueChanged<LatLng>? onTap;
  final bool interactive;

  const OutingMap({super.key, this.meetingPoint, this.route = const [], this.onTap, this.interactive = true});

  @override
  State<OutingMap> createState() => _OutingMapState();
}

class _OutingMapState extends State<OutingMap> {
  final _controller = MapController();
  final _tiles = CachedTileProvider();

  @override
  void didUpdateWidget(OutingMap old) {
    super.didUpdateWidget(old);
    // Al importar otra ruta o elegir "mi ubicación", recentrar.
    if (old.route.length != widget.route.length && widget.route.length > 1) {
      _controller.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(widget.route), padding: const EdgeInsets.all(32)));
    } else if (widget.meetingPoint != null && old.meetingPoint == null) {
      _controller.move(widget.meetingPoint!, 16);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasRoute = widget.route.length > 1;
    final MapOptions options = MapOptions(
      initialCameraFit:
          hasRoute
              ? CameraFit.bounds(bounds: LatLngBounds.fromPoints(widget.route), padding: const EdgeInsets.all(32))
              : null,
      initialCenter: widget.meetingPoint ?? kLimaCenter,
      initialZoom: widget.meetingPoint != null ? 16 : 12,
      onTap: widget.onTap == null ? null : (_, p) => widget.onTap!(p),
      interactionOptions: InteractionOptions(
        flags:
            widget.interactive
                ? InteractiveFlag.pinchZoom |
                    InteractiveFlag.drag |
                    InteractiveFlag.doubleTapZoom |
                    InteractiveFlag.scrollWheelZoom
                : InteractiveFlag.none,
      ),
    );
    return ClipRRect(
      borderRadius: AppTheme.corners,
      child: FlutterMap(
        mapController: _controller,
        options: options,
        children: [
          TileLayer(
            urlTemplate: MapTileCache.urlTemplate,
            userAgentPackageName: MapTileCache.userAgentPackageName,
            tileProvider: _tiles,
            maxZoom: 19,
          ),
          if (hasRoute)
            PolylineLayer(polylines: [Polyline(points: widget.route, strokeWidth: 4, color: AppTheme.secondary)]),
          if (widget.meetingPoint != null)
            MarkerLayer(
              markers: [
                Marker(
                  point: widget.meetingPoint!,
                  width: 40,
                  height: 40,
                  alignment: Alignment.topCenter,
                  child: const Icon(Icons.location_on, color: AppTheme.primary, size: 40),
                ),
              ],
            ),
          RichAttributionWidget(attributions: [TextSourceAttribution(MapTileCache.attribution)]),
        ],
      ),
    );
  }
}

/// [[lat, lng], ...] del backend → puntos del mapa.
List<LatLng> routeFromJson(dynamic v) =>
    ((v as List?) ?? [])
        .whereType<List>()
        .where((p) => p.length >= 2)
        .map((p) => LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()))
        .toList();

/// { lat, lng } del backend → punto o null.
LatLng? locationFromJson(dynamic v) {
  if (v is! Map || v['lat'] == null || v['lng'] == null) return null;
  return LatLng((v['lat'] as num).toDouble(), (v['lng'] as num).toDouble());
}
