import 'dart:math';
import 'package:app_pasos/services/map_tile_cache.dart';
import 'package:app_pasos/utils/gpx.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // ~10 km en línea recta hacia el sur (zona de Marcona).
  final route = GpxRoute('Prueba', [
    for (var i = 0; i <= 100; i++) GpxPoint(-15.30 - i * 0.0009, -75.10),
  ]);

  test('cubre la ruta en zoom 12..16 sin repetir teselas', () {
    final tiles = MapTileCache.tilesForRoute(route);
    expect(tiles.toSet().length, tiles.length);
    final zooms = tiles.map((t) => t.$1).toSet();
    expect(zooms, {12, 13, 14, 15, 16});
    // 10 km con margen de 400 m: unos cientos de teselas, no miles.
    expect(tiles.length, lessThan(MapTileCache.maxPrefetchTiles));
    expect(tiles.where((t) => t.$1 == 16).length, greaterThan(20));
  });

  test('incluye la tesela del inicio y del final en zoom 16', () {
    final tiles = MapTileCache.tilesForRoute(route).toSet();
    (int, int, int) tileOf(double lat, double lng) {
      const z = 16;
      final n = 1 << z;
      final x = ((lng + 180) / 360 * n).floor();
      final r = lat * 3.141592653589793 / 180;
      final y = ((1 - (log(tan(r) + 1 / cos(r))) / 3.141592653589793) / 2 * n).floor();
      return (z, x, y);
    }
    expect(tiles.contains(tileOf(-15.30, -75.10)), isTrue);
    expect(tiles.contains(tileOf(-15.39, -75.10)), isTrue);
  });
}
