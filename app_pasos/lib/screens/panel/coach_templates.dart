import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../run_features/rf_common.dart';

// Plantillas de plan del coach (Sprint 7): guardar el plan de un grupo y
// reutilizarlo en otro grupo eligiendo solo la fecha de la carrera.
// Backend: POST …/groups/:gid/plan/template, POST …/plan/from-template,
// GET/DELETE /clubs/plan-templates. Ver docs/PANEL.md.

String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Guarda el plan del grupo como plantilla. true si se guardó.
Future<bool> saveGroupPlanAsTemplate(BuildContext context, String groupBase, String suggestedName) async {
  final name = TextEditingController(text: suggestedName);
  final api = RunFeaturesApi.instance;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Guardar como plantilla'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, maxLength: 60, decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Maratón 16 semanas · 4 días')),
          Text(
            'Se guardan las sesiones con sus días relativos. Luego la usas en cualquier grupo eligiendo solo la fecha de la carrera.',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Guardar')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  Future<void> save(bool overwrite) => api.post('$groupBase/plan/template', {'name': name.text.trim(), 'overwrite': overwrite});
  try {
    await save(false);
  } catch (e) {
    if (!context.mounted) return false;
    if (!rfError(e).startsWith('Ya tienes')) {
      rfSnack(context, rfError(e));
      return false;
    }
    final replace = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Ya existe'),
        content: Text('${rfError(e)}. ¿La reemplazas con este plan?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Reemplazar')),
        ],
      ),
    );
    if (replace != true || !context.mounted) return false;
    try {
      await save(true);
    } catch (e2) {
      if (context.mounted) rfSnack(context, rfError(e2));
      return false;
    }
  }
  if (context.mounted) rfSnack(context, 'Plantilla «${name.text.trim()}» guardada');
  return true;
}

/// Elige una plantilla y la fecha de la carrera, muestra la vista previa y
/// la aplica como plan del grupo. true si se aplicó.
Future<bool> applyTemplateToGroup(BuildContext context, String groupBase) async {
  final picked = await showModalBottomSheet<Map>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => const _TemplatePicker(),
  );
  if (picked == null || !context.mounted) return false;
  final date = await showDatePicker(
    context: context,
    helpText: 'Fecha de la carrera',
    initialDate: DateTime.now().add(Duration(days: ((picked['weeks'] as num?) ?? 12).toInt() * 7)),
    firstDate: DateTime.now(),
    lastDate: DateTime.now().add(const Duration(days: 730)),
  );
  if (date == null || !context.mounted) return false;
  final api = RunFeaturesApi.instance;
  final body = {'templateId': picked['_id'], 'raceDate': _iso(date), 'tzOffsetMin': RunFeaturesApi.tzOffsetMin};
  Map<String, dynamic> pv;
  try {
    pv = await api.post('$groupBase/plan/from-template', {...body, 'preview': true});
  } catch (e) {
    if (context.mounted) rfSnack(context, rfError(e));
    return false;
  }
  if (!context.mounted) return false;
  final p = pv['plan'] as Map;
  final past = (p['pastSessions'] as num? ?? 0).toInt();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text('Usar «${picked['name']}»'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${p['count']} sesiones · ${p['totalKm']} km', style: AppTheme.titleMedium),
          Text('Del ${fmtDay(p['startDate'])} al ${fmtDay(p['raceDate'])}', style: AppTheme.bodySmall),
          if (past > 0) Text('$past sesiones ya quedan en el pasado (empieza a mitad del plan).', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
          if (pv['replaces'] == true) Text('Reemplaza el plan actual del grupo.', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
          if ((pv['followers'] as num? ?? 0) > 0)
            Text('Se actualizará a los ${pv['followers']} atletas que lo siguen (conservan lo ya hecho).', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Usar plantilla')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    final r = await api.post('$groupBase/plan/from-template', body);
    if (context.mounted) rfSnack(context, 'Plan del grupo listo${(r['synced'] as num? ?? 0) > 0 ? ' · ${r['synced']} atletas actualizados' : ''}');
    return true;
  } catch (e) {
    if (context.mounted) rfSnack(context, rfError(e));
    return false;
  }
}

class _TemplatePicker extends StatefulWidget {
  const _TemplatePicker();

  @override
  State<_TemplatePicker> createState() => _TemplatePickerState();
}

class _TemplatePickerState extends State<_TemplatePicker> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();

  Future<void> _delete(Map t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Borrar «${t['name']}»'),
        content: const Text('Los grupos que ya la usan conservan su plan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await RunFeaturesApi.instance.delete('/clubs/plan-templates/${t['_id']}');
      _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Mis plantillas', style: AppTheme.titleMedium),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
            child: LoadBuilder<Map<String, dynamic>>(
              key: _key,
              load: () => RunFeaturesApi.instance.get('/clubs/plan-templates'),
              builder: (context, d, _) {
                final list = (d['templates'] as List? ?? const []).cast<Map>();
                if (list.isEmpty) {
                  return const RfEmpty(
                    icon: Icons.bookmarks_outlined,
                    title: 'Aún no tienes plantillas',
                    subtitle: 'Abre un grupo con plan y, en su menú, elige "Guardar como plantilla".',
                  );
                }
                return ListView(shrinkWrap: true, children: [
                  for (final t in list)
                    ListTile(
                      leading: const Icon(Icons.bookmark_outline, color: AppTheme.primary),
                      title: Text(t['name'].toString()),
                      subtitle: Text('${t['weeks']} semanas · ${t['count']} sesiones · ${t['totalKm']} km${(t['raceName'] ?? '').toString().isNotEmpty ? ' · ${t['raceName']}' : ''}'),
                      trailing: IconButton(tooltip: 'Borrar', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(t)),
                      onTap: () => Navigator.pop(context, t),
                    ),
                ]);
              },
            ),
          ),
        ]),
      ),
    );
  }
}
