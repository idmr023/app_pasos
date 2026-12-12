import 'package:flutter/material.dart';

import 'package:app_pasos/models/live_route_snapshot.dart';
import 'package:app_pasos/models/tracking_view_mode.dart';
import 'package:app_pasos/providers/tracking_provider.dart';
import 'package:app_pasos/services/live_terrain_controller.dart';
import 'package:app_pasos/widgets/runner_route_map.dart';
import 'package:app_pasos/widgets/tracking_view_switcher.dart';
import 'package:app_pasos/widgets/tracking_viewport.dart';

/// Mapa del corredor con las mismas vistas que el espectador: Mapa ·
/// Satélite · 3D · Seguir. El modo se recuerda (clave del corredor), así que
/// el mapa embebido y el de pantalla completa abren igual.
///
/// Solo es presentación: el GPS y la subida de puntos no dependen de esto.
class RunnerMapViews extends StatefulWidget {
  final TrackingProvider provider;

  /// Mapa embebido (alto chico): 3D sin chips y con "Ampliar".
  final bool compact;
  final VoidCallback? onExpand;

  const RunnerMapViews({super.key, required this.provider, this.compact = false, this.onExpand});

  @override
  State<RunnerMapViews> createState() => _RunnerMapViewsState();
}

class _RunnerMapViewsState extends State<RunnerMapViews> {
  TrackingViewMode _mode = TrackingViewMode.map2d;
  final LiveTerrainController _terrain = LiveTerrainController();

  @override
  void initState() {
    super.initState();
    TrackingViewMode.load(runner: true).then((m) {
      if (mounted) setState(() => _mode = m);
    });
  }

  @override
  void dispose() {
    _terrain.dispose();
    super.dispose();
  }

  void _set(TrackingViewMode m) {
    setState(() => _mode = m);
    TrackingViewMode.save(m, runner: true);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.compact ? 16 : 0),
      child: Stack(
        children: [
          Positioned.fill(
            child: TrackingViewport(
              mode: _mode,
              snapshot: LiveRouteSnapshot.runner(p),
              controller: _terrain,
              compact: widget.compact,
              onExpand: widget.onExpand,
              onBackTo2D: () => _set(TrackingViewMode.map2d),
              map2d: RunnerRouteMap(
                provider: p,
                satellite: _mode.isSatellite,
                onExpand: widget.onExpand,
              ),
            ),
          ),
          Positioned(
            right: 8,
            bottom: 18,
            child: ConstrainedBox(
              // Embebido: solo íconos (cabe en cualquier celular).
              constraints: BoxConstraints(maxWidth: widget.compact ? 220 : 400),
              child: TrackingViewSwitcher(mode: _mode, onChanged: _set),
            ),
          ),
        ],
      ),
    );
  }
}
