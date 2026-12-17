import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../run_features/rf_common.dart';
import 'body_widgets.dart';

/// Peso y medidas (Sprint 8, fase 5a): registro por día, tendencia (media
/// móvil, no el pesaje suelto), objetivo con fecha estimada y permiso para
/// que los coaches de tus grupos lo vean. Backend: /api/body. Ver docs/BODY.md.
class BodyScreen extends StatefulWidget {
  const BodyScreen({super.key});

  @override
  State<BodyScreen> createState() => _BodyScreenState();
}

const _ranges = {30: '1 mes', 90: '3 meses', 180: '6 meses', 365: '1 año'};

const _measureFields = {
  'waistCm': 'Cintura',
  'hipCm': 'Cadera',
  'chestCm': 'Pecho',
  'armCm': 'Brazo',
  'thighCm': 'Muslo',
};

String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class _BodyScreenState extends State<BodyScreen> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();
  final _api = RunFeaturesApi.instance;
  int _days = 90;

  String get _tz => '${RunFeaturesApi.tzOffsetMin}';

  Future<Map<String, dynamic>> _load() => _api.get('/body', {'days': '$_days', 'tz': _tz});

  Future<void> _act(Future<Object?> Function() f, [String? done]) async {
    try {
      await f();
      if (done != null && mounted) rfSnack(context, done);
      await _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  // ── Registrar / editar un día ────────────────────────────────────────────
  Future<void> _edit([Map? entry]) async {
    var date = entry == null ? DateTime.now() : DateTime.parse(entry['date'].toString());
    String init(String k) => entry?[k] == null ? '' : fmtKg(entry![k] as num);
    final weight = TextEditingController(text: init('weightKg'));
    final fat = TextEditingController(text: init('bodyFatPct'));
    final measures = {for (final k in _measureFields.keys) k: TextEditingController(text: init(k))};
    final note = TextEditingController(text: entry?['note']?.toString() ?? '');
    var showMeasures = entry != null && _measureFields.keys.any((k) => entry[k] != null);

    Widget numField(TextEditingController c, String label, String suffix) => TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, suffixText: suffix),
        );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(entry == null ? 'Registrar' : 'Editar registro'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text('${weekdayShort[date.weekday - 1]} ${fmtDay(date)}'),
                  onPressed: entry != null
                      ? null
                      : () async {
                          final now = DateTime.now();
                          final p = await showDatePicker(
                            context: ctx,
                            initialDate: date,
                            firstDate: now.subtract(const Duration(days: 730)),
                            lastDate: now,
                          );
                          if (p != null) setD(() => date = p);
                        },
                ),
                const SizedBox(height: 8),
                numField(weight, 'Peso', 'kg'),
                Text(
                  'Pésate al levantarte, después del baño y antes de comer: así los días se comparan.',
                  style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                ),
                const SizedBox(height: 8),
                numField(fat, 'Grasa corporal (opcional)', '%'),
                if (!showMeasures)
                  TextButton.icon(
                    onPressed: () => setD(() => showMeasures = true),
                    icon: const Icon(Icons.straighten, size: 18),
                    label: const Text('Agregar medidas'),
                  )
                else
                  for (final e in _measureFields.entries) numField(measures[e.key]!, e.value, 'cm'),
                TextField(controller: note, maxLength: 140, decoration: const InputDecoration(labelText: 'Nota (opcional)')),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final body = <String, Object?>{
      'date': _iso(date),
      'weightKg': parseBodyNum(weight.text),
      'bodyFatPct': parseBodyNum(fat.text),
      for (final e in measures.entries) e.key: parseBodyNum(e.value.text),
      'note': note.text.trim(),
    };
    await _act(() => _api.post('/body/entries?tz=$_tz', body), 'Registro guardado');
  }

  Future<void> _entryMenu(Map e) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Editar'), onTap: () => Navigator.pop(ctx, 'edit')),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: AppTheme.error),
            title: const Text('Eliminar', style: TextStyle(color: AppTheme.error)),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ]),
      ),
    );
    if (action == 'edit') await _edit(e);
    if (action == 'delete') await _act(() => _api.delete('/body/entries/${e['date']}'), 'Registro eliminado');
  }

  // ── Objetivo y altura ────────────────────────────────────────────────────
  Future<void> _editGoal(Map profile) async {
    final goal = TextEditingController(text: profile['goalWeightKg'] == null ? '' : fmtKg(profile['goalWeightKg'] as num));
    DateTime? date = profile['goalDate'] == null ? null : DateTime.parse(profile['goalDate'].toString());
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Objetivo de peso'),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                controller: goal,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Peso objetivo', suffixText: 'kg'),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Text(date == null ? 'Sin fecha' : 'Para el ${fmtDay(date)} ${date!.year}', style: AppTheme.bodyMedium)),
                TextButton(
                  onPressed: () async {
                    final now = DateTime.now();
                    final p = await showDatePicker(
                      context: ctx,
                      initialDate: date ?? now.add(const Duration(days: 90)),
                      firstDate: now,
                      lastDate: now.add(const Duration(days: 730)),
                    );
                    if (p != null) setD(() => date = p);
                  },
                  child: Text(date == null ? 'Poner fecha' : 'Cambiar'),
                ),
                if (date != null) IconButton(tooltip: 'Quitar fecha', onPressed: () => setD(() => date = null), icon: const Icon(Icons.close, size: 18)),
              ]),
              Text(
                'Para un corredor, bajar hasta 0,5 kg por semana no cuesta rendimiento.',
                style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
              ),
            ]),
          ),
          actions: [
            if (profile['goalWeightKg'] != null)
              TextButton(onPressed: () => Navigator.pop(ctx, 'clear'), child: const Text('Quitar objetivo')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (result == 'clear') {
      await _act(() => _api.put('/body/profile?tz=$_tz', {'goalWeightKg': null}), 'Objetivo quitado');
    } else if (result == 'save') {
      final g = parseBodyNum(goal.text);
      if (g == null) {
        if (mounted) rfSnack(context, 'Escribe el peso objetivo');
        return;
      }
      await _act(
        () => _api.put('/body/profile?tz=$_tz', {'goalWeightKg': g, 'goalDate': date == null ? null : _iso(date!)}),
        'Objetivo guardado',
      );
    }
  }

  Future<void> _editHeight(num? current) async {
    final c = TextEditingController(text: current?.toStringAsFixed(0) ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Altura'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Altura', suffixText: 'cm', helperText: 'Para calcular el IMC'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true) return;
    await _act(() => _api.put('/body/profile?tz=$_tz', {'heightCm': parseBodyNum(c.text)}), 'Altura guardada');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Peso y medidas')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Registrar'),
      ),
      body: LoadBuilder<Map<String, dynamic>>(
        key: _key,
        load: _load,
        builder: (context, d, reload) {
          final summary = d['summary'] as Map;
          final profile = d['profile'] as Map;
          final entries = (d['entries'] as List).cast<Map>();
          final measures = (summary['measures'] as List? ?? const []).cast<Map>();
          final goal = summary['goal'] as Map?;
          return RefreshIndicator(
            onRefresh: reload,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  children: [
                    if (summary['count'] == 0 && entries.isEmpty)
                      const RfEmpty(
                        icon: Icons.monitor_weight_outlined,
                        title: 'Registra tu peso',
                        subtitle: 'Pésate 2–3 veces por semana a la misma hora. La tendencia filtra el agua y la sal del día: '
                            'mira esa línea, no el número suelto.',
                      )
                    else ...[
                      BodyStatsRow(summary: summary),
                      if (summary['warning'] != null) ...[
                        const SizedBox(height: 12),
                        RfCard(
                          color: AppTheme.gold.withValues(alpha: 0.12),
                          child: Text('⚠️ ${summary['warning']}', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SegmentedButton<int>(
                        segments: [for (final e in _ranges.entries) ButtonSegment(value: e.key, label: Text(e.value))],
                        selected: {_days},
                        showSelectedIcon: false,
                        onSelectionChanged: (s) {
                          setState(() => _days = s.first);
                          _key.currentState?.reload();
                        },
                      ),
                      const SizedBox(height: 12),
                      RfCard(child: BodyTrendChart(entries: entries, goalKg: profile['goalWeightKg'] as num?)),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Puntos: cada pesaje. Línea: tendencia (media móvil). Punteada: objetivo.',
                          style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey),
                        ),
                      ),
                    ],
                    const SectionLabel('Objetivo'),
                    if (goal != null)
                      BodyGoalCard(goal: goal, onEdit: () => _editGoal(profile))
                    else
                      NavRow(
                        icon: Icons.flag_outlined,
                        title: profile['goalWeightKg'] == null ? 'Ponte un objetivo' : 'Objetivo · ${fmtKg(profile['goalWeightKg'] as num)} kg',
                        subtitle: profile['goalWeightKg'] == null ? 'Peso y, si quieres, una fecha' : 'Registra tu peso para ver el avance',
                        onTap: () => _editGoal(profile),
                      ),
                    if (measures.isNotEmpty) ...[
                      const SectionLabel('Medidas'),
                      BodyMeasuresList(measures: measures),
                    ],
                    const SectionLabel('Ajustes'),
                    RowGroup(margin: EdgeInsets.zero, children: [
                      NavRow(
                        icon: Icons.height,
                        title: profile['heightCm'] == null ? 'Altura' : 'Altura · ${profile['heightCm']} cm',
                        subtitle: 'Para calcular el IMC',
                        onTap: () => _editHeight(profile['heightCm'] as num?),
                      ),
                      SwitchListTile(
                        value: profile['shareWithCoach'] == true,
                        title: const Text('Compartir con mis coaches'),
                        subtitle: Text(
                          'Los coaches de tus grupos de entrenamiento ven tu peso, la tendencia y tus medidas. Tus notas no.',
                          style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                        ),
                        onChanged: (v) => _act(
                          () => _api.put('/body/profile?tz=$_tz', {'shareWithCoach': v}),
                          v ? 'Tus coaches ya pueden verlo' : 'Dejaste de compartirlo',
                        ),
                      ),
                    ]),
                    if (entries.isNotEmpty) ...[
                      SectionLabel('Registros', trailing: Text('${entries.length}', style: AppTheme.mono(color: AppTheme.grey))),
                      for (final e in entries.reversed) _entryRow(e),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _entryRow(Map e) {
    final date = DateTime.parse(e['date'].toString());
    final extras = [
      if (e['bodyFatPct'] != null) '${fmtKg(e['bodyFatPct'] as num)} % grasa',
      for (final m in _measureFields.entries)
        if (e[m.key] != null) '${m.value.toLowerCase()} ${fmtKg(e[m.key] as num)}',
      if ((e['note'] ?? '').toString().isNotEmpty) '“${e['note']}”',
    ];
    return InkWell(
      onTap: () => _entryMenu(e),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 86, child: Text('${weekdayShort[date.weekday - 1]} ${fmtDay(date)}', style: AppTheme.mono(color: AppTheme.grey))),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e['weightKg'] == null ? 'Solo medidas' : '${fmtKg(e['weightKg'] as num)} kg', style: AppTheme.bodyMedium),
              if (extras.isNotEmpty) Text(extras.join(' · '), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
            ]),
          ),
          if (e['trend'] != null) Text('tend. ${fmtKg(e['trend'] as num)}', style: AppTheme.mono(size: 11, color: AppTheme.darkGrey)),
        ]),
      ),
    );
  }
}
