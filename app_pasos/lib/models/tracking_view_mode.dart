import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Modo de vista del tracking en vivo (corredor y espectador).
enum TrackingViewMode {
  /// Mapa 2D de siempre (flutter_map).
  map2d('2D', Icons.map_outlined),

  /// Terreno real en 3D con la cámara detrás del corredor.
  follow3d('3D', Icons.threed_rotation),

  /// Vista explotada: bandas de curvas de nivel separadas en 3D.
  layers3d('Capas', Icons.layers_outlined);

  final String label;
  final IconData icon;
  const TrackingViewMode(this.label, this.icon);

  bool get is3D => this != map2d;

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
