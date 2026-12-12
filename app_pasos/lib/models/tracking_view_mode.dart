import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Modo de vista del tracking (corredor y espectador, en vivo o terminada).
/// Los mismos cuatro en la app y en el visor web `/track/CODE`.
enum TrackingViewMode {
  /// Mapa 2D de calles (flutter_map).
  map2d('Mapa', Icons.map_outlined),

  /// El mismo mapa 2D con imagen satelital.
  satellite2d('Satélite', Icons.satellite_alt_outlined),

  /// Maqueta 3D del terreno real con todo el recorrido (girar y acercar).
  terrain3d('3D', Icons.landscape_outlined),

  /// 3D con la cámara detrás del corredor (en vivo lo sigue; terminada,
  /// repite el recorrido).
  follow3d('Seguir', Icons.threed_rotation);

  final String label;
  final IconData icon;
  const TrackingViewMode(this.label, this.icon);

  bool get is3D => this == terrain3d || this == follow3d;
  bool get isSatellite => this == satellite2d;

  static const runnerPrefKey = 'tracking_view_mode_runner';
  static const spectatorPrefKey = 'tracking_view_mode_spectator';

  static String _key(bool runner) => runner ? runnerPrefKey : spectatorPrefKey;

  /// Último modo usado por ese rol (por defecto [map2d]).
  static Future<TrackingViewMode> load({required bool runner}) async {
    try {
      final name = (await SharedPreferences.getInstance()).getString(_key(runner));
      return TrackingViewMode.values.firstWhere((m) => m.name == name, orElse: () => map2d);
    } catch (_) {
      return map2d;
    }
  }

  static Future<void> save(TrackingViewMode mode, {required bool runner}) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key(runner), mode.name);
    } catch (_) {
      // Recordar el modo es un extra: si falla, no pasa nada.
    }
  }
}
