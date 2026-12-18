import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../run_features/rf_common.dart';

// Detalle del atleta para el coach: solicitudes de cambio de sesión (el
// atleta tiene 5 al mes) y su plan de comidas planificado por el coach.
// Backend: PATCH …/athletes/:uid/change-requests/:rid y
// PUT/DELETE …/athletes/:uid/nutrition. Ver docs/PANEL.md.

const _typeLabels = {
  'easy': 'Suave',
  'long': 'Fondo',
  'tempo': 'Tempo',
  'intervals': 'Series',
  'quality': 'Calidad',
  'technique': 'Técnica',
  'recovery': 'Recuperación',
  'race': 'Carrera',
  'rest': 'Descanso',
};

const _statusText = {'pending': 'Por responder', 'approved': 'Aprobada', 'rejected': 'No aprobada'};

Color _statusColor(String? s) => switch (s) {
      'pending' => AppTheme.gold,
      'approved' => AppTheme.tertiary,
      _ => AppTheme.grey,
    };

/// Solicitudes de cambio del atleta: las pendientes con Aprobar / Rechazar.
class ChangeRequestsSection extends StatelessWidget {
  /// `…/athletes/:uid`
  final String base;
  final List<Map> requests;
  final Map? quota;

  /// Sesiones de la ventana del detalle, para precargar la del día pedido.
  final List<Map> sessions;
  final String athleteName;
  final VoidCallback onChanged;

  const ChangeRequestsSection({super.key, required this.base, required this.requests, required this.quota, required this.sessions, required this.athleteName, required this.onChanged});

  Future<void> _resolve(BuildContext context, Map r, bool approve) async {
    final session = sessions.cast<Map?>().firstWhere((s) => s?['date'] == r['date'], orElse: () => null);
    final reply = TextEditingController();
    final title = TextEditingController(text: session?['title']?.toString() ?? '');
    final km = TextEditingController(text: session?['distanceKm']?.toString() ?? '');
    final desc = TextEditingController(text: session?['description']?.toString() ?? '');
    final gym = TextEditingController(text: session?['gymRoutine']?.toString() ?? '');
    String? type = _typeLabels.containsKey(session?['type']) ? session!['type'].toString() : null;
    var edit = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: Text(approve ? 'Aprobar cambio' : 'No aprobar'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${fmtDay(r['date'])} · ${r['sessionTitle']}', style: AppTheme.bodyMedium),
                Text('«${r['reason']}»', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                const SizedBox(height: 8),
                TextField(
                  controller: reply,
                  maxLength: 300,
                  maxLines: 3,
                  minLines: 1,
                  decoration: InputDecoration(labelText: 'Respuesta para $athleteName (opcional)', hintText: approve ? 'Ej.: Hazlo suave y vemos el jueves.' : 'Ej.: Esta sesión es clave, mejor mantenla.'),
                ),
                if (approve && session != null) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: edit,
                    onChanged: (v) => setD(() => edit = v),
                    title: const Text('Cambiar la sesión en su plan'),
                    subtitle: const Text('Solo para este atleta; el plan del grupo no la pisa'),
                  ),
                  if (edit) ...[
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: const InputDecoration(labelText: 'Tipo'),
                      items: [for (final e in _typeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                      onChanged: (v) => type = v,
                    ),
                    TextField(controller: title, maxLength: 80, decoration: const InputDecoration(labelText: 'Título')),
                    TextField(controller: km, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Distancia', suffixText: 'km')),
                    TextField(controller: desc, maxLength: 400, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Descripción')),
                    TextField(controller: gym, maxLength: 60, decoration: const InputDecoration(labelText: 'Rutina de gimnasio (opcional)')),
                  ],
                ],
                if (approve && session == null)
                  Text('La sesión de ese día está fuera de las semanas que ves aquí: se aprueba sin cambiar su plan.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(approve ? 'Aprobar' : 'No aprobar')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await RunFeaturesApi.instance.patch('$base/change-requests/${r['_id']}', {
        'status': approve ? 'approved' : 'rejected',
        'reply': reply.text.trim(),
        if (approve && edit)
          'session': {
            if (type != null) 'type': type,
            'title': title.text.trim(),
            'distanceKm': km.text.trim(),
            'description': desc.text.trim(),
            'gymRoutine': gym.text.trim(),
          },
      });
      if (context.mounted) rfSnack(context, approve ? 'Cambio aprobado' : 'Solicitud respondida');
      onChanged();
    } catch (e) {
      if (context.mounted) rfSnack(context, rfError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = quota;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionLabel('Solicitudes de cambio', trailing: q == null ? null : Text('${q['used']}/${q['limit']} este mes', style: AppTheme.mono(color: AppTheme.grey))),
      if (requests.isEmpty)
        Text('Sin solicitudes. $athleteName puede pedirte cambiar una sesión desde su plan (hasta ${q?['limit'] ?? 5} al mes).', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))
      else
        for (final r in requests)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: RfCard(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              color: r['status'] == 'pending' ? AppTheme.gold.withValues(alpha: 0.08) : null,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${fmtDay(r['date'])} · ${r['sessionTitle']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(border: Border.all(color: _statusColor(r['status']?.toString())), borderRadius: BorderRadius.circular(AppTheme.radiusSmall)),
                    child: Text(_statusText[r['status']] ?? '', style: AppTheme.mono(size: 11, color: _statusColor(r['status']?.toString()))),
                  ),
                ]),
                const SizedBox(height: 4),
                Text('Motivo: ${r['reason']}', style: AppTheme.bodySmall),
                if ((r['wanted'] ?? '').toString().isNotEmpty) Text('Prefiere: ${r['wanted']}', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                if ((r['reply'] ?? '').toString().isNotEmpty) Text('Tu respuesta: ${r['reply']}', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                if (r['status'] == 'pending')
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: () => _resolve(context, r, false), child: const Text('No aprobar')),
                    const SizedBox(width: 4),
                    FilledButton(onPressed: () => _resolve(context, r, true), child: const Text('Aprobar')),
                  ]),
              ]),
            ),
          ),
    ]);
  }
}

const _kindNames = {'rest': 'Descanso', 'easy': 'Día suave', 'hard': 'Calidad', 'long': 'Fondo', 'carbLoad': 'Carga', 'race': 'Carrera'};

/// Plan de comidas del atleta, planificado por el coach con el mismo prompt
/// de la importación (parte de nutrición).
class CoachNutritionCard extends StatelessWidget {
  final String base;

  /// `{hasPlan, byCoach, plan}` del detalle del atleta.
  final Map nutrition;
  final String athleteName;
  final VoidCallback onChanged;

  const CoachNutritionCard({super.key, required this.base, required this.nutrition, required this.athleteName, required this.onChanged});

  Future<void> _plan(BuildContext context) async {
    final api = RunFeaturesApi.instance;
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Nutrición de $athleteName'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                '1. Copia el prompt y pásalo a tu IA con el plan de comidas (o pídele uno para este atleta).\n2. Pega aquí la respuesta.',
                style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Copiar prompt'),
                onPressed: () async {
                  try {
                    final r = await api.get('/import/prompt', {'only': 'nutrition', 'tz': '${RunFeaturesApi.tzOffsetMin}'});
                    await Clipboard.setData(ClipboardData(text: r['prompt'].toString()));
                    if (d.mounted) rfSnack(d, 'Prompt copiado');
                  } catch (e) {
                    if (d.mounted) rfSnack(d, rfError(e));
                  }
                },
              ),
              const SizedBox(height: 8),
              TextField(controller: text, maxLines: 8, minLines: 5, decoration: const InputDecoration(labelText: 'Respuesta de la IA', alignLabelWithHint: true)),
              const SizedBox(height: 8),
              Text(
                'Tú respondes por este plan: revísalo antes de guardarlo. No es consejo médico; si el atleta tiene una enfermedad, alergias o está embarazada, derívalo a un médico o nutricionista.',
                style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true || text.text.trim().isEmpty || !context.mounted) return;
    Future<Object?> save(bool replace) => api.put('$base/nutrition', {'text': text.text, if (replace) 'replace': true});
    try {
      try {
        await save(false);
      } on RfApiException catch (e) {
        if (e.code != 'HAS_OWN' || !context.mounted) rethrow;
        final replace = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Text('Ya tiene un plan propio'),
            content: Text('$athleteName ya importó su propio plan de comidas. Si guardas el tuyo, lo reemplaza.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Reemplazar')),
            ],
          ),
        );
        if (replace != true) return;
        await save(true);
      }
      if (context.mounted) rfSnack(context, 'Plan de comidas guardado: $athleteName ya lo ve en Nutrición');
      onChanged();
    } catch (e) {
      if (context.mounted) rfSnack(context, rfError(e));
    }
  }

  Future<void> _remove(BuildContext context) async {
    try {
      await RunFeaturesApi.instance.delete('$base/nutrition');
      if (context.mounted) rfSnack(context, 'Plan de comidas quitado');
      onChanged();
    } catch (e) {
      if (context.mounted) rfSnack(context, rfError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final byCoach = nutrition['byCoach'] == true;
    final plan = nutrition['plan'] as Map?;
    final days = (plan?['days'] as Map?) ?? const {};
    final notes = plan?['notes']?.toString() ?? '';
    return RfCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('🥗 Nutrición', style: AppTheme.titleMedium)),
          TextButton.icon(onPressed: () => _plan(context), icon: const Icon(Icons.auto_awesome_outlined, size: 16), label: Text(byCoach ? 'Actualizar' : 'Planificar')),
          if (byCoach) IconButton(tooltip: 'Quitar plan de comidas', icon: const Icon(Icons.close, size: 18), onPressed: () => _remove(context)),
        ]),
        if (!byCoach)
          Text(
            nutrition['hasPlan'] == true ? 'Tiene un plan de comidas propio. Puedes reemplazarlo con el tuyo.' : 'Aún no tiene plan de comidas. Planifícalo y lo verá en su pantalla de Nutrición, por tipo de día.',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
          )
        else ...[
          Wrap(spacing: 22, runSpacing: 8, children: [
            for (final e in _kindNames.entries)
              if ((days[e.key] as List?)?.isNotEmpty == true) StatBlock(value: '${(days[e.key] as List).length}', unit: 'comidas', label: e.value),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              ['Por ${(plan?['coach'] as Map?)?['name'] ?? 'el coach'}', if (plan?['updatedAt'] != null) timeAgo(plan!['updatedAt']), if (notes.isNotEmpty) notes].join(' · '),
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
          ),
        ],
      ]),
    );
  }
}
