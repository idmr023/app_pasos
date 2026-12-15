// Formato de rutinas de resistencia (correr, trail, bici, natación): el mismo
// resumen y estimación que arma el backend (services/runWorkouts.js) para
// previsualizar en el editor sin ir al servidor. Mantener sincronizados.

/// Deportes de una rutina (mismo id que TrainingSession.sport).
const runWorkoutSports = <String, String>{
  'run': 'Correr',
  'trail': 'Trail',
  'ride': 'Bici',
  'swim': 'Natación',
};

/// Estilos de natación.
const swimStrokes = <String, String>{
  'free': 'libre',
  'back': 'espalda',
  'breast': 'pecho',
  'fly': 'mariposa',
  'im': 'combinado',
  'kick': 'patada',
  'choice': 'a elección',
};

/// Material de natación.
const swimEquipment = <String, String>{
  'pull': 'pull',
  'board': 'tabla',
  'fins': 'aletas',
  'paddles': 'palas',
  'snorkel': 'snorkel',
};

const _defaultRideKmh = 25.0;
const _defaultSwimPer100 = 2.0;

const runWorkoutTypes = <String, String>{
  'easy': 'Rodaje suave',
  'long': 'Fondo',
  'tempo': 'Tempo',
  'intervals': 'Series',
  'fartlek': 'Fartlek',
  'hills': 'Cuestas',
  'recovery': 'Regenerativo',
  'race': 'Carrera',
  'technique': 'Técnica',
  'other': 'Otro',
};

const runStepKinds = <String, String>{
  'warmup': 'Calentamiento',
  'run': 'Tramo',
  'interval': 'Series',
  'cooldown': 'Enfriamiento',
  'drill': 'Técnica',
};

/// Tipos de paso que ofrece el editor para cada deporte.
List<String> stepKindsFor(String sport) =>
    sport == 'swim' ? const ['warmup', 'run', 'interval', 'drill', 'cooldown'] : const ['warmup', 'run', 'interval', 'cooldown'];

/// Paso editable de una rutina de resistencia.
class RunStep {
  String kind;
  int repeat;
  double? distanceKm;
  double? durationMin;
  String target;
  double? restDistanceKm;
  double? restDurationMin;
  String restTarget;
  String note;

  /// Trail y bici: desnivel positivo (m).
  int? elevationGainM;

  /// Natación: estilo ('' = sin indicar), material y "sales cada" (s).
  String stroke;
  List<String> equipment;
  int? sendOffSec;

  RunStep({
    this.kind = 'run',
    this.repeat = 1,
    this.distanceKm,
    this.durationMin,
    this.target = '',
    this.restDistanceKm,
    this.restDurationMin,
    this.restTarget = '',
    this.note = '',
    this.elevationGainM,
    this.stroke = '',
    List<String>? equipment,
    this.sendOffSec,
  }) : equipment = equipment ?? [];

  static double? _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.replaceAll(',', '.'));

  factory RunStep.fromJson(Map<String, dynamic> j) => RunStep(
        kind: (j['kind'] ?? 'run').toString(),
        repeat: (j['repeat'] is num) ? (j['repeat'] as num).round() : 1,
        distanceKm: _d(j['distanceKm']),
        durationMin: _d(j['durationMin']),
        target: (j['target'] ?? '').toString(),
        restDistanceKm: _d(j['restDistanceKm']),
        restDurationMin: _d(j['restDurationMin']),
        restTarget: (j['restTarget'] ?? '').toString(),
        note: (j['note'] ?? '').toString(),
        elevationGainM: _d(j['elevationGainM'])?.round(),
        stroke: (j['stroke'] ?? '').toString(),
        equipment: (j['equipment'] is List) ? (j['equipment'] as List).map((e) => '$e').toList() : [],
        sendOffSec: _d(j['sendOffSec'])?.round(),
      );

  bool get isInterval => kind == 'interval';
  bool get isValid => distanceKm != null || durationMin != null;

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'repeat': isInterval ? repeat : 1,
        'distanceKm': distanceKm,
        'durationMin': durationMin,
        'target': target.trim(),
        if (isInterval) 'restDistanceKm': restDistanceKm,
        if (isInterval) 'restDurationMin': restDurationMin,
        if (isInterval) 'restTarget': restTarget.trim(),
        'note': note.trim(),
        if (elevationGainM != null) 'elevationGainM': elevationGainM,
        if (stroke.isNotEmpty) 'stroke': stroke,
        if (equipment.isNotEmpty) 'equipment': equipment,
        if (isInterval && sendOffSec != null) 'sendOffSec': sendOffSec,
      };
}

String _trimNum(double v, int decimals) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  return s.replaceAll('.', ',');
}

String fmtStepDistance(double km) => km < 1 ? '${(km * 1000).round()} m' : '${_trimNum(km, 2)} km';
String fmtStepMinutes(double min) => min < 1 ? '${(min * 60).round()} s' : '${_trimNum(min, 1)} min';

String _amount(double? km, double? min, {bool meters = false}) => km != null
    ? (meters ? '${(km * 1000).round()} m' : fmtStepDistance(km))
    : (min != null ? fmtStepMinutes(min) : '?');

/// Segundos → "1:45".
String fmtClockSec(int sec) => '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';

/// "15 min calentamiento @ suave · 6 × 800 m @ 4:30 (rec 2 min trote) · …"
/// Al nadar: "8 × 100 m libre con pull @ 1:45 (cada 2:00)".
String summarizeRunSteps(List<RunStep> steps, {String sport = 'run'}) {
  const label = {'warmup': 'calentamiento', 'run': '', 'cooldown': 'enfriamiento', 'drill': 'técnica'};
  final swim = sport == 'swim';
  String extras(RunStep s) {
    final out = <String>[];
    if (swim && s.stroke.isNotEmpty) out.add(swimStrokes[s.stroke] ?? s.stroke);
    if (swim && s.equipment.isNotEmpty) out.add('con ${s.equipment.map((e) => swimEquipment[e] ?? e).join(' + ')}');
    return out.isEmpty ? '' : ' ${out.join(' ')}';
  }

  return steps.map((s) {
    final target = s.target.trim().isEmpty ? '' : ' @ ${s.target.trim()}';
    final gain = (s.elevationGainM ?? 0) > 0 ? ' D+ ${s.elevationGainM} m' : '';
    if (s.isInterval) {
      final hasRest = s.restDistanceKm != null || s.restDurationMin != null;
      final restT = s.restTarget.trim().isEmpty ? '' : ' ${s.restTarget.trim()}';
      final rest = hasRest ? ' (rec ${_amount(s.restDistanceKm, s.restDurationMin, meters: swim)}$restT)' : '';
      final sendOff = swim && s.sendOffSec != null ? ' (cada ${fmtClockSec(s.sendOffSec!)})' : '';
      return '${s.repeat} × ${_amount(s.distanceKm, s.durationMin, meters: swim)}${extras(s)}$target$gain${sendOff.isNotEmpty ? sendOff : rest}';
    }
    final l = label[s.kind] ?? '';
    return '${_amount(s.distanceKm, s.durationMin, meters: swim)}${l.isEmpty ? '' : ' $l'}${extras(s)}$target$gain';
  }).join(' · ');
}

/// "4:30" → 4.5 min/km. null si no es un ritmo.
double? paceToMin(String text) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(text.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) + int.parse(m.group(2)!) / 60;
}

/// "28 km/h" → 28. null si no hay velocidad.
double? speedOf(String text) {
  final m = RegExp(r'(\d{1,2}(?:[.,]\d)?)\s*km\s*/?\s*h', caseSensitive: false).firstMatch(text);
  return m == null ? null : double.parse(m.group(1)!.replaceAll(',', '.'));
}

/// Ritmo en min/km de un paso: al correr "4:30"; en trail sin objetivo,
/// suave × 1,25; en bici "28 km/h" (25 por defecto); al nadar "1:45" por 100 m.
double paceForStep(String target, String sport, double easyPace) {
  if (sport == 'ride') {
    final v = speedOf(target);
    return 60 / ((v ?? 0) > 0 ? v! : _defaultRideKmh);
  }
  if (sport == 'swim') return (paceToMin(target) ?? _defaultSwimPer100) * 10;
  return paceToMin(target) ?? (sport == 'trail' ? easyPace * 1.25 : easyPace);
}

/// Km y minutos aproximados (sin ritmo en el paso usa [easyPace] min/km al
/// correr). Igual que `estimate` del backend.
({double km, int min}) estimateRunSteps(List<RunStep> steps, {double easyPace = 6.5, String sport = 'run'}) {
  var km = 0.0;
  var min = 0.0;
  void add(double? dKm, double? dMin, String? target) {
    final pace = paceForStep(target ?? '', sport, easyPace);
    if (dKm != null) {
      km += dKm;
      min += dMin ?? dKm * pace;
    } else if (dMin != null) {
      min += dMin;
      km += dMin / pace;
    }
  }

  for (final s in steps) {
    final n = s.isInterval ? (s.repeat < 1 ? 1 : s.repeat) : 1;
    final sendOffMin = sport == 'swim' && s.isInterval && s.sendOffSec != null ? s.sendOffSec! / 60 : null;
    for (var i = 0; i < n; i++) {
      if (sendOffMin != null) {
        km += s.distanceKm ?? (s.durationMin ?? 0) / paceForStep(s.target, sport, easyPace);
        min += sendOffMin;
        continue;
      }
      add(s.distanceKm, s.durationMin, s.target);
      if (s.isInterval && i < n - 1) add(s.restDistanceKm, s.restDurationMin, null);
    }
    final gain = s.elevationGainM ?? 0;
    if (gain > 0 && (sport == 'trail' || sport == 'ride')) {
      min += gain / 100 * paceForStep(s.target, sport, easyPace) * n;
    }
  }
  final f = sport == 'swim' ? 1000 : 10;
  return (km: (km * f).round() / f, min: min.round());
}

/// Ritmo min/km → "5:05".
String fmtPaceMinKm(num? minPerKm) {
  if (minPerKm == null || minPerKm <= 0) return '—';
  final s = (minPerKm * 60).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Ritmo de la unidad del deporte: bici en km/h, natación por 100 m, si no /km.
String fmtSportPace(num? minPerKm, String sport) {
  if (minPerKm == null || minPerKm <= 0) return '—';
  if (sport == 'ride') return '${_trimNum(60 / minPerKm, 1)} km/h';
  if (sport == 'swim') return '${fmtPaceMinKm(minPerKm / 10)}/100 m';
  return '${fmtPaceMinKm(minPerKm)}/km';
}
