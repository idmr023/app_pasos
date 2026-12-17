import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/api.dart';
import '../../config/theme.dart';
import '../../models/exercise.dart';
import '../../providers/gym_provider.dart';
import '../../services/run_features_api.dart';
import '../import/smart_import_screen.dart';
import '../run_features/rf_common.dart';

/// URL de imagen del backend: las locales vienen como `/api/gym/exercise-image/…`.
String resolveApiUrl(String url) {
  if (url.isEmpty || !url.startsWith('/')) return url;
  final base = ApiConfig.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
  return '$base$url';
}

/// Comparte un CSV como archivo (Excel/Sheets/WhatsApp/Drive…).
Future<void> shareCsv(String csv, String filename) async {
  final bytes = utf8.encode(csv);
  await Share.shareXFiles(
    [XFile.fromData(bytes, mimeType: 'text/csv', name: filename)],
    fileNameOverrides: [filename],
    subject: filename,
  );
}

/// Menú de rutinas en CSV: importar, exportar todas y descargar la plantilla.
Future<void> showRoutineCsvMenu(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(4))),
    builder: (sheet) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 8),
        ListTile(
          leading: const Icon(Icons.auto_awesome, color: AppTheme.primary),
          title: const Text('Importar con tu IA'),
          subtitle: const Text('Gym, plan de carrera y series en un solo pegado. Copias un prompt y pegas la respuesta.'),
          onTap: () {
            Navigator.pop(sheet);
            Navigator.push(context, MaterialPageRoute(builder: (_) => const SmartImportScreen()));
          },
        ),
        ListTile(
          leading: const Icon(Icons.upload_file, color: AppTheme.secondary),
          title: const Text('Importar archivo .csv'),
          subtitle: const Text('De Excel o Google Sheets. Buscamos la imagen de cada ejercicio.'),
          onTap: () {
            Navigator.pop(sheet);
            Navigator.push(context, MaterialPageRoute(builder: (_) => const RoutineImportScreen()));
          },
        ),
        ListTile(
          leading: const Icon(Icons.ios_share, color: AppTheme.secondary),
          title: const Text('Exportar mis rutinas'),
          subtitle: const Text('Un .csv con series, repeticiones y tu peso actual'),
          onTap: () {
            Navigator.pop(sheet);
            exportRoutinesCsv(context);
          },
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined, color: AppTheme.tertiary),
          title: const Text('Descargar plantilla'),
          subtitle: const Text('Llénala en Excel o Google Sheets y súbela'),
          onTap: () {
            Navigator.pop(sheet);
            _shareTemplate(context);
          },
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
}

/// Exporta todas las rutinas (o las de [ids]) y abre el menú de compartir.
Future<void> exportRoutinesCsv(BuildContext context, {List<String>? ids}) async {
  try {
    final r = await RunFeaturesApi.instance.get('/gym/routines/export', {if (ids != null && ids.isNotEmpty) 'ids': ids.join(',')});
    await shareCsv(r['csv'] as String, r['filename'] as String? ?? 'rutinas.csv');
  } catch (e) {
    if (context.mounted) rfSnack(context, rfError(e));
  }
}

Future<void> _shareTemplate(BuildContext context) async {
  try {
    final r = await RunFeaturesApi.instance.get('/gym/routines/template');
    await shareCsv(r['csv'] as String, r['filename'] as String? ?? 'plantilla_rutinas.csv');
  } catch (e) {
    if (context.mounted) rfSnack(context, rfError(e));
  }
}

/// Importa rutinas desde un .csv o texto pegado: previsualiza qué ejercicio del
/// catálogo (con imagen) corresponde a cada fila y deja cambiarlo u omitirlo.
class RoutineImportScreen extends StatefulWidget {
  /// Texto ya listo (p. ej. la parte de gimnasio de la importación con IA):
  /// abre directamente la revisión de ejercicios.
  final String? initialText;
  const RoutineImportScreen({super.key, this.initialText});

  @override
  State<RoutineImportScreen> createState() => _RoutineImportScreenState();
}

class _RoutineImportScreenState extends State<RoutineImportScreen> {
  final _text = TextEditingController();
  final _name = TextEditingController();
  String _unit = 'kg';
  String? _fileName;
  bool _busy = false;
  Map<String, dynamic>? _preview;

  /// "ri:row" → {exerciseId, exerciseName, imageUrl} | {skip: true}
  final Map<String, Map<String, dynamic>> _choices = {};
  bool _showFormat = false;

  @override
  void initState() {
    super.initState();
    final t = widget.initialText;
    if (t != null && t.trim().isNotEmpty) {
      _text.text = t;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadPreview(resetChoices: true));
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    try {
      final res = await FilePicker.pickFiles(type: FileType.any, withData: true);
      final f = res?.files.firstOrNull;
      if (f == null) return;
      final bytes = f.bytes;
      if (bytes == null) return _fail('No se pudo leer el archivo');
      if (bytes.length > 200 * 1024) return _fail('El archivo es demasiado grande (máx. 200 KB)');
      if (RegExp(r'\.xlsx?$', caseSensitive: false).hasMatch(f.name)) {
        return _fail('Guarda la hoja como .csv (Archivo → Descargar → CSV) y súbela de nuevo');
      }
      var text = utf8.decode(bytes, allowMalformed: true);
      // Excel en Windows guarda en Latin-1: si hay caracteres inválidos, reintenta.
      if (text.contains('�')) text = latin1.decode(bytes);
      setState(() {
        _fileName = f.name;
        _text.text = text;
        if (_name.text.isEmpty) _name.text = f.name.replaceAll(RegExp(r'\.(csv|txt|tsv)$', caseSensitive: false), '');
      });
      await _loadPreview(resetChoices: true);
    } catch (e) {
      _fail('No se pudo abrir el archivo: $e');
    }
  }

  void _fail(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: AppTheme.error));
  }

  Map<String, dynamic> _body({required bool preview}) => {
        'text': _text.text,
        'defaultName': _name.text.trim(),
        'defaultUnit': _unit,
        'preview': preview,
        'choices': _choices,
      };

  Future<void> _loadPreview({bool resetChoices = false}) async {
    if (_text.text.trim().isEmpty) return _fail('Elige un archivo o pega tu rutina');
    if (resetChoices) _choices.clear();
    setState(() => _busy = true);
    try {
      final r = await RunFeaturesApi.instance.post('/gym/routines/import', _body(preview: true));
      if (mounted) setState(() => _preview = r);
    } catch (e) {
      _fail(rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final r = await RunFeaturesApi.instance.post('/gym/routines/import', _body(preview: false));
      if (!mounted) return;
      final created = (r['created'] as List? ?? []).cast<Map<String, dynamic>>();
      await context.read<GymProvider>().loadRoutines();
      if (!mounted) return;
      final names = created.map((c) => c['name']).join(', ');
      final w = r['weights'] ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Rutina${created.length == 1 ? '' : 's'} lista${created.length == 1 ? '' : 's'}: $names'
            '${w is num && w > 0 ? ' · $w pesos guardados' : ''}'),
      ));
      Navigator.pop(context, true);
    } catch (e) {
      _fail(rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeExercise(String key, Map<String, dynamic> row) async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(4))),
      builder: (_) => _ExercisePicker(
        query: row['input']?.toString() ?? '',
        suggestions: (row['suggestions'] as List? ?? []).cast<Map<String, dynamic>>(),
      ),
    );
    if (picked == null) return;
    _choices[key] = picked;
    await _loadPreview();
  }

  void _toggleSkip(String key, bool skip) {
    if (skip) {
      _choices[key] = {'skip': true};
    } else {
      _choices.remove(key);
    }
    _loadPreview();
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final routines = (preview?['routines'] as List? ?? []).cast<Map<String, dynamic>>();
    final included = routines.fold<int>(0, (a, r) => a + (r['rows'] as List).where((x) => x['skip'] != true).length);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Importar rutina'),
        backgroundColor: AppTheme.surface,
        foregroundColor: AppTheme.white,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Descargar plantilla',
            icon: const Icon(Icons.description_outlined),
            onPressed: () => _shareTemplate(context),
          ),
        ],
      ),
      bottomNavigationBar: preview == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _busy || included == 0 ? null : _save,
                  icon: const Icon(Icons.check),
                  label: Text('Guardar ${routines.length == 1 ? 'rutina' : '${routines.length} rutinas'} ($included ejercicios)'),
                ),
              ),
            ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          RfCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(child: Text('Sube tu .csv o pega tu rutina', style: TextStyle(fontWeight: FontWeight.bold))),
                TextButton(
                  onPressed: () => setState(() => _showFormat = !_showFormat),
                  child: Text(_showFormat ? 'Ocultar formato' : 'Ver formato'),
                ),
              ]),
              if (_showFormat)
                Text(
                  'Una fila por ejercicio: Nombre · Repeticiones · Peso actual (también Series, Descanso y Notas). '
                  'Sirve .csv de Excel/Sheets o texto pegado como «Sentadilla - 4x8 - 60 kg». '
                  'Separa rutinas con una columna «Rutina» o con líneas «# Pierna».',
                  style: TextStyle(color: AppTheme.white.withValues(alpha: 0.7), fontSize: 13),
                )
              else
                InkWell(
                  onTap: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const SmartImportScreen())),
                  child: Text(
                    '¿Tu rutina está en una foto, PDF o en otro formato? Usa la importación con tu IA →',
                    style: TextStyle(color: AppTheme.primary.withValues(alpha: 0.9), fontSize: 13),
                  ),
                ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _pickFile,
                    icon: const Icon(Icons.upload_file),
                    label: Text(_fileName ?? 'Elegir .csv', overflow: TextOverflow.ellipsis),
                  ),
                ),
                const SizedBox(width: 12),
                SegmentedButton<String>(
                  segments: const [ButtonSegment(value: 'kg', label: Text('kg')), ButtonSegment(value: 'lb', label: Text('lb'))],
                  selected: {_unit},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _unit = s.first),
                ),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nombre de la rutina (si el archivo no lo trae)', isDense: true),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                minLines: 4,
                maxLines: 10,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(
                  hintText: 'O pega aquí tu rutina (de Excel, Sheets o texto)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _loadPreview(resetChoices: true),
                  icon: _busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.image_search),
                  label: const Text('Buscar ejercicios e imágenes'),
                ),
              ),
            ]),
          ),
          if (preview != null) ...[
            const SizedBox(height: 16),
            Text(
              '${preview['matched']} de ${preview['total']} ejercicios encontrados en el catálogo',
              style: TextStyle(color: AppTheme.white.withValues(alpha: 0.7)),
            ),
            if ((preview['skipped'] as List? ?? []).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${(preview['skipped'] as List).length} líneas ignoradas (sin nombre de ejercicio)',
                  style: const TextStyle(color: AppTheme.gold, fontSize: 12),
                ),
              ),
            for (var ri = 0; ri < routines.length; ri++) _routineCard(ri, routines[ri]),
          ],
        ],
      ),
    );
  }

  Widget _routineCard(int ri, Map<String, dynamic> r) {
    final rows = (r['rows'] as List).cast<Map<String, dynamic>>();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: RfCard(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Row(children: [
              const Icon(Icons.fitness_center, size: 18, color: AppTheme.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(r['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
              Text('${rows.length}', style: TextStyle(color: AppTheme.white.withValues(alpha: 0.5))),
            ]),
          ),
          if (r['exists'] == true)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text('Ya tienes una rutina con ese nombre: se guardará como «(2)».', style: TextStyle(color: AppTheme.gold, fontSize: 12)),
            ),
          for (var i = 0; i < rows.length; i++) _rowTile('$ri:$i', rows[i]),
        ]),
      ),
    );
  }

  Widget _rowTile(String key, Map<String, dynamic> row) {
    final ex = row['exercise'] as Map<String, dynamic>?;
    final skip = row['skip'] == true;
    final conf = row['confidence']?.toString() ?? 'none';
    final img = resolveApiUrl(ex?['imageUrl']?.toString() ?? '');
    final reps = row['reps']?.toString() ?? '';
    final weight = row['weightKg'];
    final note = row['loadNote']?.toString() ?? '';
    final detail = [
      '${row['sets'] ?? 3} × ${reps.isEmpty ? '?' : reps}',
      if (weight is num && weight > 0) '${_fmtKg(weight)} kg${note.isNotEmpty ? ' $note' : ''}',
      if (weight is num && weight == 0 && note.isNotEmpty) note,
    ].join(' · ');
    final input = row['input']?.toString() ?? '';
    final shown = ex?['name']?.toString() ?? input;

    return Opacity(
      opacity: skip ? 0.4 : 1,
      child: ListTile(
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            width: 52,
            height: 52,
            child: img.isEmpty
                ? Container(color: AppTheme.white.withValues(alpha: 0.06), child: const Icon(Icons.fitness_center, size: 22))
                : CachedNetworkImage(
                    imageUrl: img,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => const Icon(Icons.broken_image_outlined),
                  ),
          ),
        ),
        title: Text(shown, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (shown.toLowerCase() != input.toLowerCase())
            Text('«$input»', style: TextStyle(fontSize: 12, color: AppTheme.white.withValues(alpha: 0.5))),
          Text(detail, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          _ConfidenceChip(skip ? 'skip' : conf),
        ]),
        isThreeLine: true,
        trailing: PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'change') _changeExercise(key, row);
            if (v == 'skip') _toggleSkip(key, true);
            if (v == 'include') _toggleSkip(key, false);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'change', child: Text('Cambiar ejercicio')),
            skip
                ? const PopupMenuItem(value: 'include', child: Text('Incluir'))
                : const PopupMenuItem(value: 'skip', child: Text('Omitir')),
          ],
        ),
        onTap: skip ? null : () => _changeExercise(key, row),
      ),
    );
  }

  static String _fmtKg(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}

class _ConfidenceChip extends StatelessWidget {
  final String confidence;
  const _ConfidenceChip(this.confidence);

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (confidence) {
      'high' => ('Encontrado', AppTheme.tertiary),
      'chosen' => ('Elegido por ti', AppTheme.secondary),
      'low' => ('¿Es este? Toca para cambiar', AppTheme.gold),
      'skip' => ('Omitido', AppTheme.grey),
      'custom' => ('Con tu nombre, sin imagen', AppTheme.grey),
      _ => ('No encontrado: se guarda con tu nombre', AppTheme.grey),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(4)),
      child: Text(label, style: TextStyle(fontSize: 11, color: color)),
    );
  }
}

/// Elegir el ejercicio del catálogo: sugerencias del servidor + búsqueda.
class _ExercisePicker extends StatefulWidget {
  final String query;
  final List<Map<String, dynamic>> suggestions;
  const _ExercisePicker({required this.query, required this.suggestions});

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  late final _search = TextEditingController();
  List<Exercise>? _results;
  bool _loading = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final q = _search.text.trim();
    if (q.length < 2) return;
    setState(() => _loading = true);
    try {
      final r = await RunFeaturesApi.instance.get('/gym/exercises', {'search': q, 'limit': '20', 'excludeWarmup': 'true'});
      _results = (r['exercises'] as List? ?? []).map((e) => Exercise.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _tile({required String id, required String name, required String imageUrl}) {
    final img = resolveApiUrl(imageUrl);
    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          width: 44,
          height: 44,
          child: img.isEmpty
              ? const Icon(Icons.fitness_center)
              : CachedNetworkImage(imageUrl: img, fit: BoxFit.cover, errorWidget: (_, __, ___) => const Icon(Icons.broken_image_outlined)),
        ),
      ),
      title: Text(name),
      onTap: () => Navigator.pop(context, {'exerciseId': id, 'exerciseName': name, 'imageUrl': imageUrl}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (_, controller) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ListView(controller: controller, padding: const EdgeInsets.symmetric(vertical: 12), children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('¿Qué ejercicio es «${widget.query}»?', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _run(),
              decoration: InputDecoration(
                hintText: 'Buscar en el catálogo (ej. «curl martillo»)',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(tooltip: 'Buscar', icon: const Icon(Icons.arrow_forward), onPressed: _run),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (results != null) ...[
            if (results.isEmpty) const ListTile(title: Text('Sin resultados')),
            for (final e in results) _tile(id: e.id, name: e.displayName, imageUrl: e.imageUrl),
          ] else ...[
            if (widget.suggestions.isNotEmpty)
              const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 4), child: Text('Sugerencias', style: TextStyle(color: AppTheme.secondary))),
            for (final s in widget.suggestions)
              _tile(id: s['id'].toString(), name: s['name'].toString(), imageUrl: s['imageUrl']?.toString() ?? ''),
          ],
          const Divider(),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: Text('Dejar «${widget.query}» sin imagen'),
            onTap: () => Navigator.pop(context, {'custom': true}),
          ),
        ]),
      ),
    );
  }
}
