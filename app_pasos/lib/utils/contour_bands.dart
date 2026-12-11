import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

/// Curvas de nivel ("bandas") sobre la malla de alturas de `Terrain3D`, para
/// la vista 3D por capas: cada banda es la región con altura ≥ su nivel.
///
/// Coordenadas de unidad (0–1): x de oeste a este, y de norte a sur (igual
/// que la malla: fila 0 = norte). Los anillos de una banda se rellenan con
/// la regla even-odd (los huecos, como un cráter, son anillos aparte).
///
/// Algoritmo: *marching squares* sobre la malla rodeada por un marco
/// "infinitamente bajo", así toda región que toca el borde del recuadro
/// cierra justo sobre el borde. Cada cruce se identifica por la arista de la
/// malla donde cae, y los tramos se enlazan por esa clave (sin comparar
/// flotantes). Los puntos de silla se resuelven con el promedio de la celda.
class ContourBands {
  /// Lado de la malla (n × n).
  final int n;

  /// Alturas suavizadas (fila 0 = norte). Vacío en [ContourBands.flat].
  final Float64List grid;

  /// Niveles ascendentes. La banda k (1..count) es la región con
  /// altura ≥ `levels[k − 1]`; la banda 0 es el recuadro completo.
  final List<double> levels;

  /// `rings[k − 1]` = anillos cerrados de la banda k (sin repetir el primer
  /// punto al final).
  final List<List<List<Offset>>> rings;

  /// Separación entre curvas en metros (0 si no hay curvas).
  final double step;

  final double minHeight, maxHeight;
  final double _base;

  ContourBands._({
    required this.n,
    required this.grid,
    required this.levels,
    required this.rings,
    required this.step,
    required this.minHeight,
    required this.maxHeight,
    double base = 0,
  }) : _base = base;

  /// Sin relieve: solo la base, ninguna banda.
  factory ContourBands.flat({double base = 0}) => ContourBands._(
        n: 0,
        grid: Float64List(0),
        levels: const [],
        rings: const [],
        step: 0,
        minHeight: base,
        maxHeight: base,
        base: base,
      );

  /// Separaciones "redondas" posibles, en metros.
  static const niceSteps = <double>[1, 2, 2.5, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000];

  /// Construye las bandas desde una malla n × n (fila 0 = norte).
  factory ContourBands.fromGrid(List<double> heights, int n, {int maxBands = 12, int smoothPasses = 1}) {
    if (n < 2 || heights.length < n * n) return ContourBands.flat();
    var g = Float64List.fromList(heights.sublist(0, n * n));
    for (var i = 0; i < smoothPasses; i++) {
      g = boxBlur3(g, n);
    }
    var lo = double.infinity, hi = -double.infinity;
    for (final h in g) {
      if (!h.isFinite) continue;
      lo = math.min(lo, h);
      hi = math.max(hi, h);
    }
    if (!lo.isFinite || hi - lo < 0.5) return ContourBands.flat(base: lo.isFinite ? lo : 0);

    final step = pickStep(lo, hi, maxBands: maxBands);
    final levels = levelsFor(lo, hi, step);
    return ContourBands._(
      n: n,
      grid: g,
      levels: levels,
      rings: [for (final l in levels) isoRings(g, n, l)],
      step: levels.isEmpty ? 0 : step,
      minHeight: lo,
      maxHeight: hi,
      base: lo,
    );
  }

  /// Número de bandas sobre la base.
  int get count => levels.length;

  /// Banda de una altura: cuántos niveles quedan por debajo o en ella.
  int bandOf(double h) {
    var k = 0;
    while (k < levels.length && h >= levels[k]) {
      k++;
    }
    return k;
  }

  /// Altura (bilineal, sobre la malla suavizada) en coordenadas de unidad.
  double heightAtUnit(double ux, double uy) => n < 2 ? _base : sampleGridUnit(grid, n, ux, uy);

  int bandAtUnit(double ux, double uy) => bandOf(heightAtUnit(ux, uy));

  /// La separación redonda más chica que deja ≤ [maxBands] niveles.
  static double pickStep(double lo, double hi, {int maxBands = 12}) {
    for (final s in niceSteps) {
      if (levelsFor(lo, hi, s).length <= maxBands) return s;
    }
    return niceSteps.last;
  }

  /// Múltiplos de [step] estrictamente entre [lo] y [hi].
  static List<double> levelsFor(double lo, double hi, double step) {
    final out = <double>[];
    var l = ((lo / step).floor() + 1) * step;
    if (l <= lo) l += step;
    while (l < hi) {
      out.add(l);
      l += step;
    }
    return out;
  }

  /// Suavizado 3×3 (en el borde promedia solo los vecinos que existen).
  static Float64List boxBlur3(Float64List g, int n) {
    final out = Float64List(n * n);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        var sum = 0.0;
        var c = 0;
        for (var dy = -1; dy <= 1; dy++) {
          final yy = y + dy;
          if (yy < 0 || yy >= n) continue;
          for (var dx = -1; dx <= 1; dx++) {
            final xx = x + dx;
            if (xx < 0 || xx >= n) continue;
            sum += g[yy * n + xx];
            c++;
          }
        }
        out[y * n + x] = sum / c;
      }
    }
    return out;
  }

  /// Muestreo bilineal en coordenadas de unidad (se recorta a 0–1).
  static double sampleGridUnit(List<double> g, int n, double ux, double uy) {
    final fx = ux.clamp(0.0, 1.0) * (n - 1);
    final fy = uy.clamp(0.0, 1.0) * (n - 1);
    final x0 = math.min(fx.floor(), n - 2);
    final y0 = math.min(fy.floor(), n - 2);
    final tx = fx - x0, ty = fy - y0;
    double h(int x, int y) => g[y * n + x];
    final top = h(x0, y0) * (1 - tx) + h(x0 + 1, y0) * tx;
    final bottom = h(x0, y0 + 1) * (1 - tx) + h(x0 + 1, y0 + 1) * tx;
    return top * (1 - ty) + bottom * ty;
  }

  /// Área con signo (fórmula del cordón). La suma de las áreas de los anillos
  /// de una banda da el área de la región (los huecos van con signo opuesto).
  static double ringArea(List<Offset> ring) {
    var a = 0.0;
    for (var i = 0; i < ring.length; i++) {
      final p = ring[i], q = ring[(i + 1) % ring.length];
      a += p.dx * q.dy - q.dx * p.dy;
    }
    return a / 2;
  }

  /// Anillos cerrados de la región `altura ≥ level`, en coordenadas de unidad.
  static List<List<Offset>> isoRings(List<double> g, int n, double level) {
    final m = n + 2; // malla con marco
    bool isPad(int x, int y) => x == 0 || y == 0 || x == m - 1 || y == m - 1;
    double v(int x, int y) => g[(y - 1) * n + (x - 1)];
    bool inside(int x, int y) => !isPad(x, y) && v(x, y) >= level;

    // Clave de arista: horizontal (x,y)–(x+1,y) → 2k; vertical (x,y)–(x,y+1) → 2k+1.
    int hKey(int x, int y) => (y * m + x) * 2;
    int vKey(int x, int y) => (y * m + x) * 2 + 1;

    Offset unit(double px, double py) => Offset(
          ((px - 1) / (n - 1)).clamp(0.0, 1.0),
          ((py - 1) / (n - 1)).clamp(0.0, 1.0),
        );

    // Punto de cruce sobre la arista; si un extremo es marco, cae en el otro.
    Offset cross(int key) {
      final k = key >> 1;
      final x0 = k % m, y0 = k ~/ m;
      final x1 = (key & 1) == 0 ? x0 + 1 : x0;
      final y1 = (key & 1) == 0 ? y0 : y0 + 1;
      final double t;
      if (isPad(x0, y0)) {
        t = 1;
      } else if (isPad(x1, y1)) {
        t = 0;
      } else {
        final a = v(x0, y0), b = v(x1, y1);
        t = ((level - a) / (b - a)).clamp(0.0, 1.0);
      }
      return unit(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t);
    }

    final next = <int, int>{}; // tramo: arista de salida → arista de entrada
    for (var y = 0; y < m - 1; y++) {
      for (var x = 0; x < m - 1; x++) {
        // Esquinas en sentido horario (y hacia abajo): tl, tr, br, bl.
        final c = [inside(x, y), inside(x + 1, y), inside(x + 1, y + 1), inside(x, y + 1)];
        if (c.every((e) => e) || c.every((e) => !e)) continue;
        // Aristas en el mismo orden: T (tl→tr), R (tr→br), B (br→bl), L (bl→tl).
        final edges = [hKey(x, y), vKey(x + 1, y), hKey(x, y + 1), vKey(x, y)];
        final cr = <int>[]; // índices de aristas con cruce, en orden horario
        for (var i = 0; i < 4; i++) {
          if (c[i] != c[(i + 1) % 4]) cr.add(i);
        }
        // cruce i es "salida" si va de adentro hacia afuera.
        bool isExit(int i) => c[i];
        if (cr.length == 2) {
          final a = cr[0], b = cr[1];
          final ex = isExit(a) ? a : b, en = isExit(a) ? b : a;
          next[edges[ex]] = edges[en];
        } else {
          // Punto de silla: el centro decide si las esquinas de adentro se unen.
          final anyPad = isPad(x, y) || isPad(x + 1, y + 1) || isPad(x + 1, y) || isPad(x, y + 1);
          final center = anyPad
              ? double.negativeInfinity
              : (v(x, y) + v(x + 1, y) + v(x + 1, y + 1) + v(x, y + 1)) / 4;
          final centerIn = center >= level;
          for (var j = 0; j < 4; j++) {
            final i = cr[j];
            if (!isExit(i)) continue;
            // Centro adentro: corta la esquina de afuera (salida → entrada siguiente).
            // Centro afuera: corta la de adentro (salida → entrada anterior).
            final en = centerIn ? cr[(j + 1) % 4] : cr[(j + 3) % 4];
            next[edges[i]] = edges[en];
          }
        }
      }
    }

    final out = <List<Offset>>[];
    while (next.isNotEmpty) {
      final start = next.keys.first;
      final ring = <Offset>[];
      var k = start;
      while (true) {
        final p = cross(k);
        if (ring.isEmpty || (ring.last - p).distanceSquared > 1e-18) ring.add(p);
        final nk = next.remove(k);
        if (nk == null || nk == start) break;
        k = nk;
      }
      if (ring.length > 1 && (ring.first - ring.last).distanceSquared <= 1e-18) ring.removeLast();
      if (ring.length >= 3) out.add(ring);
    }
    return out;
  }
}
