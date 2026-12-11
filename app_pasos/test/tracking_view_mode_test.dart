import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_pasos/models/tracking_view_mode.dart';

void main() {
  test('por defecto 2D; guarda y lee el modo por rol', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await TrackingViewMode.load(runner: true), TrackingViewMode.map2d);
    expect(await TrackingViewMode.load(runner: false), TrackingViewMode.map2d);

    await TrackingViewMode.save(TrackingViewMode.layers3d, runner: true);
    await TrackingViewMode.save(TrackingViewMode.follow3d, runner: false);
    expect(await TrackingViewMode.load(runner: true), TrackingViewMode.layers3d);
    expect(await TrackingViewMode.load(runner: false), TrackingViewMode.follow3d);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('tracking_view_mode_runner'), 'layers3d');
    expect(prefs.getString('tracking_view_mode_spectator'), 'follow3d');
  });

  test('valor desconocido vuelve a 2D', () async {
    SharedPreferences.setMockInitialValues({'tracking_view_mode_runner': 'holograma'});
    expect(await TrackingViewMode.load(runner: true), TrackingViewMode.map2d);
  });

  test('etiquetas', () {
    expect(TrackingViewMode.values.map((m) => m.label), ['2D', '3D', 'Capas']);
    expect(TrackingViewMode.map2d.is3D, isFalse);
    expect(TrackingViewMode.layers3d.is3D, isTrue);
  });
}
