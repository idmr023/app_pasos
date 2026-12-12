import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../utils/gpx.dart';

/// Mapas sin conexión para correr donde no hay datos (ej. el desierto).
///
/// Las teselas del mapa se guardan en disco
/// (`getApplicationSupportDirectory()/map_tiles/z/x/y.png`) y se leen de ahí
/// antes de pedirlas a internet. [prefetchRoute] descarga por adelantado un
/// corredor alrededor de una ruta .gpx.
///
/// Teselas de OpenStreetMap (sin API key; CARTO empezó a exigirla y devolvía
/// una imagen "API KEY REQUIRED"). Su política de uso prohíbe guardar para
/// uso sin conexión más de 250 teselas de zoom ≥ 13 por zona, así que
/// [planPrefetch] se ajusta a ese límite.
class MapTileCache {
  MapTileCache._();

  static const _osmTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  // En el navegador no se puede fijar el User-Agent que exige OSM: ahí se
  // usa Esri (sin key), igual que backend/public/track.html.
  static const _esriTemplate =
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}';

  /// Teselas usadas en todos los mapas de la app.
  /// Imagen satelital (Esri World Imagery) para la vista "Satélite". No se
  /// guarda en el caché sin conexión (es solo para ver).
  static const satelliteTemplate =
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
  static const satelliteAttribution = 'Imágenes © Esri, Maxar, Earthstar Geographics';

  static String get urlTemplate => kIsWeb ? _esriTemplate : _osmTemplate;
  static const userAgentPackageName = 'com.apppasos.app_pasos';
  static String get attribution => kIsWeb
      ? 'Tiles © Esri — Esri, HERE, Garmin, © OpenStreetMap contributors'
      : '© OpenStreetMap contributors';

  static const int prefetchMinZoom = 12;
  static const int prefetchMaxZoom = 16;

  /// Máximo de teselas de zoom ≥ 13 que se guardan por ruta (política OSM).
  static const int maxPrefetchTiles = 250;
  static const Duration _timeout = Duration(seconds: 12);

  static final http.Client _client = http.Client();
  static Directory? _dir;

  static Future<Directory> _cacheDir() async {
    final cached = _dir;
    if (cached != null) return cached;
    final base = await getApplicationSupportDirectory();
    // `map_tiles` (CARTO) guardó imágenes de "API KEY REQUIRED": se borra.
    final old = Directory('${base.path}/map_tiles');
    if (await old.exists()) {
      unawaited(old.delete(recursive: true).catchError((_) => old));
    }
    return _dir = Directory('${base.path}/map_tiles_osm');
  }

  static Future<File> _file(int z, int x, int y) async =>
      File('${(await _cacheDir()).path}/$z/$x/$y.png');

  static String tileUrl(int z, int x, int y) => urlTemplate
      .replaceAll('{z}', '$z')
      .replaceAll('{x}', '$x')
      .replaceAll('{y}', '$y');

  static Map<String, String> get _headers => const {
        'User-Agent': 'app_pasos/1.0 ($userAgentPackageName)',
      };

  /// Bytes de la tesela: del disco si está guardada; si no, de internet (y
  /// se guarda). Lanza si no está en disco y no hay red.
  static Future<Uint8List> loadTile(int z, int x, int y) async {
    final file = await _file(z, x, y);
    if (await file.exists()) {
      try {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      } catch (_) {}
    }
    final bytes = await _download(z, x, y);
    unawaited(_save(file, bytes));
    return bytes;
  }

  static Future<Uint8List> _download(int z, int x, int y) async {
    final res = await _client
        .get(Uri.parse(tileUrl(z, x, y)), headers: _headers)
        .timeout(_timeout);
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw HttpException('Tesela $z/$x/$y: HTTP ${res.statusCode}');
    }
    return res.bodyBytes;
  }

  static Future<void> _save(File file, Uint8List bytes) async {
    try {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
    } catch (e) {
      debugPrint('[MapTileCache] No se pudo guardar tesela: $e');
    }
  }

  /// Teselas (z, x, y) que cubren la ruta con un margen de [bufferMeters]
  /// a cada lado, en zoom [minZoom]..[maxZoom].
  static List<(int, int, int)> tilesForRoute(
    GpxRoute route, {
    int minZoom = prefetchMinZoom,
    int maxZoom = prefetchMaxZoom,
    double bufferMeters = 400,
  }) {
    final result = <(int, int, int)>[];
    if (route.points.isEmpty) return result;
    for (var z = minZoom; z <= maxZoom; z++) {
      final n = 1 << z;
      final seen = <int>{};
      // Muestrea la ruta cada ~1/4 de tesela para no saltarse ninguna.
      final lat0 = route.points.first.lat;
      final tileMeters =
          40075016.686 * math.cos(lat0 * math.pi / 180) / n;
      final step = math.max(10.0, tileMeters / 4);
      for (final p in _densify(route.points, step)) {
        final dLat = bufferMeters / 111320.0;
        final dLng =
            bufferMeters / (111320.0 * math.cos(p.lat * math.pi / 180));
        final x0 = _lngToX(p.lng - dLng, n);
        final x1 = _lngToX(p.lng + dLng, n);
        final y0 = _latToY(p.lat + dLat, n);
        final y1 = _latToY(p.lat - dLat, n);
        for (var x = x0; x <= x1; x++) {
          for (var y = y0; y <= y1; y++) {
            if (seen.add(x * n + y)) result.add((z, x, y));
          }
        }
      }
    }
    return result;
  }

  static Iterable<GpxPoint> _densify(List<GpxPoint> pts, double stepMeters) sync* {
    yield pts.first;
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1];
      final b = pts[i];
      final d = haversineMeters(a.lat, a.lng, b.lat, b.lng);
      final parts = (d / stepMeters).ceil();
      for (var k = 1; k <= parts; k++) {
        final t = k / parts;
        yield GpxPoint(a.lat + (b.lat - a.lat) * t, a.lng + (b.lng - a.lng) * t);
      }
    }
  }

  static int _lngToX(double lng, int n) =>
      ((lng + 180) / 360 * n).floor().clamp(0, n - 1);

  static int _latToY(double lat, int n) {
    final r = lat.clamp(-85.0511, 85.0511) * math.pi / 180;
    final y = (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n;
    return y.floor().clamp(0, n - 1);
  }

  /// Teselas a guardar para [route] respetando [maxPrefetchTiles] en zoom
  /// ≥ 13: primero margen de 400 m hasta zoom 16; si no cabe, 250 m; luego
  /// sin zoom 16; al final se recorta. El zoom 12 (pocas teselas) va aparte.
  static List<(int, int, int)> planPrefetch(GpxRoute route) {
    final z12 = tilesForRoute(route, minZoom: 12, maxZoom: 12);
    for (final (maxZoom, buffer) in [(16, 400.0), (16, 250.0), (15, 400.0), (15, 250.0), (14, 400.0)]) {
      final t = tilesForRoute(route, minZoom: 13, maxZoom: maxZoom, bufferMeters: buffer);
      if (t.length <= maxPrefetchTiles) return [...z12, ...t];
    }
    final t = tilesForRoute(route, minZoom: 13, maxZoom: 14, bufferMeters: 250);
    return [...z12, ...t.take(maxPrefetchTiles)];
  }

  /// Descarga las teselas de la ruta que aún no están en disco.
  /// [onProgress] recibe (procesadas, total). Devuelve el resultado.
  static Future<TilePrefetchResult> prefetchRoute(
    GpxRoute route, {
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final tiles = planPrefetch(route);
    final total = tiles.length;
    var done = 0, downloaded = 0, cached = 0, failed = 0;
    var next = 0;
    onProgress?.call(0, total);

    Future<void> worker() async {
      while (next < tiles.length) {
        if (isCancelled?.call() ?? false) return;
        final (z, x, y) = tiles[next++];
        final file = await _file(z, x, y);
        if (await file.exists()) {
          cached++;
        } else {
          try {
            await _save(file, await _download(z, x, y));
            downloaded++;
          } catch (_) {
            failed++;
          }
        }
        done++;
        onProgress?.call(done, total);
      }
    }

    // 4 descargas a la vez: rápido sin abusar del servidor de teselas.
    await Future.wait(List.generate(4, (_) => worker()));
    return TilePrefetchResult(
      total: total,
      downloaded: downloaded,
      alreadyCached: cached,
      failed: failed,
    );
  }

  /// Cuántas teselas de la ruta ya están guardadas (0..1).
  static Future<double> routeCoverage(GpxRoute route) async {
    final tiles = planPrefetch(route);
    if (tiles.isEmpty) return 0;
    var have = 0;
    for (final (z, x, y) in tiles) {
      if (await (await _file(z, x, y)).exists()) have++;
    }
    return have / tiles.length;
  }
}

class TilePrefetchResult {
  final int total;
  final int downloaded;
  final int alreadyCached;
  final int failed;
  const TilePrefetchResult({
    required this.total,
    required this.downloaded,
    required this.alreadyCached,
    required this.failed,
  });

  bool get complete => failed == 0;
}

/// TileProvider de flutter_map que usa [MapTileCache] (disco primero).
class CachedTileProvider extends TileProvider {
  CachedTileProvider();

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      kIsWeb // sin disco en el navegador
          ? NetworkImage(getTileUrl(coordinates, options))
          : _CachedTileImage(coordinates.z, coordinates.x, coordinates.y);
}

@immutable
class _CachedTileImage extends ImageProvider<_CachedTileImage> {
  final int z, x, y;
  const _CachedTileImage(this.z, this.x, this.y);

  @override
  Future<_CachedTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_CachedTileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await MapTileCache.loadTile(z, x, y);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is _CachedTileImage && other.z == z && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(z, x, y);
}
