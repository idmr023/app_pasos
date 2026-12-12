import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'package:app_pasos/config/http_client.dart';

/// Terreno real alrededor de un recorrido, para la vista 3D.
///
/// - **Relieve**: AWS Terrain Tiles (formato *terrarium*, datos abiertos, sin
///   API key). Cada píxel codifica la altura: `R·256 + G + B/256 − 32768` m.
/// - **Textura**: imagen satelital de Esri World Imagery (la misma familia de
///   teselas que ya usa el visor web), recortada exactamente al recuadro.
///
/// Si no hay red, el terreno queda plano y sin textura ([realElevation] =
/// false) y la vista 3D usa la altitud del GPS para dibujar el desnivel.
class Terrain3D {
  /// Vértices por lado de la malla (n × n).
  final int n;

  /// Alturas en metros, fila 0 = norte, columna 0 = oeste.
  final Float64List heights;
  final TerrainBounds bounds;

  /// Imagen satelital del recuadro (null si no se pudo descargar).
  final ui.Image? texture;
  final bool realElevation;

  Terrain3D({
    required this.n,
    required this.heights,
    required this.bounds,
    this.texture,
    this.realElevation = true,
  });

  double get minHeight => heights.reduce(math.min);
  double get maxHeight => heights.reduce(math.max);

  /// Altura interpolada (bilineal) en una coordenada dentro del recuadro.
  double heightAt(double lat, double lng) {
    final fx = ((lng - bounds.west) / (bounds.east - bounds.west)).clamp(0.0, 1.0) * (n - 1);
    final fy = ((bounds.north - lat) / (bounds.north - bounds.south)).clamp(0.0, 1.0) * (n - 1);
    final x0 = fx.floor().clamp(0, n - 2);
    final y0 = fy.floor().clamp(0, n - 2);
    final tx = fx - x0, ty = fy - y0;
    double h(int x, int y) => heights[y * n + x];
    final top = h(x0, y0) * (1 - tx) + h(x0 + 1, y0) * tx;
    final bottom = h(x0, y0 + 1) * (1 - tx) + h(x0 + 1, y0 + 1) * tx;
    return top * (1 - ty) + bottom * ty;
  }

  void dispose() => texture?.dispose();
}

/// Recuadro geográfico (grados).
class TerrainBounds {
  final double west, east, south, north;
  const TerrainBounds(this.west, this.east, this.south, this.north);

  double get centerLat => (south + north) / 2;
  double get centerLng => (west + east) / 2;

  /// Ancho y alto en metros.
  double get widthMeters => (east - west) * metersPerDegLng(centerLat);
  double get heightMeters => (north - south) * metersPerDegLat;

  @override
  String toString() => 'Bounds($west,$south → $east,$north)';
}

const double metersPerDegLat = 110574;
double metersPerDegLng(double lat) => 111320 * math.cos(lat * math.pi / 180);

/// Recuadro cuadrado (en metros) que contiene el recorrido con margen.
/// Cuadrado porque la vista 3D lo muestra como una "maqueta" que gira.
TerrainBounds squareBoundsFor(List<LatLng> pts, {double padding = 0.22, double minSpanMeters = 700}) {
  var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0;
  for (final p in pts) {
    minLat = math.min(minLat, p.latitude);
    maxLat = math.max(maxLat, p.latitude);
    minLng = math.min(minLng, p.longitude);
    maxLng = math.max(maxLng, p.longitude);
  }
  final cLat = (minLat + maxLat) / 2, cLng = (minLng + maxLng) / 2;
  final mLng = metersPerDegLng(cLat);
  final w = (maxLng - minLng) * mLng;
  final h = (maxLat - minLat) * metersPerDegLat;
  final span = math.max(minSpanMeters, math.max(w, h) * (1 + 2 * padding));
  final halfLat = span / 2 / metersPerDegLat;
  final halfLng = span / 2 / mLng;
  return TerrainBounds(cLng - halfLng, cLng + halfLng, cLat - halfLat, cLat + halfLat);
}

// ───────────────────────── Web Mercator ─────────────────────────

/// Coordenada de tesela (fraccionaria) en el zoom [z].
double lngToTileX(double lng, int z) => (lng + 180) / 360 * (1 << z);

double latToTileY(double lat, int z) {
  final r = lat * math.pi / 180;
  return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * (1 << z);
}

/// Rango de teselas enteras que cubren [b] en el zoom [z].
({int x0, int x1, int y0, int y1}) tileRange(TerrainBounds b, int z) => (
      x0: lngToTileX(b.west, z).floor(),
      x1: lngToTileX(b.east, z).floor(),
      y0: latToTileY(b.north, z).floor(),
      y1: latToTileY(b.south, z).floor(),
    );

/// Mayor zoom (≤ [maxZoom]) en el que [b] ocupa como máximo [maxTiles] teselas.
int pickZoom(TerrainBounds b, {required int maxZoom, required int maxTiles, int minZoom = 3}) {
  for (var z = maxZoom; z > minZoom; z--) {
    final r = tileRange(b, z);
    if ((r.x1 - r.x0 + 1) * (r.y1 - r.y0 + 1) <= maxTiles) return z;
  }
  return minZoom;
}

/// Altura en metros de un píxel *terrarium*.
double decodeTerrarium(int r, int g, int b) => (r * 256 + g + b / 256) - 32768;

// ───────────────────────── Descarga ─────────────────────────

class TerrainLoader {
  static const _demUrl = 'https://s3.amazonaws.com/elevation-tiles-prod/terrarium';
  static const _imageryUrl =
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile';
  static const attribution = 'Relieve: AWS Terrain Tiles · Imágenes © Esri, Maxar, Earthstar';

  /// Teselas ya descargadas en esta sesión (girar varias carreras de la
  /// misma zona no vuelve a bajar nada). Límite para no crecer sin fin.
  static final Map<String, Uint8List> _cache = {};
  static const _cacheMax = 120;

  static Future<Uint8List?> _fetch(String url, {http.Client? client}) async {
    final hit = _cache[url];
    if (hit != null) return hit;
    try {
      final r = await (client ?? apiHttp)
          .get(Uri.parse(url), headers: {'User-Agent': 'app_pasos/1.0 (vista 3D)'})
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200 || r.bodyBytes.isEmpty) return null;
      if (_cache.length >= _cacheMax) _cache.remove(_cache.keys.first);
      return _cache[url] = r.bodyBytes;
    } catch (e) {
      debugPrint('[3D] No se pudo descargar $url: $e');
      return null;
    }
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  /// Carga relieve + textura para el recorrido. Nunca lanza: lo que falle
  /// se reemplaza por un respaldo (plano / sin textura).
  static Future<Terrain3D> load(
    List<LatLng> route, {
    int gridSize = 96,
    bool withTexture = true,
    http.Client? client,
    // Recuadro más holgado para el tracking en vivo (padding 0.6, 1500 m):
    // el corredor tarda más en salirse y no se recarga a cada rato.
    double padding = 0.22,
    double minSpanMeters = 700,
  }) async {
    final bounds = squareBoundsFor(route, padding: padding, minSpanMeters: minSpanMeters);
    final results = await Future.wait([
      _loadHeights(bounds, gridSize, client),
      withTexture ? _loadTexture(bounds, client) : Future<ui.Image?>.value(null),
    ]);
    final heights = results[0] as Float64List?;
    return Terrain3D(
      n: gridSize,
      heights: heights ?? Float64List(gridSize * gridSize),
      bounds: bounds,
      texture: results[1] as ui.Image?,
      realElevation: heights != null,
    );
  }

  static Future<Float64List?> _loadHeights(TerrainBounds b, int n, http.Client? client) async {
    // Terrarium llega a z15; z14 ≈ 9 m/píxel, de sobra para correr.
    final z = pickZoom(b, maxZoom: 14, maxTiles: 9);
    final r = tileRange(b, z);
    final tiles = <String, Uint8List>{}; // "x/y" → RGBA 256×256
    final futures = <Future<void>>[];
    for (var x = r.x0; x <= r.x1; x++) {
      for (var y = r.y0; y <= r.y1; y++) {
        futures.add(() async {
          final bytes = await _fetch('$_demUrl/$z/$x/$y.png', client: client);
          if (bytes == null) return;
          final img = await _decode(bytes);
          final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
          img.dispose();
          if (data != null) tiles['$x/$y'] = data.buffer.asUint8List();
        }());
      }
    }
    await Future.wait(futures);
    final expected = (r.x1 - r.x0 + 1) * (r.y1 - r.y0 + 1);
    if (tiles.length < expected) return null; // incompleto: mejor plano que con huecos

    double sample(double gx, double gy) {
      // gx/gy en píxeles globales del zoom z.
      double px(int ix, int iy) {
        final tx = ix ~/ 256, ty = iy ~/ 256;
        final t = tiles['$tx/$ty'];
        if (t == null) return 0;
        final o = ((iy % 256) * 256 + (ix % 256)) * 4;
        return decodeTerrarium(t[o], t[o + 1], t[o + 2]);
      }

      final ix = gx.floor(), iy = gy.floor();
      final fx = gx - ix, fy = gy - iy;
      final maxX = (r.x1 + 1) * 256 - 1, maxY = (r.y1 + 1) * 256 - 1;
      final ix1 = math.min(ix + 1, maxX), iy1 = math.min(iy + 1, maxY);
      return (px(ix, iy) * (1 - fx) + px(ix1, iy) * fx) * (1 - fy) +
          (px(ix, iy1) * (1 - fx) + px(ix1, iy1) * fx) * fy;
    }

    final out = Float64List(n * n);
    for (var i = 0; i < n; i++) {
      final lat = b.north - (b.north - b.south) * i / (n - 1);
      final gy = latToTileY(lat, z) * 256;
      for (var j = 0; j < n; j++) {
        final lng = b.west + (b.east - b.west) * j / (n - 1);
        out[i * n + j] = sample(lngToTileX(lng, z) * 256, gy);
      }
    }
    // Terrarium incluye el fondo del mar (batimetría): para correr importa la
    // superficie, así que todo lo que está bajo el nivel del mar queda en 0.
    for (var k = 0; k < out.length; k++) {
      if (out[k] < 0) out[k] = 0;
    }
    return out;
  }

  static Future<ui.Image?> _loadTexture(TerrainBounds b, http.Client? client) async {
    // 36 teselas y hasta 3072 px: la cámara de seguimiento va de cerca y
    // con menos resolución el satélite se veía borroso.
    final z = pickZoom(b, maxZoom: 17, maxTiles: 36);
    final r = tileRange(b, z);
    final images = <String, ui.Image>{};
    final futures = <Future<void>>[];
    for (var x = r.x0; x <= r.x1; x++) {
      for (var y = r.y0; y <= r.y1; y++) {
        futures.add(() async {
          final bytes = await _fetch('$_imageryUrl/$z/$y/$x', client: client);
          if (bytes == null) return;
          try {
            images['$x/$y'] = await _decode(bytes);
          } catch (_) {}
        }());
      }
    }
    await Future.wait(futures);
    if (images.isEmpty) return null;

    // Recorte exacto del recuadro en píxeles del zoom z.
    final left = lngToTileX(b.west, z) * 256;
    final right = lngToTileX(b.east, z) * 256;
    final top = latToTileY(b.north, z) * 256;
    final bottom = latToTileY(b.south, z) * 256;
    final w = (right - left).round().clamp(64, 3072);
    final h = (bottom - top).round().clamp(64, 3072);
    final sx = w / (right - left), sy = h / (bottom - top);

    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    // Fondo por si falta alguna tesela.
    canvas.drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xFF2E3B2F));
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
    images.forEach((key, img) {
      final parts = key.split('/');
      final tx = int.parse(parts[0]), ty = int.parse(parts[1]);
      final dst = ui.Rect.fromLTWH((tx * 256 - left) * sx, (ty * 256 - top) * sy, 256 * sx + 0.5, 256 * sy + 0.5);
      canvas.drawImageRect(img, ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, paint);
    });
    final picture = rec.endRecording();
    final out = await picture.toImage(w, h);
    picture.dispose();
    for (final img in images.values) {
      img.dispose();
    }
    return out;
  }
}

/// Fracción vertical (0 = norte, 1 = sur) de una latitud dentro del recuadro
/// en proyección Mercator, que es como está la textura satelital.
double mercatorV(double lat, TerrainBounds b) {
  const z = 20; // cualquier zoom: es una proporción
  final top = latToTileY(b.north, z), bottom = latToTileY(b.south, z);
  return ((latToTileY(lat, z) - top) / (bottom - top)).clamp(0.0, 1.0);
}
