import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_pasos/models/tracking_view_mode.dart';

void main() {
  test('por defecto 2D; guarda y lee el modo por rol', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await TrackingViewMode.load(runner: true), TrackingViewMode.map2d);
    expect(await TrackingViewMode.load(runner: false), TrackingViewMode.map2d);

    await TrackingViewMode.save(TrackingViewMode.satellite2d, runner: true);
    await TrackingViewMode.save(TrackingViewMode.follow3d, runner: false);
    expect(await TrackingViewMode.load(runner: true), TrackingViewMode.satellite2d);
    expect(await TrackingViewMode.load(runner: false), TrackingViewMode.follow3d);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('tracking_view_mode_runner'), 'satellite2d');
    expect(prefs.getString('tracking_view_mode_spectator'), 'follow3d');
  });

  test('valor desconocido (o el viejo "Capas") vuelve al mapa', () async {
    SharedPreferences.setMockInitialValues({'tracking_view_mode_runner': 'holograma', 'tracking_view_mode_spectator': 'layers3d'});
    expect(await TrackingViewMode.load(runner: true), TrackingViewMode.map2d);
    expect(await TrackingViewMode.load(runner: false), TrackingViewMode.map2d);
  });

  test('etiquetas', () {
    // Las mismas cuatro vistas que el visor web.
    expect(TrackingViewMode.values.map((m) => m.label), ['Mapa', 'Satélite', '3D', 'Seguir']);
    expect(TrackingViewMode.map2d.is3D, isFalse);
    expect(TrackingViewMode.satellite2d.is3D, isFalse);
    expect(TrackingViewMode.satellite2d.isSatellite, isTrue);
    expect(TrackingViewMode.terrain3d.is3D, isTrue);
    expect(TrackingViewMode.follow3d.is3D, isTrue);
  });
}
