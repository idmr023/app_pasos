// Formato de rutinas de correr: el mismo resumen que arma el backend
// (services/runWorkouts.js) para previsualizar en el editor sin ir al servidor.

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
};

/// Paso editable de una rutina de correr.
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
  });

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
      };
}

String _trimNum(double v, int decimals) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  return s.replaceAll('.', ',');
}

String fmtStepDistance(double km) => km < 1 ? '${(km * 1000).round()} m' : '${_trimNum(km, 2)} km';
String fmtStepMinutes(double min) => min < 1 ? '${(min * 60).round()} s' : '${_trimNum(min, 1)} min';

String _amount(double? km, double? min) => km != null ? fmtStepDistance(km) : (min != null ? fmtStepMinutes(min) : '?');

/// "15 min calentamiento @ suave · 6 × 800 m @ 4:30 (rec 2 min trote) · …"
String summarizeRunSteps(List<RunStep> steps) {
  const label = {'warmup': 'calentamiento', 'run': '', 'cooldown': 'enfriamiento'};
  return steps.map((s) {
    final target = s.target.trim().isEmpty ? '' : ' @ ${s.target.trim()}';
    if (s.isInterval) {
      final hasRest = s.restDistanceKm != null || s.restDurationMin != null;
      final restT = s.restTarget.trim().isEmpty ? '' : ' ${s.restTarget.trim()}';
      final rest = hasRest ? ' (rec ${_amount(s.restDistanceKm, s.restDurationMin)}$restT)' : '';
      return '${s.repeat} × ${_amount(s.distanceKm, s.durationMin)}$target$rest';
    }
    final l = label[s.kind] ?? '';
    return '${_amount(s.distanceKm, s.durationMin)}${l.isEmpty ? '' : ' $l'}$target';
  }).join(' · ');
}

/// "4:30" → 4.5 min/km. null si no es un ritmo.
double? paceToMin(String text) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(text.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) + int.parse(m.group(2)!) / 60;
}

/// Km y minutos aproximados (sin ritmo en el paso usa [easyPace] min/km).
({double km, int min}) estimateRunSteps(List<RunStep> steps, {double easyPace = 6.5}) {
  var km = 0.0;
  var min = 0.0;
  void add(double? dKm, double? dMin, String? target) {
    final pace = paceToMin(target ?? '') ?? easyPace;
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
    for (var i = 0; i < n; i++) {
      add(s.distanceKm, s.durationMin, s.target);
      if (s.isInterval && i < n - 1) add(s.restDistanceKm, s.restDurationMin, null);
    }
  }
  return (km: (km * 10).round() / 10, min: min.round());
}

/// Ritmo min/km → "5:05".
String fmtPaceMinKm(num? minPerKm) {
  if (minPerKm == null || minPerKm <= 0) return '—';
  final s = (minPerKm * 60).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
