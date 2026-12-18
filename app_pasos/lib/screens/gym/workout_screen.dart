import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../config/theme.dart';
import '../../models/exercise_progress.dart';
import '../../models/routine.dart';
import '../../models/workout.dart';
import '../../providers/gym_provider.dart';
import '../../services/audio_ducking.dart';
import '../../services/tts_service.dart';
import '../../services/workout_draft.dart';
import '../../widgets/plate_calculator_sheet.dart';
import 'workout_summary_screen.dart';

const double _kgPerLb = 0.453592;

/// Una fila de la tabla: tipo, peso (en la unidad visible), reps y check.
class _SetRow {
  SetType type = SetType.normal;
  final TextEditingController weight = TextEditingController();
  final TextEditingController reps = TextEditingController();
  bool done = false;
  /// El usuario escribió el peso: las sugerencias ya no lo pisan.
  bool weightTouched = false;
  int? rir;

  void dispose() {
    weight.dispose();
    reps.dispose();
  }
}

/// Estado de un ejercicio dentro del entrenamiento.
class _ExState {
  final RoutineExercise ex;
  final List<_SetRow> rows;
  final TextEditingController note = TextEditingController();
  final FocusNode noteFocus = FocusNode();
  String savedNote = '';
  bool noteLoaded = false;
  String unit = 'kg';
  bool unitChosen = false;
  bool calibrated = false;

  _ExState(this.ex) : rows = List.generate(max(1, ex.sets), (_) => _SetRow());

  void dispose() {
    for (final r in rows) {
      r.dispose();
    }
    note.dispose();
    noteFocus.dispose();
  }
}

/// Entrenamiento en curso al estilo de las apps de gimnasio: todos los
/// ejercicios en una lista, cada uno con su tabla Serie · Anterior · Peso ·
/// Reps · ✓, nota fija, objetivo de hoy y calculadora de discos. Al marcar una
/// serie arranca el descanso (salvo antes de un drop set).
class WorkoutScreen extends StatefulWidget {
  final String routineName;
  final List<RoutineExercise> exercises;
  /// Rutina guardada de origen (para que el backend lea rango e incremento).
  final String? routineId;
  /// Entrenamiento a medias guardado en el celular (ver [WorkoutDraftStore]):
  /// se retoma con sus series, pesos y reloj en vez de empezar de cero.
  final Map<String, dynamic>? draft;

  const WorkoutScreen({
    super.key,
    required this.routineName,
    required this.exercises,
    this.routineId,
    this.draft,
  });

  /// Hay un entrenamiento abierto (para no reabrir el borrador encima).
  static bool isOpen = false;

  /// Pantalla que retoma [draft]; null si el borrador no sirve.
  static WorkoutScreen? fromDraft(Map<String, dynamic> draft) {
    try {
      final exercises = [
        for (final it in draft['items'] as List)
          RoutineExercise.fromJson(Map<String, dynamic>.from((it as Map)['ex'] as Map)),
      ];
      if (exercises.isEmpty) return null;
      return WorkoutScreen(
        routineName: draft['routineName']?.toString() ?? '',
        routineId: draft['routineId']?.toString(),
        exercises: exercises,
        draft: draft,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> with WidgetsBindingObserver {
  late final List<_ExState> _items;
  // Hora de inicio (no un Stopwatch): el reloj sigue bien si Android cierra
  // la app en segundo plano y se retoma el borrador.
  DateTime _startedAt = DateTime.now();
  int get _elapsedSec => max(0, DateTime.now().difference(_startedAt).inSeconds);
  Timer? _ticker;
  final AudioPlayer _player = AudioPlayer();
  bool _saving = false;

  // Descanso
  DateTime? _restEnd;
  int _restTotal = 0;
  String _restLabel = '';

  // Modo guiado (por defecto): un ejercicio por página. "Ver todo" = lista.
  bool _showAll = false;
  late final PageController _pages;
  int _page = 0;
  bool _voice = true;
  /// Serie elegida a mano en cada ejercicio (si no, la primera pendiente).
  final Map<_ExState, int> _focus = {};
  /// Al terminar el descanso se pasa al siguiente ejercicio.
  bool _advanceAfterRest = false;
  final Set<_ExState> _howToOpen = {};

  // Cuenta atrás de un ejercicio por tiempo (plancha, isométricos): unos
  // segundos para colocarse y luego el tiempo de la serie.
  static const int _holdPrep = 5;
  _ExState? _holdIt;
  int _holdRow = 0;
  int _holdTotal = 0;
  /// Momento en que empieza a contar la serie (tras la preparación).
  DateTime? _holdStart;
  bool _holdGo = false;

  // Borrador en disco: último JSON guardado y si ya se cerró (guardado o salida).
  String _lastDraft = '';
  bool _draftClosed = false;

  @override
  void initState() {
    super.initState();
    _items = widget.exercises.map(_ExState.new).toList();
    final draft = widget.draft;
    if (draft != null) {
      try {
        _restoreDraft(draft);
      } catch (_) {
        // Borrador con otra forma: se empieza con lo que se haya podido leer.
      }
    }
    _pages = PageController(initialPage: _page);
    for (final it in _items) {
      it.noteFocus.addListener(() {
        if (!it.noteFocus.hasFocus) _saveNote(it);
      });
    }
    WorkoutScreen.isOpen = true;
    WidgetsBinding.instance.addObserver(this);
    useDucking(_player);
    WakelockPlus.enable();
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final gym = context.read<GymProvider>();
      gym.loadExerciseDetails(_items.map((e) => e.ex.exerciseId).toList());
      await _loadProgress();
      if (mounted && _items.isNotEmpty && _restEnd == null) _announce(_items[_page]);
    });
  }

  /// Al pasar a segundo plano se guarda ya: el reloj de 500 ms deja de correr
  /// y Android puede cerrar la app sin avisar.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _persistDraft();
  }

  // ── Borrador (no perder el entrenamiento) ──

  Map<String, dynamic> _draftMap() => {
        'routineName': widget.routineName,
        if (widget.routineId != null) 'routineId': widget.routineId,
        'startedAt': _startedAt.millisecondsSinceEpoch,
        'page': _page,
        'showAll': _showAll,
        'voice': _voice,
        if (_restEnd != null)
          'rest': {
            'end': _restEnd!.millisecondsSinceEpoch,
            'total': _restTotal,
            'label': _restLabel,
            'advance': _advanceAfterRest,
          },
        'items': [
          for (final it in _items)
            {
              // `exercise`: la clave que lee RoutineExercise.fromJson.
              'ex': {...it.ex.toJson(), 'exercise': it.ex.exerciseId},
              'unit': it.unit,
              'unitChosen': it.unitChosen,
              'calibrated': it.calibrated,
              'note': it.note.text,
              'rows': [
                for (final r in it.rows)
                  {
                    'type': r.type.id,
                    'weight': r.weight.text,
                    'reps': r.reps.text,
                    'done': r.done,
                    'touched': r.weightTouched,
                    if (r.rir != null) 'rir': r.rir,
                  },
              ],
            },
        ],
      };

  /// Guarda el estado si cambió desde la última vez (se llama cada 500 ms).
  void _persistDraft() {
    if (_draftClosed) return;
    final map = _draftMap();
    final json = jsonEncode(map);
    if (json == _lastDraft) return;
    _lastDraft = json;
    WorkoutDraftStore.save(map);
  }

  /// El entrenamiento terminó (guardado o descartado): fuera el borrador.
  void _closeDraft() {
    _draftClosed = true;
    WorkoutDraftStore.clear();
  }

  void _restoreDraft(Map<String, dynamic> d) {
    final started = (d['startedAt'] as num?)?.toInt();
    if (started != null) _startedAt = DateTime.fromMillisecondsSinceEpoch(started);
    _showAll = d['showAll'] == true;
    _voice = d['voice'] != false;
    final items = (d['items'] as List?) ?? const [];
    for (var i = 0; i < _items.length && i < items.length; i++) {
      final it = _items[i];
      final m = Map<String, dynamic>.from(items[i] as Map);
      it.unit = m['unit'] == 'lb' ? 'lb' : 'kg';
      it.unitChosen = m['unitChosen'] == true;
      it.calibrated = m['calibrated'] == true;
      it.note.text = m['note']?.toString() ?? '';
      final rows = (m['rows'] as List?) ?? const [];
      if (rows.isEmpty) continue;
      for (final r in it.rows) {
        r.dispose();
      }
      it.rows
        ..clear()
        ..addAll([
          for (final raw in rows)
            _SetRow()
              ..type = SetType.fromId((raw as Map)['type']?.toString())
              ..weight.text = raw['weight']?.toString() ?? ''
              ..reps.text = raw['reps']?.toString() ?? ''
              ..done = raw['done'] == true
              ..weightTouched = raw['touched'] == true
              ..rir = (raw['rir'] as num?)?.toInt(),
        ]);
    }
    _page = ((d['page'] as num?)?.toInt() ?? 0).clamp(0, max(0, _items.length - 1));
    // Descanso que seguía corriendo: continúa; si ya venció, no se reanuda.
    final rest = d['rest'];
    final end = rest is Map ? (rest['end'] as num?)?.toInt() : null;
    if (rest is Map && end != null && DateTime.fromMillisecondsSinceEpoch(end).isAfter(DateTime.now())) {
      _restEnd = DateTime.fromMillisecondsSinceEpoch(end);
      _restTotal = max(1, (rest['total'] as num?)?.toInt() ?? 1);
      _restLabel = rest['label']?.toString() ?? '';
      _advanceAfterRest = rest['advance'] == true;
    }
  }

  @override
  void dispose() {
    WorkoutScreen.isOpen = false;
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable();
    _ticker?.cancel();
    _player.dispose();
    _pages.dispose();
    TtsService().stop().catchError((_) {});
    for (final it in _items) {
      it.dispose();
    }
    super.dispose();
  }

  // ── Datos ──

  ExerciseProgress? _progress(_ExState it) =>
      context.read<GymProvider>().progressFor(it.ex.exerciseId);

  bool _isCalibrating(_ExState it) {
    if (it.ex.isTimed || it.calibrated) return false;
    final p = _progress(it);
    return p == null || p.isCalibrating;
  }

  int _targetReps(_ExState it) {
    if (it.ex.isTimed) {
      final p = _progress(it);
      final s = p?.next?.targetSeconds;
      if (s != null && s > 0) return s;
      if (p != null && p.currentSeconds > 0) return p.currentSeconds;
      return it.ex.targetSeconds;
    }
    return _progress(it)?.next?.targetReps ?? it.ex.defaultTargetReps;
  }

  /// Número de serie de trabajo (sin contar calentamientos), 1-based.
  int _workingIndex(_ExState it, int row) {
    var n = 0;
    for (var i = 0; i <= row; i++) {
      if (it.rows[i].type != SetType.warmup) n++;
    }
    return max(1, n);
  }

  double _toDisplay(_ExState it, double kg) => it.unit == 'lb' ? kg / _kgPerLb : kg;
  double _toKg(_ExState it, double display) => it.unit == 'lb' ? display * _kgPerLb : display;
  String _fmt(double v) => formatKg((v * 10).round() / 10);
  double? _parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  /// Serie de la sesión anterior en la misma posición (calentamientos con calentamientos).
  WorkoutSet? _previous(_ExState it, int row) {
    final last = _progress(it)?.lastSets ?? const <WorkoutSet>[];
    if (last.isEmpty) return null;
    final isWarm = it.rows[row].type == SetType.warmup;
    var k = 0;
    for (var i = 0; i < row; i++) {
      if ((it.rows[i].type == SetType.warmup) == isWarm) k++;
    }
    final pool = last.where((s) => (s.type == SetType.warmup) == isWarm).toList();
    return k < pool.length ? pool[k] : null;
  }

  Future<void> _loadProgress() async {
    final gym = context.read<GymProvider>();
    await gym.loadProgress(_items.map((e) => e.ex.exerciseId).toSet().toList());
    if (!mounted) return;
    setState(() {
      for (final it in _items) {
        final p = _progress(it);
        if (p == null) continue;
        if (!it.unitChosen) it.unit = p.unit;
        if (!it.noteLoaded) {
          it.noteLoaded = true;
          it.savedNote = p.note;
          if (it.note.text.isEmpty) it.note.text = p.note;
        }
        _applySuggestedWeights(it);
      }
    });
  }

  /// Precarga el peso sugerido en las series sin tocar.
  void _applySuggestedWeights(_ExState it) {
    final p = _progress(it);
    if (p == null || it.ex.isTimed) return;
    for (var i = 0; i < it.rows.length; i++) {
      final r = it.rows[i];
      if (r.done || r.weightTouched || r.type == SetType.warmup) continue;
      final w = p.weightForSet(_workingIndex(it, i));
      if (w > 0) r.weight.text = _fmt(_toDisplay(it, w));
    }
  }

  Future<void> _saveNote(_ExState it) async {
    final text = it.note.text.trim();
    if (text == it.savedNote) return;
    final res = await context.read<GymProvider>().updateProgress(
      it.ex.exerciseId,
      {'note': text, 'exerciseName': it.ex.exerciseName},
    );
    if (res != null) it.savedNote = text;
  }

  // ── Reloj y descanso ──

  void _tick() {
    if (!mounted) return;
    final end = _restEnd;
    if (end != null && !DateTime.now().isBefore(end)) {
      _restEnd = null;
      HapticFeedback.heavyImpact();
      _beep();
      _afterRest();
    }
    final hold = _holdStart;
    if (hold != null) {
      final now = DateTime.now();
      if (!_holdGo && !now.isBefore(hold)) {
        _holdGo = true;
        HapticFeedback.heavyImpact();
        _beep();
      }
      if (!now.isBefore(hold.add(Duration(seconds: _holdTotal)))) _endHold(save: true, completed: true);
    }
    _persistDraft();
    setState(() {});
  }

  void _beep() {
    _player.play(UrlSource('https://actions.google.com/sounds/v1/alarms/beep_short.ogg')).catchError((_) {});
  }

  // ── Cuenta atrás de ejercicios por tiempo ──

  /// Arranca la cuenta atrás de la serie [row]: [_holdPrep] s para colocarse
  /// y luego los segundos de la serie. Usa la hora real, así sigue bien con
  /// el celular bloqueado.
  void _startHold(_ExState it, int row) {
    final secs = _repsValue(it, row);
    if (secs <= 0 || it.rows[row].done) return;
    FocusScope.of(context).unfocus();
    HapticFeedback.mediumImpact();
    setState(() {
      _holdIt = it;
      _holdRow = row;
      _holdTotal = secs;
      _holdGo = false;
      _holdStart = DateTime.now().add(const Duration(seconds: _holdPrep));
    });
    if (_voice) TtsService().speak('Prepárate. $secs segundos.').catchError((_) {});
  }

  /// Cierra la cuenta atrás. Con [save] anota los segundos aguantados (todos
  /// si [completed], los que iban si se cortó antes) y marca la serie.
  void _endHold({required bool save, bool completed = false}) {
    final it = _holdIt, start = _holdStart;
    if (it == null || start == null) return;
    final row = _holdRow;
    final held = completed ? _holdTotal : DateTime.now().difference(start).inSeconds.clamp(0, _holdTotal);
    setState(() {
      _holdIt = null;
      _holdStart = null;
    });
    if (!save || held <= 0 || row >= it.rows.length || it.rows[row].done) return;
    if (completed) {
      HapticFeedback.heavyImpact();
      _beep();
    }
    it.rows[row].reps.text = '$held';
    _toggleDone(it, row);
  }

  void _skipRest() {
    setState(() => _restEnd = null);
    _afterRest();
  }

  /// Fin del descanso: pasa al siguiente ejercicio si tocaba y anuncia la serie.
  void _afterRest() {
    if (_advanceAfterRest) {
      _advanceAfterRest = false;
      _goToNextPending();
    } else if (_page < _items.length) {
      _announce(_items[_page]);
    }
  }

  /// Va al siguiente ejercicio con series pendientes (en el modo guiado).
  void _goToNextPending() {
    if (_items.isEmpty) return;
    for (var k = 1; k <= _items.length; k++) {
      final i = (_page + k) % _items.length;
      if (_items[i].rows.any((r) => !r.done)) {
        _goToPage(i);
        return;
      }
    }
  }

  void _goToPage(int i) {
    if (_pages.hasClients) {
      _pages.animateToPage(i, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
    } else {
      setState(() => _page = i);
    }
  }

  /// Voz: "Sentadilla. Serie 2 de 4: 62,5 kilos, 10 repeticiones."
  void _announce(_ExState it) {
    if (!_voice || _showAll) return;
    final row = _focusRow(it);
    if (it.rows[row].done) return;
    final w = it.ex.isTimed ? 0.0 : _weightValue(it, row);
    final reps = _repsValue(it, row);
    final unit = it.unit == 'lb' ? 'libras' : 'kilos';
    final parts = <String>[
      it.ex.exerciseName,
      'Serie ${row + 1} de ${it.rows.length}',
      if (w > 0) '${_fmt(w).replaceAll('.', ',')} $unit',
      it.ex.isTimed ? '$reps segundos' : '$reps repeticiones',
    ];
    TtsService().speak(parts.join('. ')).catchError((_) {});
  }

  void _startRest(int seconds, String label) {
    if (seconds <= 0) return;
    setState(() {
      _restTotal = seconds;
      _restLabel = label;
      _restEnd = DateTime.now().add(Duration(seconds: seconds));
    });
  }

  void _adjustRest(int delta) {
    final end = _restEnd;
    if (end == null) return;
    setState(() {
      final next = end.add(Duration(seconds: delta));
      if (!next.isAfter(DateTime.now())) {
        _restEnd = null;
      } else {
        _restEnd = next;
        _restTotal = max(1, _restTotal + delta);
      }
    });
  }

  // ── Acciones de serie ──

  Future<void> _toggleDone(_ExState it, int row) async {
    final r = it.rows[row];
    if (r.done) {
      setState(() => r.done = false);
      return;
    }
    FocusScope.of(context).unfocus();
    // Vacíos: se usa lo que muestra la fila (lo anterior o el objetivo).
    if (_parse(r.weight.text) == null) {
      final prev = _previous(it, row);
      if (prev != null && prev.weightKg > 0 && !it.ex.isTimed) {
        r.weight.text = _fmt(_toDisplay(it, prev.weightKg));
      }
    }
    if (int.tryParse(r.reps.text.trim()) == null) {
      r.reps.text = '${r.type == SetType.warmup ? (_previous(it, row)?.reps ?? _targetReps(it)) : _targetReps(it)}';
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _focus.remove(it);
      r.done = true;
      // La siguiente serie sin peso hereda este.
      final w = r.weight.text.trim();
      if (row + 1 < it.rows.length) {
        final next = it.rows[row + 1];
        if (!next.done && next.weight.text.trim().isEmpty && next.type != SetType.warmup && w.isNotEmpty) {
          next.weight.text = w;
        }
      }
    });

    final kg = _toKg(it, _parse(r.weight.text) ?? 0);
    if (r.type != SetType.warmup && _isCalibrating(it) && kg > 0) {
      await _askReserve(it, row, kg);
      if (!mounted) return;
    }

    // Descanso: no antes de un drop set ni al terminar todo.
    final nextRow = row + 1 < it.rows.length ? it.rows[row + 1] : null;
    final allDone = _items.every((e) => e.rows.every((x) => x.done));
    final exerciseDone = it.rows.every((x) => x.done);
    if (allDone) {
      setState(() => _restEnd = null);
      if (_voice && !_showAll) TtsService().speak('¡Terminaste! Toca Terminar entrenamiento para guardarlo.').catchError((_) {});
    } else if (nextRow?.type == SetType.drop) {
      if (_voice && !_showAll) TtsService().speak('Drop set: baja el peso y sigue sin descanso.').catchError((_) {});
    } else {
      final label = nextRow != null
          ? '${it.ex.exerciseName} · serie ${row + 2}'
          : 'Siguiente ejercicio';
      _advanceAfterRest = exerciseDone;
      if (it.ex.restTime > 0) {
        _startRest(it.ex.restTime, label);
      } else {
        _afterRest();
      }
    }
  }

  /// Calibración: "¿Cuántas repeticiones te quedaban?" → ajusta las series que faltan.
  Future<void> _askReserve(_ExState it, int row, double kg) async {
    final rir = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.radius))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('¿Cuántas repeticiones te quedaban?', style: AppTheme.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text('Así encontramos tu peso base', style: AppTheme.bodySmall, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              for (final opt in const [('4 o más', 4), ('2 o 3', 2), ('0 o 1', 0), ('No llegué', -1)])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton(onPressed: () => Navigator.pop(ctx, opt.$2), child: Text(opt.$1)),
                ),
            ],
          ),
        ),
      ),
    );
    if (rir == null || !mounted) return;
    final step = it.ex.incrementKg > 0 ? it.ex.incrementKg : 2.5;
    final double nextKg;
    final String msg;
    if (rir >= 4) {
      nextKg = kg + step;
      msg = 'Te sobraba: prueba ${_fmt(_toDisplay(it, nextKg))} ${it.unit} en la siguiente serie';
    } else if (rir >= 2) {
      nextKg = kg;
      it.calibrated = true;
      msg = '${_fmt(_toDisplay(it, kg))} ${it.unit} queda como tu peso base';
    } else {
      nextKg = max(0.0, kg - step);
      msg = 'Muy pesado: prueba ${_fmt(_toDisplay(it, nextKg))} ${it.unit} en la siguiente serie';
    }
    setState(() {
      it.rows[row].rir = rir;
      for (var i = row + 1; i < it.rows.length; i++) {
        final r = it.rows[i];
        if (r.done || r.type == SetType.warmup) continue;
        r.weight.text = _fmt(_toDisplay(it, nextKg));
        r.weightTouched = true;
        if (!it.calibrated) break; // solo la siguiente hasta encontrar la base
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _editSetType(_ExState it, int row) async {
    final choice = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.radius))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Align(alignment: Alignment.centerLeft, child: Text('TIPO DE SERIE', style: AppTheme.labelLarge)),
          ),
          for (final t in SetType.values)
            ListTile(
              leading: _SetBadge(type: t, number: row + 1, selected: it.rows[row].type == t),
              title: Text(t.label),
              subtitle: Text(switch (t) {
                SetType.normal => 'Serie de trabajo',
                SetType.warmup => 'No cuenta para récords ni progresión',
                SetType.drop => 'Bajas el peso sin descanso',
                SetType.failure => 'Hasta no poder más; cuenta como serie de trabajo',
              }),
              onTap: () => Navigator.pop(ctx, t),
            ),
          if (it.rows.length > 1)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppTheme.error),
              title: const Text('Eliminar serie', style: TextStyle(color: AppTheme.error)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    setState(() {
      if (choice == 'delete') {
        final removed = it.rows.removeAt(row);
        // Tras el frame: los TextField aún tienen los controladores.
        WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
      } else if (choice is SetType) {
        it.rows[row].type = choice;
      }
    });
  }

  void _addSet(_ExState it) {
    setState(() {
      final row = _SetRow();
      final last = it.rows.isNotEmpty ? it.rows.last : null;
      if (last != null) row.weight.text = last.weight.text;
      it.rows.add(row);
    });
  }

  Future<void> _toggleUnit(_ExState it) async {
    final next = it.unit == 'kg' ? 'lb' : 'kg';
    setState(() {
      for (final r in it.rows) {
        final v = _parse(r.weight.text);
        if (v == null) continue;
        final kg = _toKg(it, v);
        r.weight.text = _fmt(next == 'lb' ? kg / _kgPerLb : kg);
      }
      it.unit = next;
      it.unitChosen = true;
    });
    context.read<GymProvider>().updateProgress(it.ex.exerciseId, {'unit': next, 'exerciseName': it.ex.exerciseName});
  }

  void _openPlates(_ExState it) {
    final pending = it.rows.firstWhere((r) => !r.done, orElse: () => it.rows.last);
    final kg = _toKg(it, _parse(pending.weight.text) ?? 0);
    showPlateCalculator(context, kg, unit: it.unit);
  }

  // ── Terminar ──

  int get _doneCount => _items.fold(0, (n, it) => n + it.rows.where((r) => r.done).length);
  int get _totalCount => _items.fold(0, (n, it) => n + it.rows.length);

  Future<bool> _confirm(String title, String body, String ok) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
        ],
      ),
    );
    return res == true;
  }

  Future<void> _exit() async {
    if (_doneCount == 0 || await _confirm('¿Salir sin guardar?', 'Se perderán las series que marcaste.', 'Salir')) {
      _closeDraft();
      if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _finish() async {
    FocusScope.of(context).unfocus();
    if (_doneCount == 0) {
      await _confirm('Aún no marcas series', 'Marca ✓ en cada serie que termines para registrarla.', 'Entendido');
      return;
    }
    final pending = _totalCount - _doneCount;
    if (pending > 0 &&
        !await _confirm('¿Terminar el entrenamiento?', 'Hay $pending ${pending == 1 ? 'serie' : 'series'} sin marcar: no se guardarán.', 'Terminar')) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _saving = true;
      _restEnd = null;
    });

    final gym = context.read<GymProvider>();
    for (final it in _items) {
      await _saveNote(it);
    }

    final exercises = <Map<String, dynamic>>[];
    final recap = <WorkoutRecapItem>[];
    for (final it in _items) {
      final logs = <WorkoutSet>[];
      for (final r in it.rows.where((r) => r.done)) {
        final value = int.tryParse(r.reps.text.trim()) ?? 0;
        logs.add(WorkoutSet(
          weightKg: _toKg(it, _parse(r.weight.text) ?? 0),
          reps: it.ex.isTimed ? 0 : value,
          seconds: it.ex.isTimed ? value : 0,
          rir: r.rir,
          type: r.type,
        ));
      }
      if (logs.isEmpty) continue;
      recap.add(WorkoutRecapItem(name: it.ex.exerciseName, sets: logs, unit: it.unit, timed: it.ex.isTimed));
      final working = logs.where((l) => l.type != SetType.warmup);
      exercises.add({
        'exerciseId': it.ex.exerciseId,
        'exerciseName': it.ex.exerciseName,
        'setsCompleted': logs.length,
        'repsCompleted': it.ex.reps,
        'weightKg': working.fold<double>(0, (m, l) => max(m, l.weightKg)),
        'setLogs': logs.map((l) => l.toJson()).toList(),
        // Prescripción usada hoy (puede tener cambios aún no guardados en la rutina).
        'prescription': {
          'sets': it.ex.sets,
          'reps': it.ex.reps,
          if (it.ex.repsMin != null && it.ex.repsMax != null) 'repsMin': it.ex.repsMin,
          if (it.ex.repsMin != null && it.ex.repsMax != null) 'repsMax': it.ex.repsMax,
          'incrementKg': it.ex.incrementKg,
        },
      });
    }

    final duration = _elapsedSec;
    final ok = await gym.logWorkout({
      'routineName': widget.routineName,
      if (widget.routineId != null && widget.routineId!.isNotEmpty) 'routineId': widget.routineId,
      'duration': duration,
      'exercises': exercises,
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) {
      // No se pierde nada: el entrenamiento sigue abierto para reintentar.
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('No se pudo guardar: ${gym.error ?? 'revisa tu conexión'}. Vuelve a tocar Terminar.'),
        backgroundColor: AppTheme.error,
      ));
      return;
    }
    _closeDraft();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => WorkoutSummaryScreen(
          routineName: widget.routineName,
          durationSec: duration,
          recap: recap,
        ),
      ),
    );
  }

  // ── UI ──

  @override
  Widget build(BuildContext context) {
    // Se escucha aquí: los ítems de la lista se construyen fuera de build().
    context.watch<GymProvider>();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // Atrás durante la cuenta atrás: la cancela, no sale del entrenamiento.
        if (_holdStart != null) {
          _endHold(save: false);
        } else {
          _exit();
        }
      },
      child: Stack(children: [
        _showAll ? _buildListScaffold() : _buildGuidedScaffold(),
        if (_holdStart != null) Positioned.fill(child: _buildHoldOverlay()),
      ]),
    );
  }

  /// Cuenta atrás a pantalla completa: "PREPÁRATE" y luego el tiempo de la serie.
  Widget _buildHoldOverlay() {
    final it = _holdIt!;
    final now = DateTime.now();
    final prep = now.isBefore(_holdStart!);
    final end = _holdStart!.add(Duration(seconds: _holdTotal));
    final leftMs = max(0, (prep ? _holdStart! : end).difference(now).inMilliseconds);
    final secs = (leftMs / 1000).ceil();
    final txt = prep ? '$secs' : '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}';
    final color = prep ? AppTheme.gold : AppTheme.primary;
    return Material(
      color: AppTheme.background,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Spacer(),
            Text(prep ? 'PREPÁRATE' : 'AGUANTA', style: AppTheme.labelLarge.copyWith(color: color)),
            const SizedBox(height: 6),
            Text(
              '${it.ex.exerciseName} · serie ${_holdRow + 1} de ${it.rows.length}',
              style: AppTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: 220,
              height: 220,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: (leftMs / 1000) / (prep ? _holdPrep : max(1, _holdTotal)),
                    strokeWidth: 8,
                    backgroundColor: AppTheme.border,
                    valueColor: AlwaysStoppedAnimation(color),
                  ),
                ),
                Text(txt, style: AppTheme.counterLarge.copyWith(fontSize: 56)),
              ]),
            ),
            const SizedBox(height: 24),
            Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 8, children: [
              OutlinedButton(onPressed: () => _endHold(save: false), child: const Text('Cancelar')),
              if (!prep) ElevatedButton(onPressed: () => _endHold(save: true), child: const Text('Solté antes')),
            ]),
            const Spacer(),
            Text(
              prep ? 'Colócate: empieza al sonar el pitido.' : 'Suelta cuando suene el pitido. Se anota solo.',
              style: AppTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      ),
    );
  }

  Widget _buildListScaffold() {
    return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _buildTopBar(),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: _items.length + 1,
                  itemBuilder: (_, i) => i < _items.length
                      ? _buildExercise(_items[i])
                      : Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SizedBox(
                            height: 52,
                            child: ElevatedButton(
                              onPressed: _saving ? null : _finish,
                              child: const Text('Terminar entrenamiento'),
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: _restEnd != null ? _buildRestBar() : null,
    );
  }

  Widget _buildTopBar() {
    final s = _elapsedSec;
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    final time = h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}'
        : '${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
    final total = _totalCount;
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border))),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
          child: Row(children: [
            IconButton(tooltip: 'Salir', icon: const Icon(Icons.close), onPressed: _exit),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.routineName, style: AppTheme.titleMedium, overflow: TextOverflow.ellipsis),
                Text('$time · $_doneCount/$total series', style: AppTheme.mono(size: 12, color: AppTheme.grey)),
              ]),
            ),
            IconButton(
              tooltip: _voice ? 'Silenciar voz' : 'Activar voz',
              icon: Icon(_voice ? Icons.volume_up_outlined : Icons.volume_off_outlined, size: 20),
              onPressed: () {
                setState(() => _voice = !_voice);
                if (!_voice) TtsService().stop().catchError((_) {});
              },
            ),
            IconButton(
              tooltip: _showAll ? 'Modo guiado' : 'Ver todo',
              icon: Icon(_showAll ? Icons.view_carousel_outlined : Icons.view_list_outlined, size: 20),
              onPressed: _toggleView,
            ),
            SizedBox(
              height: 40,
              child: ElevatedButton(
                onPressed: _saving ? null : _finish,
                child: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Terminar'),
              ),
            ),
          ]),
        ),
        LinearProgressIndicator(
          value: total > 0 ? _doneCount / total : 0,
          minHeight: 2,
          backgroundColor: AppTheme.border,
          valueColor: const AlwaysStoppedAnimation(AppTheme.primary),
        ),
      ]),
    );
  }

  Widget _buildExercise(_ExState it) {
    final ex = it.ex;
    final imageUrl = context.read<GymProvider>().exerciseDetail(ex.exerciseId)?.imageUrl ?? '';
    final allDone = it.rows.isNotEmpty && it.rows.every((r) => r.done);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: AppTheme.panel(borderColor: allDone ? AppTheme.tertiary.withValues(alpha: 0.5) : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 0),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                clipBehavior: Clip.antiAlias,
                decoration: AppTheme.panel(color: AppTheme.surfaceAlt),
                child: imageUrl.isEmpty
                    ? const Icon(Icons.fitness_center, size: 18, color: AppTheme.darkGrey)
                    : CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => const Icon(Icons.fitness_center, size: 18, color: AppTheme.darkGrey),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  ex.exerciseName.isNotEmpty ? ex.exerciseName : 'Ejercicio',
                  style: AppTheme.titleMedium.copyWith(color: allDone ? AppTheme.tertiary : AppTheme.white),
                ),
              ),
              if (!ex.isTimed)
                IconButton(
                  tooltip: 'Calculadora de discos',
                  icon: const Icon(Icons.calculate_outlined, size: 20),
                  onPressed: () => _openPlates(it),
                ),
              PopupMenuButton<String>(
                tooltip: 'Opciones',
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (v) {
                  if (v == 'unit') _toggleUnit(it);
                  if (v == 'plates') _openPlates(it);
                },
                itemBuilder: (_) => [
                  if (!ex.isTimed)
                    PopupMenuItem(value: 'unit', child: Text(it.unit == 'kg' ? 'Usar libras (lb)' : 'Usar kilos (kg)')),
                  if (!ex.isTimed) const PopupMenuItem(value: 'plates', child: Text('Calculadora de discos')),
                ],
              ),
            ]),
          ),
          _buildTarget(it),
          _buildNote(it),
          _buildTableHeader(it),
          for (var i = 0; i < it.rows.length; i++) _buildRow(it, i),
          TextButton.icon(
            onPressed: () => _addSet(it),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Añadir serie'),
          ),
        ],
      ),
    );
  }

  /// Objetivo de hoy + cuánto subir y cuándo.
  Widget _buildTarget(_ExState it) {
    final ex = it.ex;
    final p = context.read<GymProvider>().progressFor(ex.exerciseId);
    final range = ex.repsMin != null && ex.repsMax != null ? '${ex.repsMin}-${ex.repsMax}' : ex.reps;
    final u = it.unit;
    String w(double kg) => '${_fmt(_toDisplay(it, kg))} $u';

    final parts = <String>[];
    Color color = AppTheme.grey;
    if (ex.isTimed) {
      final secs = _targetReps(it);
      parts.add('Objetivo: ${ex.sets} × $secs s');
      parts.add('completa todas y sube a ${secs + 5} s');
    } else if (p == null || p.isCalibrating) {
      parts.add('Calibrando: elige un peso con el que llegues a ${ex.defaultTargetReps} reps y te sobren unas 2');
      color = AppTheme.tertiary;
    } else {
      final n = p.next;
      if (n != null && n.isBridge) {
        parts.add('Puente: ${n.heavySets} ${n.heavySets == 1 ? 'serie' : 'series'} con ${w(n.weightKg)}, el resto con ${w(n.baseWeightKg)}');
      } else {
        parts.add('Objetivo: ${w(p.weightForSet(1))} × $range');
      }
      final repsMax = ex.repsMax ?? int.tryParse(ex.reps.trim());
      if (repsMax != null && ex.incrementKg > 0) {
        parts.add('sube +${formatKg(ex.incrementKg)} kg al lograr ${ex.sets} × $repsMax');
      }
      if (n != null && n.isDeload) color = AppTheme.error;
    }
    if (p != null && p.loadNote.isNotEmpty) parts.add(p.loadNote);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Text(parts.join(' · '), style: AppTheme.bodySmall.copyWith(color: color)),
    );
  }

  Widget _buildNote(_ExState it) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: TextField(
        controller: it.note,
        focusNode: it.noteFocus,
        minLines: 1,
        maxLines: 3,
        maxLength: 500,
        style: AppTheme.bodyMedium.copyWith(color: AppTheme.white),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _saveNote(it),
        decoration: InputDecoration(
          isDense: true,
          counterText: '',
          hintText: 'Nota del ejercicio (asiento 4, agarre cerrado…)',
          prefixIcon: const Icon(Icons.sticky_note_2_outlined, size: 18, color: AppTheme.gold),
          prefixIconConstraints: const BoxConstraints(minWidth: 32),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: AppTheme.gold)),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
        ),
      ),
    );
  }

  static const double _colSet = 40, _colWeight = 76, _colReps = 64, _colCheck = 48;

  Widget _buildTableHeader(_ExState it) {
    final style = AppTheme.labelLarge.copyWith(fontSize: 11);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(children: [
        SizedBox(width: _colSet, child: Text('SERIE', style: style, textAlign: TextAlign.center)),
        Expanded(child: Text('ANTERIOR', style: style, textAlign: TextAlign.center)),
        SizedBox(width: _colWeight, child: Text(it.ex.isTimed ? 'KG' : it.unit.toUpperCase(), style: style, textAlign: TextAlign.center)),
        SizedBox(width: _colReps, child: Text(it.ex.isTimed ? 'SEG' : 'REPS', style: style, textAlign: TextAlign.center)),
        const SizedBox(width: _colCheck, child: Icon(Icons.check, size: 14, color: AppTheme.grey)),
      ]),
    );
  }

  Widget _buildRow(_ExState it, int i) {
    final r = it.rows[i];
    final prev = _previous(it, i);
    final timed = it.ex.isTimed;
    final prevTxt = prev == null
        ? '—'
        : timed
            ? '${prev.seconds} s'
            : prev.weightKg > 0
                ? '${_fmt(_toDisplay(it, prev.weightKg))} × ${prev.reps}'
                : '${prev.reps} reps';
    final numberOfType = r.type == SetType.normal
        ? it.rows.take(i + 1).where((x) => x.type == SetType.normal).length
        : 0;
    final pr = context.read<GymProvider>().getPrForExercise(it.ex.exerciseId);
    final kg = _toKg(it, _parse(r.weight.text) ?? 0);
    final isPr = r.done && r.type != SetType.warmup && pr > 0 && kg > pr;

    return Container(
      color: r.done ? AppTheme.tertiary.withValues(alpha: 0.12) : null,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(children: [
        SizedBox(
          width: _colSet,
          child: InkWell(
            onTap: () => _editSetType(it, i),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(child: _SetBadge(type: r.type, number: numberOfType)),
            ),
          ),
        ),
        Expanded(
          child: InkWell(
            // Tocar "Anterior" copia esos valores a la fila.
            onTap: prev == null || r.done
                ? null
                : () => setState(() {
                      if (!timed && prev.weightKg > 0) {
                        r.weight.text = _fmt(_toDisplay(it, prev.weightKg));
                        r.weightTouched = true;
                      }
                      r.reps.text = '${timed ? prev.seconds : prev.reps}';
                    }),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (isPr) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.emoji_events, size: 14, color: AppTheme.gold)),
                Flexible(
                  child: Text(prevTxt, style: AppTheme.mono(size: 12, color: AppTheme.grey), overflow: TextOverflow.ellipsis),
                ),
              ]),
            ),
          ),
        ),
        SizedBox(
          width: _colWeight,
          child: timed
              ? (r.done
                  ? Center(child: Text('—', style: AppTheme.mono(color: AppTheme.darkGrey)))
                  : IconButton(
                      tooltip: 'Cuenta atrás',
                      icon: const Icon(Icons.timer_outlined, size: 20, color: AppTheme.primary),
                      onPressed: () => _startHold(it, i),
                    ))
              : _cell(r.weight, hint: prev != null && prev.weightKg > 0 ? _fmt(_toDisplay(it, prev.weightKg)) : '0', decimal: true, enabled: !r.done,
                  onChanged: (_) => r.weightTouched = true),
        ),
        SizedBox(
          width: _colReps,
          child: _cell(r.reps, hint: '${_targetReps(it)}', decimal: false, enabled: !r.done),
        ),
        SizedBox(
          width: _colCheck,
          child: IconButton(
            tooltip: r.done ? 'Desmarcar' : 'Serie hecha',
            onPressed: () => _toggleDone(it, i),
            icon: Container(
              width: 30,
              height: 30,
              decoration: AppTheme.panel(
                r: AppTheme.radiusSmall,
                color: r.done ? AppTheme.tertiary : AppTheme.surfaceAlt,
                borderColor: r.done ? AppTheme.tertiary : AppTheme.borderStrong,
              ),
              child: Icon(Icons.check, size: 18, color: r.done ? Colors.black : AppTheme.darkGrey),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _cell(TextEditingController c, {required String hint, required bool decimal, required bool enabled, ValueChanged<String>? onChanged}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: TextField(
        controller: c,
        enabled: enabled,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(decimal ? r'[0-9.,]' : r'[0-9]'))],
        style: AppTheme.mono(size: 15, weight: FontWeight.w700),
        onChanged: onChanged,
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: AppTheme.mono(size: 15, color: AppTheme.darkGrey),
          filled: true,
          fillColor: enabled ? AppTheme.surfaceAlt : Colors.transparent,
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(AppTheme.radiusSmall)), borderSide: BorderSide.none),
          focusedBorder: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(AppTheme.radiusSmall)),
            borderSide: BorderSide(color: AppTheme.primary),
          ),
        ),
      ),
    );
  }

  // ── Modo guiado ──

  void _toggleView() {
    FocusScope.of(context).unfocus();
    setState(() => _showAll = !_showAll);
    if (!_showAll) {
      // Volver a la página del ejercicio en curso.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pages.hasClients) _pages.jumpToPage(_page);
      });
    }
  }

  /// Serie que se muestra en grande: la elegida o la primera pendiente.
  int _focusRow(_ExState it) {
    final f = _focus[it];
    if (f != null && f < it.rows.length) return f;
    final i = it.rows.indexWhere((r) => !r.done);
    return i >= 0 ? i : it.rows.length - 1;
  }

  double _weightStep(_ExState it) => it.unit == 'lb' ? 5 : (it.ex.incrementKg > 0 ? it.ex.incrementKg : 2.5);

  /// Peso visible de la fila: lo escrito, si no lo anterior, si no 0.
  double _weightValue(_ExState it, int row) {
    final typed = _parse(it.rows[row].weight.text);
    if (typed != null) return typed;
    final prev = _previous(it, row);
    return prev != null && prev.weightKg > 0 ? _toDisplay(it, prev.weightKg) : 0;
  }

  int _repsValue(_ExState it, int row) {
    final typed = int.tryParse(it.rows[row].reps.text.trim());
    if (typed != null) return typed;
    if (it.rows[row].type == SetType.warmup) return _previous(it, row)?.reps ?? _targetReps(it);
    return _targetReps(it);
  }

  void _stepWeight(_ExState it, int row, double delta) {
    final v = max(0.0, _weightValue(it, row) + delta);
    HapticFeedback.selectionClick();
    setState(() {
      it.rows[row].weight.text = _fmt(v);
      it.rows[row].weightTouched = true;
    });
  }

  void _stepReps(_ExState it, int row, int delta) {
    final v = (_repsValue(it, row) + delta).clamp(0, it.ex.isTimed ? 3600 : 200);
    HapticFeedback.selectionClick();
    setState(() => it.rows[row].reps.text = '$v');
  }

  Future<void> _typeValue(_ExState it, int row, {required bool weight}) async {
    final ctrl = TextEditingController(
      text: weight ? _fmt(_weightValue(it, row)) : '${_repsValue(it, row)}',
    );
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(weight ? 'Peso (${it.unit})' : (it.ex.isTimed ? 'Segundos' : 'Repeticiones')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.numberWithOptions(decimal: weight),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(weight ? r'[0-9.,]' : r'[0-9]'))],
          style: AppTheme.counterMedium,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Listo')),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.dispose());
    if (res == null || !mounted) return;
    setState(() {
      if (weight) {
        final v = _parse(res);
        if (v == null) return;
        it.rows[row].weight.text = _fmt(v);
        it.rows[row].weightTouched = true;
      } else {
        final v = int.tryParse(res.trim());
        if (v != null) it.rows[row].reps.text = '$v';
      }
    });
  }

  Future<void> _openNote(_ExState it) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.radius))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('NOTA DE ${it.ex.exerciseName.toUpperCase()}', style: AppTheme.labelLarge),
          const SizedBox(height: 4),
          Text('Se guarda y la verás cada vez que hagas este ejercicio.', style: AppTheme.bodySmall),
          const SizedBox(height: 12),
          TextField(
            controller: it.note,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            maxLength: 500,
            decoration: const InputDecoration(hintText: 'Asiento en 4, agarre cerrado, bajar lento…'),
          ),
          const SizedBox(height: 8),
          ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Guardar nota')),
        ]),
      ),
    );
    if (mounted) {
      setState(() {});
      _saveNote(it);
    }
  }

  Widget _buildGuidedScaffold() {
    return Scaffold(
      body: SafeArea(
        child: Stack(children: [
          Column(children: [
            _buildTopBar(),
            _buildExerciseDots(),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: _items.length,
                onPageChanged: (i) {
                  setState(() => _page = i);
                  if (_restEnd == null) _announce(_items[i]);
                },
                itemBuilder: (_, i) => _buildGuidedPage(_items[i], i),
              ),
            ),
          ]),
          if (_restEnd != null) Positioned.fill(child: _buildRestOverlay()),
        ]),
      ),
    );
  }

  /// Un segmento por ejercicio: verde hecho, naranja el actual.
  Widget _buildExerciseDots() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Row(children: [
        for (var i = 0; i < _items.length; i++)
          Expanded(
            child: GestureDetector(
              onTap: () => _goToPage(i),
              child: Container(
                height: 4,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: _items[i].rows.every((r) => r.done)
                      ? AppTheme.tertiary
                      : i == _page
                          ? AppTheme.primary
                          : AppTheme.border,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _buildGuidedPage(_ExState it, int index) {
    final ex = it.ex;
    final detail = context.read<GymProvider>().exerciseDetail(ex.exerciseId);
    final imageUrl = detail?.imageUrl ?? '';
    final howTo = detail?.displayDescription.trim() ?? '';
    final row = _focusRow(it);
    final r = it.rows[row];
    final prev = _previous(it, row);
    final exerciseDone = it.rows.every((x) => x.done);
    final allDone = _items.every((e) => e.rows.every((x) => x.done));
    final timed = ex.isTimed;
    final howOpen = _howToOpen.contains(it);
    final tags = [detail?.muscle, detail?.equipment].whereType<String>().where((t) => t.isNotEmpty).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // Animación / imagen del ejercicio
        Container(
          height: 210,
          clipBehavior: Clip.antiAlias,
          decoration: AppTheme.panel(color: Colors.white),
          child: imageUrl.isEmpty
              ? Container(
                  color: AppTheme.surfaceAlt,
                  child: const Center(child: Icon(Icons.fitness_center, size: 64, color: AppTheme.darkGrey)),
                )
              : CachedNetworkImage(
                  imageUrl: imageUrl,
                  fit: BoxFit.contain,
                  placeholder: (_, __) => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  errorWidget: (_, __, ___) => Container(
                    color: AppTheme.surfaceAlt,
                    child: const Center(child: Icon(Icons.fitness_center, size: 64, color: AppTheme.darkGrey)),
                  ),
                ),
        ),
        const SizedBox(height: 14),
        Text('EJERCICIO ${index + 1} DE ${_items.length}', style: AppTheme.labelLarge.copyWith(fontSize: 11)),
        const SizedBox(height: 2),
        Text(ex.exerciseName.isNotEmpty ? ex.exerciseName : 'Ejercicio', style: AppTheme.headlineMedium),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [for (final t in tags) _Tag(t)]),
        ],
        if (howTo.isNotEmpty) ...[
          const SizedBox(height: 10),
          InkWell(
            onTap: () => setState(() => howOpen ? _howToOpen.remove(it) : _howToOpen.add(it)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CÓMO SE HACE', style: AppTheme.labelLarge.copyWith(fontSize: 11, color: AppTheme.secondary)),
              const SizedBox(height: 2),
              Text(howTo, style: AppTheme.bodyMedium, maxLines: howOpen ? null : 3, overflow: howOpen ? null : TextOverflow.ellipsis),
              Text(howOpen ? 'Ver menos' : 'Ver más', style: AppTheme.bodySmall.copyWith(color: AppTheme.secondary)),
            ]),
          ),
        ],
        if (it.note.text.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          InkWell(
            onTap: () => _openNote(it),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: AppTheme.accentPanel(accent: AppTheme.gold),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.sticky_note_2_outlined, size: 16, color: AppTheme.gold),
                const SizedBox(width: 8),
                Expanded(child: Text(it.note.text.trim(), style: AppTheme.bodyMedium.copyWith(color: AppTheme.white))),
              ]),
            ),
          ),
        ],
        const SizedBox(height: 16),

        // Serie actual
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          decoration: AppTheme.panel(borderColor: r.done ? AppTheme.tertiary : AppTheme.primary.withValues(alpha: 0.6)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              InkWell(onTap: () => _editSetType(it, row), child: _SetBadge(type: r.type, number: row + 1, selected: true)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  r.done
                      ? 'SERIE ${row + 1} · HECHA'
                      : 'SERIE ${row + 1} DE ${it.rows.length}${r.type == SetType.normal ? '' : ' · ${r.type.label.toUpperCase()}'}',
                  style: AppTheme.labelLarge.copyWith(color: r.done ? AppTheme.tertiary : AppTheme.white),
                ),
              ),
              if (prev != null)
                InkWell(
                  onTap: r.done
                      ? null
                      : () => setState(() {
                            if (!timed && prev.weightKg > 0) {
                              r.weight.text = _fmt(_toDisplay(it, prev.weightKg));
                              r.weightTouched = true;
                            }
                            r.reps.text = '${timed ? prev.seconds : prev.reps}';
                          }),
                  child: Text(
                    timed
                        ? 'Antes ${prev.seconds} s'
                        : prev.weightKg > 0
                            ? 'Antes ${_fmt(_toDisplay(it, prev.weightKg))}×${prev.reps}'
                            : 'Antes ${prev.reps} reps',
                    style: AppTheme.mono(size: 12, color: AppTheme.grey),
                  ),
                ),
            ]),
            const SizedBox(height: 12),
            if (!timed)
              _Stepper(
                label: 'PESO',
                value: _fmt(_weightValue(it, row)),
                unit: it.unit,
                enabled: !r.done,
                onMinus: () => _stepWeight(it, row, -_weightStep(it)),
                onPlus: () => _stepWeight(it, row, _weightStep(it)),
                onTapValue: () => _typeValue(it, row, weight: true),
              ),
            if (!timed) const SizedBox(height: 10),
            _Stepper(
              label: timed ? 'SEGUNDOS' : 'REPETICIONES',
              value: '${_repsValue(it, row)}',
              unit: timed ? 's' : 'reps',
              enabled: !r.done,
              onMinus: () => _stepReps(it, row, timed ? -5 : -1),
              onPlus: () => _stepReps(it, row, timed ? 5 : 1),
              onTapValue: () => _typeValue(it, row, weight: false),
            ),
            _buildTarget(it),
          ]),
        ),
        const SizedBox(height: 12),

        // Series del ejercicio: tocar para elegir
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < it.rows.length; i++)
            InkWell(
              onTap: () => setState(() => _focus[it] = i),
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: AppTheme.panel(
                  r: AppTheme.radiusSmall,
                  color: it.rows[i].done ? AppTheme.tertiary : AppTheme.surfaceAlt,
                  borderColor: i == row ? AppTheme.primary : (it.rows[i].done ? AppTheme.tertiary : AppTheme.border),
                ),
                child: it.rows[i].done
                    ? const Icon(Icons.check, size: 18, color: Colors.black)
                    : Text(
                        it.rows[i].type == SetType.normal ? '${i + 1}' : it.rows[i].type.letter,
                        style: AppTheme.mono(size: 13, weight: FontWeight.w700, color: i == row ? AppTheme.primary : AppTheme.grey),
                      ),
              ),
            ),
          Tooltip(
            message: 'Añadir serie',
            child: InkWell(
              onTap: () => _addSet(it),
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: AppTheme.panel(r: AppTheme.radiusSmall, color: Colors.transparent),
                child: const Icon(Icons.add, size: 18, color: AppTheme.grey),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 16),

        // Acción principal
        SizedBox(
          height: 60,
          child: allDone
              ? ElevatedButton.icon(
                  onPressed: _saving ? null : _finish,
                  icon: const Icon(Icons.flag),
                  label: const Text('Terminar entrenamiento'),
                )
              : exerciseDone
                  ? ElevatedButton.icon(
                      onPressed: _goToNextPending,
                      icon: const Icon(Icons.arrow_forward),
                      label: const Text('Siguiente ejercicio'),
                    )
                  : r.done
                      ? OutlinedButton(onPressed: () => _toggleDone(it, row), child: const Text('Desmarcar serie'))
                      : timed
                          // Por tiempo: cuenta atrás (marca la serie sola) o "Hecho" a mano.
                          ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () => _startHold(it, row),
                                  icon: const Icon(Icons.timer_outlined, size: 24),
                                  label: Text('Iniciar ${_repsValue(it, row)} s', style: AppTheme.titleLarge.copyWith(color: Colors.white)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(onPressed: () => _toggleDone(it, row), child: const Text('Hecho')),
                            ])
                          : ElevatedButton.icon(
                          onPressed: () => _toggleDone(it, row),
                          icon: const Icon(Icons.check, size: 26),
                          label: Text('Hecho', style: AppTheme.titleLarge.copyWith(color: Colors.white)),
                        ),
        ),
        if (_doneCount == 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Ajusta peso y repeticiones con − y +, y toca Hecho al terminar la serie. El descanso arranca solo.',
              style: AppTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 12),
        Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
          TextButton.icon(
            onPressed: () => _openNote(it),
            icon: const Icon(Icons.sticky_note_2_outlined, size: 18),
            label: const Text('Nota'),
          ),
          if (!timed)
            TextButton.icon(
              onPressed: () => showPlateCalculator(context, _toKg(it, _weightValue(it, row)), unit: it.unit),
              icon: const Icon(Icons.calculate_outlined, size: 18),
              label: const Text('Discos'),
            ),
          TextButton.icon(
            onPressed: _toggleView,
            icon: const Icon(Icons.view_list_outlined, size: 18),
            label: const Text('Ver todo'),
          ),
        ]),
      ],
    );
  }

  /// Próxima serie pendiente (para "Lo que viene" del descanso).
  (_ExState, int)? _nextUp() {
    if (_items.isEmpty) return null;
    for (var k = 0; k < _items.length; k++) {
      final it = _items[(_page + k) % _items.length];
      final row = it.rows.indexWhere((r) => !r.done);
      if (row >= 0) return (it, row);
    }
    return null;
  }

  Widget _buildRestOverlay() {
    final left = max(0, _restEnd!.difference(DateTime.now()).inMilliseconds);
    final secs = (left / 1000).ceil();
    final txt = '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}';
    final next = _nextUp();
    final nextImg = next == null ? '' : (context.read<GymProvider>().exerciseDetail(next.$1.ex.exerciseId)?.imageUrl ?? '');
    String nextLine() {
      if (next == null) return '';
      final (it, row) = next;
      final reps = _repsValue(it, row);
      if (it.ex.isTimed) return 'Serie ${row + 1} de ${it.rows.length} · $reps s';
      final w = _weightValue(it, row);
      return 'Serie ${row + 1} de ${it.rows.length} · ${w > 0 ? '${_fmt(w)} ${it.unit} × ' : ''}$reps reps';
    }

    return Container(
      color: AppTheme.background,
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        const Spacer(),
        Text('DESCANSO', style: AppTheme.labelLarge),
        const SizedBox(height: 20),
        SizedBox(
          width: 220,
          height: 220,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: _restTotal > 0 ? (left / 1000) / _restTotal : 0,
                strokeWidth: 8,
                backgroundColor: AppTheme.border,
                valueColor: const AlwaysStoppedAnimation(AppTheme.primary),
              ),
            ),
            Text(txt, style: AppTheme.counterLarge.copyWith(fontSize: 56)),
          ]),
        ),
        const SizedBox(height: 24),
        Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 8, children: [
          OutlinedButton(onPressed: () => _adjustRest(-15), child: const Text('−15 s')),
          ElevatedButton(onPressed: _skipRest, child: const Text('Saltar')),
          OutlinedButton(onPressed: () => _adjustRest(15), child: const Text('+15 s')),
        ]),
        const Spacer(),
        if (next != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: AppTheme.panel(),
            child: Row(children: [
              Container(
                width: 56,
                height: 56,
                clipBehavior: Clip.antiAlias,
                decoration: AppTheme.panel(color: Colors.white),
                child: nextImg.isEmpty
                    ? Container(color: AppTheme.surfaceAlt, child: const Icon(Icons.fitness_center, color: AppTheme.darkGrey))
                    : CachedNetworkImage(imageUrl: nextImg, fit: BoxFit.contain),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('LO QUE VIENE', style: AppTheme.labelLarge.copyWith(fontSize: 11, color: AppTheme.secondary)),
                  Text(next.$1.ex.exerciseName, style: AppTheme.titleMedium, overflow: TextOverflow.ellipsis),
                  Text(nextLine(), style: AppTheme.mono(size: 12, color: AppTheme.grey)),
                ]),
              ),
            ]),
          ),
        const SizedBox(height: 8),
        Text('Respira, toma agua y prepara el peso.', style: AppTheme.bodySmall),
      ]),
    );
  }

  Widget _buildRestBar() {
    final left = max(0, _restEnd!.difference(DateTime.now()).inMilliseconds);
    final secs = (left / 1000).ceil();
    final txt = '${(secs ~/ 60).toString().padLeft(2, '0')}:${(secs % 60).toString().padLeft(2, '0')}';
    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: AppTheme.surface,
          border: Border(top: BorderSide(color: AppTheme.border)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          LinearProgressIndicator(
            value: _restTotal > 0 ? (left / 1000) / _restTotal : 0,
            minHeight: 3,
            backgroundColor: AppTheme.border,
            valueColor: const AlwaysStoppedAnimation(AppTheme.primary),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('DESCANSO', style: AppTheme.labelLarge.copyWith(fontSize: 11)),
                  Text(txt, style: AppTheme.counterMedium.copyWith(color: AppTheme.primary)),
                  if (_restLabel.isNotEmpty)
                    Text('Luego: $_restLabel', style: AppTheme.bodySmall, overflow: TextOverflow.ellipsis),
                ]),
              ),
              TextButton(onPressed: () => _adjustRest(-15), child: const Text('−15 s')),
              TextButton(onPressed: () => _adjustRest(15), child: const Text('+15 s')),
              OutlinedButton(onPressed: _skipRest, child: const Text('Saltar')),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Número de serie o letra del tipo (C calentamiento, D drop, F fallo).
class _SetBadge extends StatelessWidget {
  final SetType type;
  final int number;
  final bool selected;
  const _SetBadge({required this.type, required this.number, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final color = switch (type) {
      SetType.normal => AppTheme.white,
      SetType.warmup => AppTheme.gold,
      SetType.drop => AppTheme.secondary,
      SetType.failure => AppTheme.error,
    };
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: AppTheme.panel(
        r: AppTheme.radiusSmall,
        color: selected ? color.withValues(alpha: 0.18) : AppTheme.surfaceAlt,
        borderColor: selected ? color : AppTheme.border,
      ),
      child: Text(type == SetType.normal ? '$number' : type.letter, style: AppTheme.mono(size: 13, weight: FontWeight.w700, color: color)),
    );
  }
}

/// Cifra grande con − y + a los lados; tocar la cifra la escribe a mano.
class _Stepper extends StatelessWidget {
  final String label, value, unit;
  final bool enabled;
  final VoidCallback onMinus, onPlus, onTapValue;
  const _Stepper({
    required this.label,
    required this.value,
    required this.unit,
    required this.enabled,
    required this.onMinus,
    required this.onPlus,
    required this.onTapValue,
  });

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, String tip, VoidCallback onTap) => SizedBox(
          width: 56,
          height: 56,
          child: Tooltip(
            message: tip,
            child: OutlinedButton(
              onPressed: enabled ? onTap : null,
              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
              child: Icon(icon, size: 26),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: AppTheme.labelLarge.copyWith(fontSize: 11)),
      const SizedBox(height: 4),
      Row(children: [
        btn(Icons.remove, 'Menos $label'.toLowerCase(), onMinus),
        Expanded(
          child: InkWell(
            onTap: enabled ? onTapValue : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: value, style: AppTheme.counterLarge),
                  TextSpan(text: ' $unit', style: AppTheme.mono(size: 14, color: AppTheme.grey)),
                ]),
                textAlign: TextAlign.center,
                maxLines: 1,
              ),
            ),
          ),
        ),
        btn(Icons.add, 'Más $label'.toLowerCase(), onPlus),
      ]),
    ]);
  }
}

class _Tag extends StatelessWidget {
  final String text;
  const _Tag(this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: AppTheme.panel(r: AppTheme.radiusSmall, color: AppTheme.surfaceAlt),
        child: Text(text, style: AppTheme.mono(size: 11, color: AppTheme.grey)),
      );
}
