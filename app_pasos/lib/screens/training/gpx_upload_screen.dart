import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/training.dart';
import '../../providers/training_provider.dart';
import '../../services/run_features_api.dart';
import '../../utils/gpx_picker.dart';
import '../../utils/run_workout_format.dart';
import '../run_features/rf_common.dart';
import 'training_session_screen.dart';

/// Sube un .gpx, un .fit o el .zip de Garmin Connect (reloj, Strava, Garmin,
/// Coros, Komoot…) a Entrenamiento: el
/// servidor calcula distancia, ritmo, parciales por km, mejores marcas, FC y
/// desnivel, y lo suma al plan de maratón si hay uno activo.
class GpxUploadScreen extends StatefulWidget {
  /// Rutina de correr a la que se liga la sesión (opcional).
  final String? runWorkoutId;

  /// Deporte preseleccionado (null = el que diga el archivo).
  final String? sport;
  const GpxUploadScreen({super.key, this.runWorkoutId, this.sport});

  @override
  State<GpxUploadScreen> createState() => _GpxUploadScreenState();
}

class _GpxUploadScreenState extends State<GpxUploadScreen> {
  ActivityFile? _file;
  final _title = TextEditingController();
  final _notes = TextEditingController();
  late String? _sport = widget.sport; // null = el que diga el archivo
  String? _workoutId;
  List<Map<String, dynamic>> _workouts = [];
  int? _rpe;
  int? _feeling;
  bool _busy = false;
  Map<String, dynamic>? _result;

  @override
  void initState() {
    super.initState();
    _workoutId = widget.runWorkoutId;
    _loadWorkouts();
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadWorkouts() async {
    try {
      final r = await RunFeaturesApi.instance.get('/run-workouts');
      if (mounted) setState(() => _workouts = (r['workouts'] as List? ?? []).cast<Map<String, dynamic>>());
    } catch (_) {/* el selector de rutina es opcional */}
  }

  Future<void> _pick() async {
    final f = await pickActivityFile(context);
    if (f == null || !mounted) return;
    setState(() {
      _file = f;
      _result = null;
    });
  }

  Future<void> _upload() async {
    final f = _file;
    if (f == null) return;
    setState(() => _busy = true);
    try {
      final r = await RunFeaturesApi.instance.post('/training/sessions/gpx', {
        if (f.gpx != null) 'gpx': f.gpx,
        if (f.fitBase64 != null) 'fit': f.fitBase64,
        if (_sport != null) 'sport': _sport,
        if (_title.text.trim().isNotEmpty) 'title': _title.text.trim(),
        if (_workoutId != null) 'runWorkoutId': _workoutId,
        if (_rpe != null) 'rpe': _rpe,
        if (_feeling != null) 'feeling': _feeling,
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        'tzOffsetMin': RunFeaturesApi.tzOffsetMin,
      });
      if (!mounted) return;
      setState(() => _result = r);
      context.read<TrainingProvider>().load();
    } on RfApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'GPX_DUPLICATE' && e.data['sessionId'] != null) {
        final id = e.data['sessionId'].toString();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('Esa actividad ya estaba subida'),
          action: SnackBarAction(label: 'Ver', onPressed: () => _openSession(id)),
        ));
      } else {
        rfSnack(context, e.message);
      }
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openSession(String id) {
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => TrainingSessionScreen(sessionId: id)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Subir actividad'),
        backgroundColor: AppTheme.surface,
        foregroundColor: AppTheme.white,
        elevation: 0,
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_result != null) _resultCard(_result!) else ..._form(),
      ]),
    );
  }

  List<Widget> _form() {
    final f = _file;
    return [
      RfCard(
        onTap: _busy ? null : _pick,
        child: Row(children: [
          Icon(f == null ? Icons.upload_file : Icons.check_circle, color: f == null ? AppTheme.primary : AppTheme.tertiary, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f == null ? 'Elegir archivo .gpx o .fit' : '${f.baseName}.${f.ext}', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Text(
                f == null
                    ? 'Garmin Connect (web): actividad → ⚙ → Exportar original. También .fit o .gpx de Coros, Strava o Komoot'
                    : '${(f.bytes / 1024).toStringAsFixed(0)} KB · toca para cambiar',
                style: TextStyle(fontSize: 12, color: AppTheme.white.withValues(alpha: 0.6)),
              ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String?>(
        initialValue: _sport,
        decoration: const InputDecoration(labelText: 'Deporte'),
        items: [
          const DropdownMenuItem(value: null, child: Text('El del archivo')),
          for (final e in sportLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => setState(() => _sport = v),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String?>(
        initialValue: _workoutIdIfKnown(),
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Rutina de correr (opcional)'),
        items: [
          const DropdownMenuItem(value: null, child: Text('Ninguna')),
          for (final w in _workouts)
            DropdownMenuItem(
              value: w['_id'].toString(),
              child: Text('${w['name']} · ${runWorkoutTypes[w['type']] ?? ''}', overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() => _workoutId = v),
      ),
      const SizedBox(height: 12),
      TextField(controller: _title, decoration: const InputDecoration(labelText: 'Título (opcional)')),
      const SizedBox(height: 16),
      Text('Esfuerzo percibido (RPE)${_rpe == null ? '' : ': $_rpe/10'}'),
      Slider(
        value: (_rpe ?? 5).toDouble(),
        min: 1,
        max: 10,
        divisions: 9,
        label: '${_rpe ?? 5}',
        onChanged: (v) => setState(() => _rpe = v.round()),
      ),
      const Text('¿Cómo te sentiste?'),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final (i, e) in const ['😫', '😕', '😐', '🙂', '🤩'].indexed)
          ChoiceChip(
            label: Text(e, style: const TextStyle(fontSize: 20)),
            selected: _feeling == i + 1,
            onSelected: (s) => setState(() => _feeling = s ? i + 1 : null),
          ),
      ]),
      const SizedBox(height: 12),
      TextField(controller: _notes, maxLines: 3, decoration: const InputDecoration(labelText: 'Notas (opcional)')),
      const SizedBox(height: 20),
      FilledButton.icon(
        onPressed: f == null || _busy ? null : _upload,
        icon: _busy
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.analytics_outlined),
        label: const Text('Subir y analizar'),
      ),
    ];
  }

  /// Evita el assert del Dropdown si la rutina aún no cargó.
  String? _workoutIdIfKnown() => _workouts.any((w) => w['_id'].toString() == _workoutId) ? _workoutId : null;

  Widget _resultCard(Map<String, dynamic> r) {
    final s = r['session'] as Map<String, dynamic>;
    final stats = (r['stats'] as Map?)?.cast<String, dynamic>() ?? {};
    final plan = (r['plan'] as Map?)?.cast<String, dynamic>() ?? {};
    final km = ((s['distance'] as num?) ?? 0) / 1000;
    final moving = (s['movingTime'] as num?) ?? 0;
    final pace = km > 0 ? moving / 60 / km : null;
    final paused = (stats['pausedSec'] as num?) ?? 0;

    Widget stat(String label, String value) => Expanded(
          child: Column(children: [
            Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            Text(label, style: TextStyle(fontSize: 12, color: AppTheme.white.withValues(alpha: 0.6))),
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      RfCard(
        color: AppTheme.primary.withValues(alpha: 0.25),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.check_circle, color: AppTheme.tertiary),
            const SizedBox(width: 8),
            Expanded(child: Text(s['title']?.toString() ?? 'Sesión', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
          ]),
          Text(fmtDayTime(s['startDate']), style: TextStyle(color: AppTheme.white.withValues(alpha: 0.6))),
          const SizedBox(height: 16),
          Row(children: [
            stat('distancia', fmtKm(km, decimals: 2)),
            stat('tiempo', fmtSec(moving)),
            stat('ritmo', '${fmtPaceMinKm(pace)}/km'),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            stat('desnivel +', '${(s['elevationGain'] as num?)?.round() ?? 0} m'),
            stat('FC media', s['averageHeartRate'] == null ? '—' : '${(s['averageHeartRate'] as num).round()}'),
            stat('tipo', sessionTypeLabels[s['sessionType']] ?? '—'),
          ]),
          if (paused >= 30) ...[
            const SizedBox(height: 12),
            Text('Pausas descontadas: ${fmtSec(paused)}', style: TextStyle(fontSize: 12, color: AppTheme.white.withValues(alpha: 0.6))),
          ],
          if (plan['added'] == true) ...[
            const SizedBox(height: 8),
            Text(
              plan['marked'] == true ? '✅ Sumado a tu plan y marcada la sesión del día' : '📒 Sumado a la bitácora de tu plan',
              style: const TextStyle(color: AppTheme.tertiary),
            ),
          ],
        ]),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: () => _openSession(s['_id'].toString()),
        icon: const Icon(Icons.insights),
        label: const Text('Ver análisis completo (parciales, zonas, marcas)'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => setState(() {
          _file = null;
          _result = null;
          _title.clear();
          _notes.clear();
          _rpe = null;
          _feeling = null;
        }),
        icon: const Icon(Icons.add),
        label: const Text('Subir otro'),
      ),
    ]);
  }
}
