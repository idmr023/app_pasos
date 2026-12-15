// En vivo: en bici se muestra la velocidad (km/h); al correr, el ritmo (min/km).

/// Etiqueta y valor de la métrica de velocidad del deporte. [paceMinKm] ≤ 0 → '--'.
({String label, String value}) liveSpeedOrPace(double paceMinKm, String sport) {
  if (!paceMinKm.isFinite) paceMinKm = 0;
  if (sport == 'ride') {
    return (label: 'Velocidad', value: paceMinKm > 0 ? '${(60 / paceMinKm).toStringAsFixed(1).replaceAll('.', ',')} km/h' : '--');
  }
  if (paceMinKm <= 0) return (label: 'Ritmo', value: '--');
  final s = (paceMinKm * 60).round();
  return (label: 'Ritmo', value: '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')} /km');
}
