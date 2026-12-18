import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../body/body_screen.dart';
import '../body/body_widgets.dart' show fmtKg, parseBodyNum;
import '../import/smart_import_screen.dart';
import '../run_features/rf_common.dart';
import 'race_fuel_screen.dart';

/// Nutrición (Sprint 9, fase 5b): objetivos del día según el plan de carrera
/// y tu peso, tu plan de comidas (importado con el prompt) para marcar lo que
/// comiste, comidas extra, agua y, cerca de la carrera, su plan de geles.
/// Backend: /api/nutrition. Ver docs/NUTRITION.md.
class NutritionScreen extends StatefulWidget {
  const NutritionScreen({super.key});

  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Misma comida (del plan) para marcarla como comida.
bool sameMeal(Map a, Map b) =>
    a['text'].toString().trim().toLowerCase() == b['text'].toString().trim().toLowerCase() &&
    (a['kind'] ?? '').toString() == (b['kind'] ?? '').toString();

class _NutritionScreenState extends State<NutritionScreen> {
  final _api = RunFeaturesApi.instance;
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  Map<String, dynamic>? _d;
  Object? _error;
  bool _saving = false;

  String get _tz => '${RunFeaturesApi.tzOffsetMin}';
  String get _day => _iso(_date);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _api.get('/nutrition/day', {'date': _day, 'tz': _tz});
      if (mounted) {
        setState(() {
          _d = d;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _go(int days) {
    setState(() {
      _date = _date.add(Duration(days: days));
      _d = null;
    });
    _load();
  }

  List<Map> get _meals => ((_d?['log'] as Map?)?['meals'] as List? ?? const []).cast<Map>();

  Future<void> _saveMeals(List<Map> meals) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final r = await _api.put('/nutrition/days/$_day?tz=$_tz', {'meals': meals});
      if (mounted) {
        setState(() {
          _d!['log'] = r['log'];
          _d!['totals'] = r['totals'];
        });
      }
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _water(int ml) async {
    try {
      final r = await _api.post('/nutrition/days/$_day/water?tz=$_tz', {'ml': ml});
      if (mounted) setState(() => (_d!['log'] as Map)['waterMl'] = r['waterMl']);
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  Future<void> _togglePlanMeal(Map m, bool eaten) async {
    final meals = [..._meals];
    if (eaten) {
      meals.add({...m, 'fromPlan': true});
    } else {
      meals.removeWhere((x) => x['fromPlan'] == true && sameMeal(x, m));
    }
    await _saveMeals(meals);
  }

  Future<void> _addMeal() async {
    final text = TextEditingController();
    final kind = TextEditingController();
    final c = {for (final k in ['kcal', 'carbsG', 'proteinG', 'fatG']) k: TextEditingController()};
    Widget n(String k, String label, String suffix) => SizedBox(
          width: 100,
          child: TextField(
            controller: c[k],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label, suffixText: suffix),
          ),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Agregar comida'),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: text, autofocus: true, maxLength: 200, decoration: const InputDecoration(labelText: '¿Qué comiste?', hintText: 'Arroz con pollo, 1 plato')),
              TextField(controller: kind, maxLength: 30, decoration: const InputDecoration(labelText: 'Momento (opcional)', hintText: 'almuerzo, post, snack…')),
              const SizedBox(height: 4),
              Text('Si sabes los números, suman a tus objetivos (opcional):', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              Wrap(spacing: 12, children: [n('kcal', 'Energía', 'kcal'), n('carbsG', 'Carbos', 'g'), n('proteinG', 'Proteína', 'g'), n('fatG', 'Grasa', 'g')]),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Agregar')),
        ],
      ),
    );
    if (ok != true || text.text.trim().isEmpty) return;
    await _saveMeals([
      ..._meals,
      {
        'text': text.text.trim(),
        'kind': kind.text.trim(),
        for (final e in c.entries) e.key: parseBodyNum(e.value.text),
        'fromPlan': false,
      },
    ]);
  }

  Future<void> _openImport() async {
    final saved = await pushScreen<bool>(context, const SmartImportScreen(only: 'nutrition'));
    if (saved == true) _load();
  }

  String get _dayLabel {
    final today = DateUtils.dateOnly(DateTime.now());
    final diff = _date.difference(today).inDays;
    final base = '${weekdayShort[_date.weekday - 1]} ${fmtDay(_date)}';
    return switch (diff) { 0 => 'Hoy · $base', -1 => 'Ayer · $base', 1 => 'Mañana · $base', _ => base };
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final maxDate = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 7));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nutrición'),
        actions: [
          IconButton(tooltip: 'Plan de carrera', icon: const Icon(Icons.flag_outlined), onPressed: () => pushScreen(context, const RaceFuelScreen())),
          IconButton(tooltip: 'Importar plan de comidas', icon: const Icon(Icons.auto_awesome_outlined), onPressed: _openImport),
        ],
      ),
      floatingActionButton: d == null ? null : FloatingActionButton.extended(onPressed: _addMeal, icon: const Icon(Icons.add), label: const Text('Comida')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(children: [
                IconButton(tooltip: 'Día anterior', onPressed: () => _go(-1), icon: const Icon(Icons.chevron_left)),
                Expanded(child: Text(_dayLabel, textAlign: TextAlign.center, style: AppTheme.titleMedium)),
                IconButton(tooltip: 'Día siguiente', onPressed: _date.isBefore(maxDate) ? () => _go(1) : null, icon: const Icon(Icons.chevron_right)),
              ]),
            ),
            Expanded(
              child: _error != null && d == null
                  ? RfEmpty(icon: Icons.cloud_off, title: 'No se pudo cargar', subtitle: rfError(_error!), action: TextButton(onPressed: _load, child: const Text('Reintentar')))
                  : d == null
                      ? const Center(child: CircularProgressIndicator())
                      : RefreshIndicator(onRefresh: _load, child: _content(d)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _content(Map d) {
    final targets = d['targets'] as Map?;
    final totals = d['totals'] as Map;
    final session = d['session'] as Map?;
    final template = d['template'] as Map?;
    final race = d['race'] as Map?;
    final log = d['log'] as Map;
    final extra = _meals.where((m) => m['fromPlan'] != true).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: [
        Text(
          [d['kindLabel'], if (session != null) '${session['title'] ?? 'Entreno'}${session['distanceKm'] != null ? ' · ${session['distanceKm']} km' : ''}'].join(' · '),
          style: AppTheme.bodyMedium.copyWith(color: AppTheme.primary),
        ),
        if (targets?['tip'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(targets!['tip'].toString(), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          ),
        const SizedBox(height: 12),
        if (race != null) ...[_raceCard(race), const SizedBox(height: 12)],
        if (targets == null)
          RowGroup(margin: EdgeInsets.zero, children: [
            NavRow(
              icon: Icons.monitor_weight_outlined,
              title: 'Registra tu peso',
              subtitle: 'Tus objetivos del día se calculan por kg',
              onTap: () async {
                await pushScreen(context, const BodyScreen());
                _load();
              },
            ),
          ])
        else
          _targetsCard(targets, totals),
        const SizedBox(height: 12),
        _waterCard((log['waterMl'] as num? ?? 0).toInt(), (targets?['waterMl'] as Map?)?['target'] as num?),
        SectionLabel(template == null ? 'Tu plan de comidas' : 'Tu plan · ${_kindName(template['kind'])}'),
        if (d['planCoach'] != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '🧢 Plan de comidas de tu coach ${d['planCoach']}${(d['planNotes'] ?? '').toString().isEmpty ? '' : ' · ${d['planNotes']}'}',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
          ),
        if (d['planCoach'] != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Lo escribió tu coach, no HybridPace. No es consejo médico: si tienes una enfermedad, alergias o estás embarazada, consúltalo antes con un médico o nutricionista.',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
          ),
        if (template == null)
          RowGroup(margin: EdgeInsets.zero, children: [
            NavRow(
              icon: Icons.auto_awesome_outlined,
              title: d['hasPlan'] == true ? 'Tu plan no tiene comidas para este día' : 'Importa tu plan de comidas',
              subtitle: 'Copia el prompt, pásalo a tu IA con tu plan (o pídele uno) y pega la respuesta',
              onTap: _openImport,
            ),
          ])
        else
          for (final m in (template['meals'] as List).cast<Map>()) _planMealRow(m),
        SectionLabel('Otras comidas', trailing: Text('${extra.length}', style: AppTheme.mono(color: AppTheme.grey))),
        if (extra.isEmpty)
          Text('Lo que comas fuera del plan, agrégalo con "+ Comida".', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))
        else
          for (final m in extra) _extraRow(m),
        if ((totals['withoutMacros'] as num? ?? 0) > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '${totals['withoutMacros']} comida(s) sin números: no suman a los objetivos.',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey),
            ),
          ),
      ],
    );
  }

  static const _kindNames = {
    'rest': 'descanso',
    'easy': 'día suave',
    'hard': 'día de calidad',
    'long': 'fondo',
    'carbLoad': 'carga de carbohidratos',
    'race': 'día de carrera',
  };
  String _kindName(dynamic k) => _kindNames[k] ?? k.toString();

  Widget _macroRow(String label, num done, num target, String unit, {String? range}) {
    final pct = target > 0 ? (done / target * 100).clamp(0, 100).toDouble() : 0.0;
    final over = target > 0 && done > target * 1.15;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: AppTheme.bodyMedium)),
          Text('$done / $target $unit', style: AppTheme.mono(color: over ? AppTheme.gold : AppTheme.white)),
        ]),
        const SizedBox(height: 4),
        RfProgressBar(percent: pct, color: over ? AppTheme.gold : AppTheme.primary),
        if (range != null) Text(range, style: AppTheme.mono(size: 12, color: AppTheme.darkGrey)),
      ]),
    );
  }

  Widget _targetsCard(Map t, Map totals) {
    final carbs = t['carbsG'] as Map;
    final protein = t['proteinG'] as Map;
    final perKg = (t['carbsPerKg'] as List).join('–');
    return RfCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Objetivos · ${fmtKg(_d?['weightKg'] as num?)} kg', style: AppTheme.titleMedium),
        const SizedBox(height: 10),
        _macroRow('Energía', totals['kcal'] as num, (t['kcal'] as Map)['target'] as num, 'kcal'),
        _macroRow('Carbohidratos', totals['carbsG'] as num, carbs['target'] as num, 'g', range: '$perKg g/kg · ${carbs['min']}–${carbs['max']} g'),
        _macroRow('Proteína', totals['proteinG'] as num, protein['target'] as num, 'g', range: '${protein['min']}–${protein['max']} g'),
        _macroRow('Grasa', totals['fatG'] as num, (t['fatG'] as Map)['target'] as num, 'g'),
      ]),
    );
  }

  Widget _waterCard(int ml, num? target) {
    final pct = target == null || target == 0 ? 0.0 : (ml / target * 100).clamp(0, 100).toDouble();
    return RfCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('💧', style: TextStyle(fontSize: 20)),
          const SizedBox(width: 8),
          Expanded(child: Text('Agua', style: AppTheme.titleMedium)),
          Text('${fmtKg(ml / 1000, decimals: 2)}${target != null ? ' / ${fmtKg(target / 1000, decimals: 1)}' : ''} L', style: AppTheme.mono()),
        ]),
        const SizedBox(height: 8),
        RfProgressBar(percent: pct, color: AppTheme.tertiary),
        const SizedBox(height: 8),
        Row(children: [
          OutlinedButton(onPressed: ml > 0 ? () => _water(-250) : null, child: const Text('−250')),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: () => _water(250), child: const Text('+250 ml')),
          const SizedBox(width: 8),
          FilledButton(onPressed: () => _water(500), child: const Text('+500 ml')),
        ]),
      ]),
    );
  }

  String _macros(Map m) => [
        if (m['kcal'] != null) '${(m['kcal'] as num).round()} kcal',
        if (m['carbsG'] != null) 'C ${(m['carbsG'] as num).round()}',
        if (m['proteinG'] != null) 'P ${(m['proteinG'] as num).round()}',
        if (m['fatG'] != null) 'G ${(m['fatG'] as num).round()}',
      ].join(' · ');

  Widget _planMealRow(Map m) {
    final eaten = _meals.any((x) => x['fromPlan'] == true && sameMeal(x, m));
    final head = [if ((m['time'] ?? '').toString().isNotEmpty) m['time'], if ((m['kind'] ?? '').toString().isNotEmpty) m['kind']].join(' · ');
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: eaten,
      onChanged: _saving ? null : (v) => _togglePlanMeal(m, v == true),
      title: Text(m['text'].toString(), style: AppTheme.bodyMedium.copyWith(color: eaten ? AppTheme.grey : AppTheme.white)),
      subtitle: Text([if (head.isNotEmpty) head, _macros(m)].where((s) => s.isNotEmpty).join(' — '), style: AppTheme.mono(size: 11, color: AppTheme.grey)),
    );
  }

  Widget _extraRow(Map m) {
    final macros = _macros(m);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(m['text'].toString(), style: AppTheme.bodyMedium),
      subtitle: Text(
        [if ((m['kind'] ?? '').toString().isNotEmpty) m['kind'], if (macros.isNotEmpty) macros].join(' — '),
        style: AppTheme.mono(size: 11, color: AppTheme.grey),
      ),
      trailing: IconButton(
        tooltip: 'Quitar',
        icon: const Icon(Icons.close, size: 18),
        onPressed: _saving ? null : () => _saveMeals(_meals.where((x) => !identical(x, m)).toList()),
      ),
    );
  }

  Widget _raceCard(Map r) {
    final daysTo = r['daysTo'] as int;
    final load = r['carbLoad'] as Map?;
    final during = r['during'] as Map;
    final gels = (during['gels'] as List).length;
    return RfCard(
      onTap: () => pushScreen(context, const RaceFuelScreen()),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(daysTo == 0 ? '🏁 Hoy es ${r['raceName']}' : '🏁 ${r['raceName']} en $daysTo día${daysTo == 1 ? '' : 's'}', style: AppTheme.titleMedium),
        const SizedBox(height: 6),
        if (load != null)
          Text('Carga de carbohidratos: ${fmtDay((load['dates'] as List).first)} y ${fmtDay((load['dates'] as List).last)}'
              '${load['gramsPerDay'] != null ? ' · ~${load['gramsPerDay']} g/día' : ''}', style: AppTheme.bodySmall),
        Text(
          gels > 0
              ? '$gels geles de ${during['gelCarbsG']} g, cada ${during['everyMin']} min · ${r['targetLabel']}${r['estimated'] == true ? ' (estimado)' : ''}'
              : 'Sin geles: ${during['range']}',
          style: AppTheme.bodySmall,
        ),
        Text('Ver el plan completo →', style: AppTheme.bodySmall.copyWith(color: AppTheme.primary)),
      ]),
    );
  }
}
