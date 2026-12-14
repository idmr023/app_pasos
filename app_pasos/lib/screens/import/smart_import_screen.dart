import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../gym/routine_import_screen.dart';
import '../run_features/rf_common.dart';

/// Plan de un grupo de entrenamiento al que el coach sube el plan.
class GroupPlanTarget {
  final String clubId;
  final String groupId;
  final String groupName;
  const GroupPlanTarget({required this.clubId, required this.groupId, required this.groupName});
}

/// Importación unificada: copias un prompt, se lo das a tu IA (ChatGPT,
/// Claude, Gemini…) con tu plan o rutina tal como la tengas (foto, PDF,
/// hoja, texto) y pegas aquí la respuesta. Se separa sola en plan de
/// carrera, rutinas de gimnasio y rutinas de correr (un día puede ser correr
/// + gimnasio). También acepta las filas de la hoja o el CSV de antes.
/// Con [group], solo el plan, y se publica al grupo (panel del coach).
/// Con [only] ('nutrition'…), el prompt pide solo esa parte.
class SmartImportScreen extends StatefulWidget {
  final GroupPlanTarget? group;
  final String? only;
  const SmartImportScreen({super.key, this.group, this.only});

  @override
  State<SmartImportScreen> createState() => _SmartImportScreenState();
}

class _SmartImportScreenState extends State<SmartImportScreen> {
  final _text = TextEditingController();
  String? _prompt;
  bool _copied = false;
  bool _busy = false;
  bool _editing = false; // con vista previa, el texto pegado se oculta
  Map<String, dynamic>? _preview;
  final Map<String, bool> _include = {'plan': true, 'gym': true, 'runs': true, 'nutrition': true};
  bool get _isNutrition => widget.only == 'nutrition';

  bool get _isGroup => widget.group != null;

  @override
  void initState() {
    super.initState();
    RunFeaturesApi.instance
        .get('/import/prompt', {
          'tz': '${RunFeaturesApi.tzOffsetMin}',
          if (_isGroup) 'only': 'plan' else if (widget.only != null) 'only': widget.only!,
        })
        .then((d) => mounted ? setState(() => _prompt = d['prompt']?.toString()) : null)
        .catchError((_) => null);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _copyPrompt() async {
    final p = _prompt;
    if (p == null) return;
    await Clipboard.setData(ClipboardData(text: p));
    if (!mounted) return;
    setState(() => _copied = true);
    rfSnack(context, 'Prompt copiado. Pégalo en tu IA y añade tu plan o rutina (texto, foto o PDF).');
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData('text/plain');
    if (d?.text == null) return;
    setState(() {
      _text.text = d!.text!;
      _preview = null;
    });
    await _submit(preview: true);
  }

  Future<void> _submit({required bool preview}) async {
    if (_text.text.trim().isEmpty) {
      rfSnack(context, 'Pega primero la respuesta de tu IA');
      return;
    }
    setState(() => _busy = true);
    try {
      final api = RunFeaturesApi.instance;
      final body = {
        'text': _text.text,
        'tzOffsetMin': RunFeaturesApi.tzOffsetMin,
        'preview': preview,
        if (!_isGroup) 'include': _include,
      };
      final g = widget.group;
      final d = g != null ? await api.put('/clubs/${g.clubId}/groups/${g.groupId}/plan', body) : await api.post('/import', body);
      if (preview) {
        setState(() {
          _preview = d;
          _editing = false;
        });
        return;
      }
      if (!mounted) return;
      rfSnack(context, _savedMessage(d));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _savedMessage(Map<String, dynamic> d) {
    if (_isGroup) {
      final synced = d['synced'] as int? ?? 0;
      return '📋 Plan publicado en ${widget.group!.groupName}${synced > 0 ? ' · actualizado para $synced atleta${synced == 1 ? '' : 's'}' : ''}';
    }
    final parts = <String>[
      if (d['plan'] != null) 'plan de ${(d['plan'] as Map)['count']} sesiones',
      if ((d['routines'] as List? ?? const []).isNotEmpty) '${(d['routines'] as List).length} rutina(s) de gym',
      if ((d['runWorkouts'] as List? ?? const []).isNotEmpty) '${(d['runWorkouts'] as List).length} rutina(s) de correr',
      if (d['nutrition'] != null) 'plan de comidas',
    ];
    return '✅ Guardado: ${parts.join(' · ')}';
  }

  /// Partes con algo que guardar (y marcadas).
  int get _selectedParts {
    final pv = _preview;
    if (pv == null) return 0;
    if (_isGroup) return pv['plan'] != null ? 1 : 0;
    var n = 0;
    final plan = pv['plan'] as Map?;
    if (_include['plan']! && plan != null && plan['error'] == null) n++;
    final gym = pv['gym'] as Map?;
    if (_include['gym']! && gym != null && gym['error'] == null) n++;
    final runs = (pv['runs'] as List? ?? const []).cast<Map>();
    if (_include['runs']! && runs.any((r) => r['error'] == null && r['exists'] != true)) n++;
    if (_include['nutrition']! && pv['nutrition'] != null) n++;
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final pv = _preview;
    return Scaffold(
      appBar: AppBar(title: Text(_isGroup ? 'Plan de ${widget.group!.groupName}' : _isNutrition ? 'Importar plan de comidas' : 'Importar entrenamiento')),
      bottomNavigationBar: pv == null
          ? null
          : SafeArea(
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: _busy || _selectedParts == 0 ? null : () => _submit(preview: false),
                  icon: const Icon(Icons.check),
                  label: Text(_isGroup ? 'Publicar en el grupo' : 'Guardar ${_selectedParts == 1 ? '' : '$_selectedParts partes'}'.trim()),
                )),
              ),
              ),
              ),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              _step(
                1,
                'Copia el prompt',
                _isGroup
                    ? 'Pégalo en ChatGPT, Claude o Gemini y añade el plan del grupo como lo tengas: hoja, PDF, foto o texto.'
                    : _isNutrition
                        ? 'Pégalo en ChatGPT, Claude o Gemini y añade tu plan de comidas como lo tengas (el de tu nutricionista, una foto, '
                            'un PDF) o pídele que te arme uno según tu peso y tus entrenos.'
                        : 'Pégalo en ChatGPT, Claude o Gemini y añade tu entrenamiento como lo tengas: plan de carrera, rutina de gimnasio, '
                            'series, plan de comidas… todo junto, aunque hagas gym y correr el mismo día.',
                Row(children: [
                  FilledButton.icon(
                    onPressed: _prompt == null ? null : _copyPrompt,
                    icon: Icon(_copied ? Icons.check : Icons.copy),
                    label: Text(_copied ? 'Copiado' : 'Copiar prompt'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(onPressed: _prompt == null ? null : _showPrompt, child: const Text('Ver prompt')),
                ]),
              ),
              _step(
                2,
                'Pega la respuesta',
                'Copia lo que te responda tu IA y pégalo aquí. Nosotros separamos cada parte.',
                pv != null && !_editing
                    ? Row(children: [
                        const Icon(Icons.check_circle, color: AppTheme.tertiary, size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text('Respuesta pegada', style: AppTheme.bodyMedium)),
                        TextButton(onPressed: () => setState(() => _editing = true), child: const Text('Cambiar')),
                      ])
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    controller: _text,
                    minLines: 4,
                    maxLines: 8,
                    style: AppTheme.mono(size: 12),
                    decoration: InputDecoration(
                      hintText: 'Pega aquí la respuesta de tu IA',
                      suffixIcon: IconButton(tooltip: 'Pegar', icon: const Icon(Icons.content_paste), onPressed: _busy ? null : _paste),
                    ),
                    onChanged: (_) => setState(() => _preview = null),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () => _submit(preview: true),
                      icon: _busy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.auto_awesome),
                      label: const Text('Revisar'),
                    ),
                  ),
                ]),
              ),
              if (pv != null) ...[
                const SectionLabel('3 · Revisa y guarda'),
                if (_isGroup) ...[
                  _planCard(pv['plan'] as Map?, selectable: false),
                  if ((pv['followers'] as int? ?? 0) > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${pv['followers']} atleta${pv['followers'] == 1 ? ' sigue' : 's siguen'} este plan: recibirán la versión nueva y conservarán lo que ya hicieron.',
                        style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                      ),
                    ),
                ] else ...[
                  if (pv['plan'] != null) _planCard(pv['plan'] as Map, selectable: true),
                  if (pv['gym'] != null) _gymCard(pv['gym'] as Map),
                  if ((pv['runs'] as List? ?? const []).isNotEmpty) _runsCard((pv['runs'] as List).cast<Map>()),
                  if (pv['nutrition'] != null) _nutritionCard(pv['nutrition'] as Map),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showPrompt() {
    showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Prompt para tu IA'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(child: SelectableText(_prompt ?? '', style: AppTheme.mono(size: 12))),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cerrar')),
          FilledButton(
            onPressed: () {
              Navigator.pop(d);
              _copyPrompt();
            },
            child: const Text('Copiar'),
          ),
        ],
      ),
    );
  }

  Widget _step(int n, String title, String text, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: RfCard(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppTheme.primary, borderRadius: BorderRadius.circular(AppTheme.radiusSmall)),
            child: Text('$n', style: AppTheme.mono(size: 14, weight: FontWeight.w700, color: AppTheme.background)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: AppTheme.titleMedium),
              const SizedBox(height: 2),
              Text(text, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              const SizedBox(height: 10),
              child,
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _partHeader(String key, String emoji, String title, {bool enabled = true}) {
    return Row(children: [
      Text(emoji, style: const TextStyle(fontSize: 20)),
      const SizedBox(width: 8),
      Expanded(child: Text(title, style: AppTheme.titleMedium)),
      if (!_isGroup && enabled)
        Switch(value: _include[key]!, onChanged: (v) => setState(() => _include[key] = v)),
    ]);
  }

  Widget _warn(String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('⚠️ $text', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
      );

  Widget _planCard(Map? plan, {required bool selectable}) {
    if (plan == null) return RfCard(child: Text('No encontré un plan de carrera en lo que pegaste.', style: AppTheme.bodySmall));
    final error = plan['error'];
    final skipped = (plan['skipped'] as List? ?? const []).cast<Map>();
    final first = (plan['firstSessions'] as List? ?? const []).cast<Map>();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: RfCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _partHeader('plan', '📅', (plan['raceName'] as String?)?.isNotEmpty == true ? 'Plan · ${plan['raceName']}' : 'Plan de carrera', enabled: error == null && selectable),
          if (error != null)
            _warn(error.toString())
          else ...[
            const SizedBox(height: 6),
            Wrap(spacing: 18, runSpacing: 8, children: [
              StatBlock(value: '${plan['count']}', label: 'sesiones'),
              StatBlock(value: '${plan['totalKm']}', unit: 'km', label: 'en total'),
              StatBlock(value: '${(plan['weeks'] as List?)?.length ?? 0}', label: 'semanas'),
              if ((plan['combinedDays'] as int? ?? 0) > 0) StatBlock(value: '${plan['combinedDays']}', label: 'días correr + gym'),
            ]),
            const SizedBox(height: 8),
            Text('Del ${fmtDay(plan['startDate'])} al ${fmtDay(plan['raceDate'])} · ${plan['goalLabel'] ?? ''}', style: AppTheme.bodySmall),
            const SizedBox(height: 6),
            for (final s in first)
              Text(
                '${fmtDay(s['date'])} · ${s['title']} ${s['distanceKm']} km${(s['gymRoutine'] ?? '').toString().isNotEmpty ? ' + gym ${s['gymRoutine']}' : ''}',
                style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
              ),
            if ((plan['count'] as int? ?? 0) > first.length) Text('…', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
            if ((plan['gymOnlyDays'] as int? ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _gymOnlyText(plan['gymOnlyDays'] as int),
                  style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                ),
              ),
            if (selectable && _include['plan']!) _warn('Reemplaza tu plan actual.'),
          ],
          if (skipped.isNotEmpty) _warn('${skipped.length} día${skipped.length == 1 ? '' : 's'} sin usar (${skipped.first['reason']}: ${skipped.first['text']})'),
        ]),
      ),
    );
  }

  String _gymOnlyText(int n) {
    final days = n == 1 ? '1 día es solo de gimnasio' : '$n días son solo de gimnasio';
    return _isGroup ? '$days: el plan del grupo solo lleva los días de correr.' : '$days: esas rutinas se guardan en Gimnasio.';
  }

  Widget _gymCard(Map gym) {
    final error = gym['error'];
    final routines = (gym['routines'] as List? ?? const []).cast<Map>();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: RfCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _partHeader('gym', '🏋️', routines.length == 1 ? 'Rutina de gimnasio' : '${routines.length} rutinas de gimnasio', enabled: error == null),
          if (error != null) _warn(error.toString()),
          for (final r in routines)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['name']} · ${r['count']} ejercicios${r['exists'] == true ? ' · se guarda como «(2)»' : ''}', style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                Text((r['exercises'] as List).join(' · '), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey), maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
          if (error == null) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Text(
                  '${gym['matched']} de ${gym['total']} con imagen del catálogo',
                  style: AppTheme.bodySmall.copyWith(color: gym['matched'] == gym['total'] ? AppTheme.tertiary : AppTheme.gold),
                ),
              ),
              TextButton(onPressed: () => _reviewGym(gym['csv']?.toString() ?? ''), child: const Text('Revisar ejercicios')),
            ]),
          ],
        ]),
      ),
    );
  }

  /// Abre el emparejado ejercicio por ejercicio; si guarda allí, aquí ya no se guarda el gym.
  Future<void> _reviewGym(String csv) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => RoutineImportScreen(initialText: csv)));
    if (saved == true && mounted) setState(() => _include['gym'] = false);
  }

  Widget _nutritionCard(Map n) {
    final kinds = (n['kinds'] as List? ?? const []).cast<Map>();
    final gel = n['gel'] as Map?;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: RfCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _partHeader('nutrition', '🍽️', 'Plan de comidas · ${n['meals']} comidas'),
          for (final k in kinds)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${k['label']} · ${k['meals']}', style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                Text((k['sample'] as List).join(' · '), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey), maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
          if (gel != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Gel: ${gel['name'] ?? ''}${gel['carbsG'] != null ? ' · ${gel['carbsG']} g de carbohidratos' : ''}', style: AppTheme.bodySmall),
            ),
          if (n['replaces'] == true && _include['nutrition']!) _warn('Reemplaza tu plan de comidas actual.'),
        ]),
      ),
    );
  }

  Widget _runsCard(List<Map> runs) {
    final ok = runs.where((r) => r['error'] == null && r['exists'] != true).length;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: RfCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _partHeader('runs', '🏃', runs.length == 1 ? 'Rutina de correr' : '${runs.length} rutinas de correr', enabled: ok > 0),
          for (final r in runs)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r['name'].toString(), style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                if (r['error'] != null)
                  Text('No se puede guardar: ${r['error']}', style: AppTheme.bodySmall.copyWith(color: AppTheme.error))
                else if (r['exists'] == true)
                  Text('Ya tienes una con ese nombre: se omite', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))
                else
                  Text((r['summary'] ?? '').toString(), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              ]),
            ),
        ]),
      ),
    );
  }
}
