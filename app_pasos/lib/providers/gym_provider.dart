import 'package:flutter/material.dart';
import '../models/exercise.dart';
import '../models/exercise_progress.dart';
import '../models/routine.dart';
import '../services/gym_service.dart';

class GymProvider extends ChangeNotifier {
  GymService? _service;

  List<Exercise> _exercises = [];
  bool _hasMore = true;
  bool _isLoading = false;
  int _offset = 0;

  List<Routine> _routines = [];
  int _streak = 0;
  bool _currentWeekChecked = false;
  String? _error;
  Map<String, double> _personalRecords = {};
  List<Map<String, dynamic>> _weightAchievements = [];
  double _maxKg = 0;
  Map<String, dynamic>? _currentQuote;
  final Map<String, ExerciseProgress> _progress = {};
  List<MapEntry<String, ProgressSuggestion>> _lastProgression = [];
  Map<String, dynamic>? _lastSummary;

  /// Resumen del último `logWorkout` (volumen, récords, sesión anterior).
  Map<String, dynamic>? get lastSummary => _lastSummary;
  int _lastXpGained = 0;
  int get lastXpGained => _lastXpGained;

  /// Estado de progresión por exerciseId.
  ExerciseProgress? progressFor(String exerciseId) => _progress[exerciseId];
  /// Sugerencias devueltas por el último `logWorkout` (exerciseId → sugerencia).
  List<MapEntry<String, ProgressSuggestion>> get lastProgression => _lastProgression;

  List<Exercise> get exercises => _exercises;
  List<Routine> get routines => _routines;
  int get streak => _streak;
  bool get currentWeekChecked => _currentWeekChecked;
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;
  String? get error => _error;
  Map<String, double> get personalRecords => _personalRecords;
  List<Map<String, dynamic>> get weightAchievements => _weightAchievements;
  double get maxKg => _maxKg;
  Map<String, dynamic>? get currentQuote => _currentQuote;

  double getPrForExercise(String exerciseId) => _personalRecords[exerciseId] ?? 0;

  final Map<String, Exercise> _exerciseDetails = {};

  /// Ficha del ejercicio (imagen, descripción): de la librería cargada o de
  /// [loadExerciseDetails]. La librería va paginada y puede no tenerlo.
  Exercise? exerciseDetail(String id) {
    final cached = _exerciseDetails[id];
    if (cached != null) return cached;
    for (final e in _exercises) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// Pide las fichas que falten (en paralelo, errores silenciosos).
  Future<void> loadExerciseDetails(List<String> ids) async {
    if (_service == null) return;
    final missing = ids.where((id) => id.isNotEmpty && exerciseDetail(id) == null).toSet();
    if (missing.isEmpty) return;
    await Future.wait(missing.map((id) async {
      try {
        final data = await _service!.getExercise(id);
        final ex = data['exercise'];
        if (ex is Map<String, dynamic>) _exerciseDetails[id] = Exercise.fromJson(ex);
      } catch (_) {}
    }));
    notifyListeners();
  }

  void setToken(String token) {
    _service = GymService(token);
  }

  Future<void> loadExercises({String? category, String? search, int limit = 20, bool reset = false}) async {
    if (_service == null) return;
    if (_isLoading) return;
    if (!reset && !_hasMore) return;

    if (reset) {
      _exercises = [];
      _offset = 0;
      _hasMore = true;
    }

    _isLoading = true;
    notifyListeners();

    try {
      final data = await _service!.getExercises(category: category, search: search, limit: limit, offset: _offset);
      final list = (data['exercises'] as List)
          .map((e) => Exercise.fromJson(e))
          .toList();
      final existingIds = _exercises.map((e) => e.id).toSet();
      _exercises.addAll(list.where((e) => !existingIds.contains(e.id)));
      _hasMore = list.length >= limit;
      _offset = _exercises.length;
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      if (_exercises.isEmpty) {
        await Future.delayed(const Duration(seconds: 3));
        try {
          final data = await _service!.getExercises(category: category, search: search, limit: limit, offset: _offset);
          final list = (data['exercises'] as List)
              .map((e) => Exercise.fromJson(e))
              .toList();
          final existingIds = _exercises.map((e) => e.id).toSet();
          _exercises.addAll(list.where((e) => !existingIds.contains(e.id)));
          _hasMore = list.length >= limit;
          _offset = _exercises.length;
          _isLoading = false;
          notifyListeners();
          return;
        } catch (_) {}
      }
      _error = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadRoutines({bool? isWarmup}) async {
    if (_service == null) return;
    _isLoading = true;
    notifyListeners();

    try {
      final data = await _service!.getRoutines(isWarmup: isWarmup);
      _routines = (data['routines'] as List)
          .map((r) => Routine.fromJson(r))
          .toList();
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> createRoutine(Map<String, dynamic> body) async {
    if (_service == null) return false;
    try {
      await _service!.createRoutine(body);
      await loadRoutines();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateRoutine(String id, Map<String, dynamic> body) async {
    if (_service == null) return false;
    try {
      await _service!.updateRoutine(id, body);
      await loadRoutines();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteRoutine(String id) async {
    if (_service == null) return false;
    try {
      await _service!.deleteRoutine(id);
      await loadRoutines();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> loadStreak() async {
    if (_service == null) return;
    try {
      final data = await _service!.getStreak();
      _streak = data['streak'] as int? ?? 0;
      _currentWeekChecked = data['currentWeekChecked'] as bool? ?? false;
      notifyListeners();
    } catch (_) {}
  }

  /// Carga el estado de progresión de carga de los ejercicios indicados.
  Future<void> loadProgress(List<String> exerciseIds) async {
    if (_service == null || exerciseIds.isEmpty) return;
    try {
      final data = await _service!.getProgress(exerciseIds);
      for (final p in (data['progress'] as List? ?? [])) {
        final progress = ExerciseProgress.fromJson(p as Map<String, dynamic>);
        if (progress.exerciseId.isNotEmpty) _progress[progress.exerciseId] = progress;
      }
      notifyListeners();
    } catch (_) {}
  }

  /// Ajuste manual: peso base, unidad o nota de carga. Devuelve null si falla.
  Future<ExerciseProgress?> updateProgress(String exerciseId, Map<String, dynamic> body) async {
    if (_service == null) return null;
    try {
      final data = await _service!.updateProgress(exerciseId, body);
      final progress = ExerciseProgress.fromJson(data['progress'] as Map<String, dynamic>);
      _progress[exerciseId] = progress;
      notifyListeners();
      return progress;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return null;
    }
  }

  Future<bool> logWorkout(Map<String, dynamic> body) async {
    if (_service == null) return false;
    _lastProgression = [];
    _lastSummary = null;
    try {
      final data = await _service!.logWorkout(body);
      _lastSummary = data['summary'] as Map<String, dynamic>?;
      _lastXpGained = (data['xpGained'] as num?)?.toInt() ?? 0;
      _lastProgression = (data['progression'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .map((p) => MapEntry(p['exerciseId']?.toString() ?? '', ProgressSuggestion.fromJson(p)))
          .where((e) => e.key.isNotEmpty)
          .toList();
      // Todos los ejercicios del workout: "Anterior" se actualiza aunque no haya sugerencia.
      final ids = {
        ..._lastProgression.map((e) => e.key),
        ...((body['exercises'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map((e) => e['exerciseId']?.toString() ?? '')
            .where((id) => id.isNotEmpty),
      }.toList();
      if (ids.isNotEmpty) await loadProgress(ids);
      await loadStreak();
      await loadPersonalRecords();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> loadPersonalRecords() async {
    if (_service == null) return;
    try {
      final data = await _service!.getPersonalRecords();
      final records = data['records'] as List? ?? [];
      _personalRecords = {};
      for (final r in records) {
        final exId = r['exercise']?.toString() ?? '';
        final w = (r['maxWeightKg'] as num?)?.toDouble() ?? 0;
        if (exId.isNotEmpty) _personalRecords[exId] = w;
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> loadWeightAchievements() async {
    if (_service == null) return;
    try {
      final data = await _service!.getWeightAchievements();
      _weightAchievements = (data['achievements'] as List? ?? [])
          .map((a) => a as Map<String, dynamic>)
          .toList();
      _maxKg = (data['maxKg'] as num?)?.toDouble() ?? 0;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setPersonalRecord(String exerciseId, double weightKg, {String exerciseName = ''}) async {
    if (_service == null) return;
    try {
      await _service!.setPersonalRecord(exerciseId, weightKg, exerciseName: exerciseName);
      _personalRecords[exerciseId] = weightKg;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> loadQuote() async {
    if (_service == null) return;
    try {
      final data = await _service!.getQuote(_streak);
      _currentQuote = data['quote'] as Map<String, dynamic>?;
      notifyListeners();
    } catch (_) {}
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
