// Calculadora de discos: qué poner a cada lado de la barra para un peso total.

/// Discos estándar de gimnasio en kg, de mayor a menor. Sin el de 1,25 kg:
/// la mayoría de gimnasios no lo tiene (el salto mínimo es de 5 kg en total).
const List<double> kStandardPlatesKg = [25, 20, 15, 10, 5, 2.5];

/// Barra olímpica estándar.
const double kDefaultBarKg = 20;

/// Discos estándar en libras (gimnasios con equipo americano), de mayor a menor.
const List<double> kStandardPlatesLb = [45, 35, 25, 10, 5, 2.5];

/// Barra olímpica en libras.
const double kDefaultBarLb = 45;

const double kKgPerLb = 0.453592;

/// Resultado de [calculatePlates]. Los campos `…Kg` van en la misma unidad que
/// el objetivo: si se calcula en libras (con [kStandardPlatesLb]), son libras.
class PlateLoad {
  /// Discos por lado, de mayor a menor.
  final List<double> perSide;
  /// Peso que de verdad queda cargado (barra + 2 × discos).
  final double loadedKg;
  /// Lo que falta para llegar al objetivo con los discos disponibles (≥ 0).
  final double missingKg;
  /// El objetivo es menor o igual que la barra sola.
  final bool barOnly;

  const PlateLoad({
    required this.perSide,
    required this.loadedKg,
    required this.missingKg,
    required this.barOnly,
  });

  bool get exact => missingKg < 0.001;
}

/// Reparte [targetKg] en discos por lado, de mayor a menor (algoritmo voraz:
/// con los discos estándar siempre da el mínimo de discos). Trabaja en
/// centésimas para no acumular errores de coma flotante.
PlateLoad calculatePlates(
  double targetKg, {
  double barKg = kDefaultBarKg,
  List<double> plates = kStandardPlatesKg,
}) {
  if (targetKg <= barKg) {
    return PlateLoad(perSide: const [], loadedKg: barKg, missingKg: 0, barOnly: true);
  }
  final sorted = [...plates]..sort((a, b) => b.compareTo(a));
  var remaining = ((targetKg - barKg) / 2 * 100).round(); // centésimas por lado
  final perSide = <double>[];
  for (final p in sorted) {
    final c = (p * 100).round();
    if (c <= 0) continue;
    while (remaining >= c) {
      perSide.add(p);
      remaining -= c;
    }
  }
  final sideKg = perSide.fold<double>(0, (s, p) => s + p);
  final loaded = barKg + sideKg * 2;
  return PlateLoad(
    perSide: perSide,
    loadedKg: loaded,
    missingKg: (targetKg - loaded).clamp(0, double.infinity).toDouble(),
    barOnly: false,
  );
}
