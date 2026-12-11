import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/models/live_route_snapshot.dart';
import 'package:app_pasos/models/tracking_view_mode.dart';
import 'package:app_pasos/providers/tracking_provider.dart';
import 'package:app_pasos/services/live_terrain_controller.dart';
import 'package:app_pasos/widgets/exploded_route_view.dart';
import 'package:app_pasos/widgets/live_follow_3d_view.dart';

/// Arma un [LiveRouteSnapshot] desde el [TrackingProvider]. Para el
/// espectador refresca el tiempo cada 1 s, solo mientras la carrera sigue.
class LiveRouteSnapshotBuilder extends StatefulWidget {
  final bool asRunner;
  final Widget Function(BuildContext context, LiveRouteSnapshot snapshot) builder;

  const LiveRouteSnapshotBuilder({super.key, required this.asRunner, required this.builder});

  @override
  State<LiveRouteSnapshotBuilder> createState() => _LiveRouteSnapshotBuilderState();
}

class _LiveRouteSnapshotBuilderState extends State<LiveRouteSnapshotBuilder> {
  Timer? _clock;

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<TrackingProvider>();
    final snap = widget.asRunner ? LiveRouteSnapshot.runner(p) : LiveRouteSnapshot.spectator(p);
    final needsClock = !widget.asRunner && snap.isLive;
    if (needsClock && _clock == null) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!needsClock && _clock != null) {
      _clock!.cancel();
      _clock = null;
    }
    return widget.builder(context, snap);
  }
}

/// Dibuja la vista elegida: el mapa 2D que pase la pantalla (sin tocarlo),
/// el 3D de seguimiento o las capas. Mientras carga el terreno muestra
/// "Construyendo el terreno…"; si falla, un aviso y "Volver a 2D".
class TrackingViewport extends StatefulWidget {
  final TrackingViewMode mode;
  final LiveRouteSnapshot snapshot;
  final LiveTerrainController controller;

  /// El mapa 2D de la pantalla (`RunnerRouteMap` o el `FlutterMap` del espectador).
  final Widget map2d;

  /// Mapa embebido del corredor: sin tarjetas ni barra.
  final bool compact;
  final VoidCallback? onExpand;
  final VoidCallback? onBackTo2D;

  const TrackingViewport({
    super.key,
    required this.mode,
    required this.snapshot,
    required this.controller,
    required this.map2d,
    this.compact = false,
    this.onExpand,
    this.onBackTo2D,
  });

  @override
  State<TrackingViewport> createState() => _TrackingViewportState();
}

class _TrackingViewportState extends State<TrackingViewport> {
  @override
  void initState() {
    super.initState();
    _feed();
  }

  @override
  void didUpdateWidget(TrackingViewport old) {
    super.didUpdateWidget(old);
    _feed();
  }

  /// Pasa los puntos al controller después del frame (update puede notificar).
  void _feed() {
    if (!widget.mode.is3D) return;
    widget.controller.withTexture = widget.mode == TrackingViewMode.follow3d;
    final snap = widget.snapshot;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.mode.is3D) widget.controller.update(snap.points, snap.altitudes);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.mode.is3D) return widget.map2d;
    return ColoredBox(
      color: const Color(0xFF0B1022),
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final c = widget.controller;
          final scene = c.scene, bands = c.bands;
          if (c.error != null && scene == null) return _error(c.error!);
          if (scene == null || bands == null) {
            return _status(c.waiting ? 'Esperando el recorrido…' : 'Construyendo el terreno…', spinner: !c.waiting);
          }
          final snap = widget.snapshot;
          return switch (widget.mode) {
            TrackingViewMode.follow3d => LiveFollow3DView(
                scene: scene,
                snapshot: snap,
                compact: widget.compact,
                onExpand: widget.onExpand,
              ),
            _ => ExplodedRouteView(
                scene: scene,
                bands: bands,
                stats: snap.stats,
                live: snap.isLive,
                nowLabel: snap.nowLabel,
                compact: widget.compact,
                onExpand: widget.onExpand,
              ),
          };
        },
      ),
    );
  }

  Widget _status(String text, {bool spinner = false}) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spinner) ...[
              const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(color: AppTheme.secondary, strokeWidth: 2.5)),
              const SizedBox(height: 10),
            ],
            Text(text, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ],
        ),
      );

  Widget _error(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, color: Colors.white38, size: 32),
              const SizedBox(height: 8),
              Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 13)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(onPressed: widget.controller.retry, child: const Text('Reintentar')),
                  if (widget.onBackTo2D != null)
                    FilledButton.icon(
                      onPressed: widget.onBackTo2D,
                      icon: const Icon(Icons.map_outlined, size: 18),
                      label: const Text('Volver a 2D'),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
}
