import 'package:flutter/material.dart';

import '../../config/breakpoints.dart';
import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../import/smart_import_screen.dart';
import '../run_features/rf_common.dart';

// Panel del coach (fase 4): grupos de entrenamiento del club, su plan y la
// carga + cumplimiento de cada atleta. Backend: routes/clubGroups.js.
// Ver docs/PANEL.md.

String riskLabel(String? level) => const {'high': 'Alto', 'moderate': 'Moderado', 'low': 'Bajo'}[level] ?? '—';

Color riskColor(String? level) => switch (level) {
      'high' => AppTheme.error,
      'moderate' => AppTheme.gold,
      'low' => AppTheme.tertiary,
      _ => AppTheme.grey,
    };

Color adherenceColor(num? pct) {
  if (pct == null) return AppTheme.grey;
  if (pct >= 80) return AppTheme.tertiary;
  if (pct >= 60) return AppTheme.gold;
  return AppTheme.error;
}

String daysAgoLabel(int? days) {
  if (days == null) return 'Sin carreras';
  if (days == 0) return 'Hoy';
  if (days == 1) return 'Ayer';
  return 'Hace $days días';
}

String pctLabel(num? pct) => pct == null ? '—' : '$pct %';

/// Crea un grupo en el club. Devuelve el grupo creado o null.
Future<Map<String, dynamic>?> createGroupDialog(BuildContext context, String clubId) async {
  final name = TextEditingController();
  final desc = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Nuevo grupo de entrenamiento'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, maxLength: 40, decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Maratón Lima 2027')),
          TextField(controller: desc, maxLength: 300, maxLines: 2, decoration: const InputDecoration(labelText: 'Descripción (opcional)', hintText: 'Para quién es, días de entreno…')),
          Text('Serás su coach. Los miembros del club se unen desde el club y, al hacerlo, comparten contigo su carga y su cumplimiento del plan.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Crear')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return null;
  try {
    final r = await RunFeaturesApi.instance.post('/clubs/$clubId/groups', {'name': name.text.trim(), 'description': desc.text.trim()});
    return (r['group'] as Map).cast<String, dynamic>();
  } catch (e) {
    if (context.mounted) rfSnack(context, rfError(e));
    return null;
  }
}

/// Pestaña de escritorio "Panel del coach": mis grupos (de todos mis clubes)
/// y el panel del elegido al lado.
class CoachHomeScreen extends StatefulWidget {
  final bool embedded;
  const CoachHomeScreen({super.key, this.embedded = false});

  @override
  State<CoachHomeScreen> createState() => _CoachHomeScreenState();
}

class _CoachHomeScreenState extends State<CoachHomeScreen> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();
  String? _selected;

  Future<Map<String, dynamic>> _load() => RunFeaturesApi.instance.get('/clubs/coaching');

  Future<void> _create(String clubId) async {
    final g = await createGroupDialog(context, clubId);
    if (g == null) return;
    setState(() => _selected = g['_id'].toString());
    _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final body = LoadBuilder<Map<String, dynamic>>(
      key: _key,
      load: _load,
      builder: (context, data, reload) {
        final groups = (data['groups'] as List? ?? const []).cast<Map>();
        final clubs = (data['clubs'] as List? ?? const []).cast<Map>();
        if (groups.isEmpty) {
          return ListView(padding: const EdgeInsets.all(24), children: [
            RfEmpty(
              icon: Icons.assignment_ind_outlined,
              title: 'Aún no diriges grupos',
              subtitle: clubs.isEmpty
                  ? 'Los organizadores de un club crean grupos de entrenamiento (p. ej. «Maratón 2027») y nombran a sus coaches.'
                  : 'Crea un grupo, sube su plan con tu IA y sigue la carga y el cumplimiento de cada atleta.',
            ),
            for (final c in clubs)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(onPressed: () => _create(c['_id'].toString()), icon: const Icon(Icons.add), label: Text('Crear grupo en ${c['name']}')),
                ),
              ),
          ]);
        }
        final wide = MediaQuery.sizeOf(context).width >= Breakpoints.wide;
        final selected = groups.firstWhere((g) => g['_id'] == _selected, orElse: () => groups.first);
        final list = ListView(
          padding: const EdgeInsets.all(12),
          children: [
            const SectionLabel('Mis grupos'),
            for (final g in groups)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: RfCard(
                  color: wide && g == selected ? AppTheme.primary.withValues(alpha: 0.12) : null,
                  onTap: () {
                    if (wide) {
                      setState(() => _selected = g['_id'].toString());
                    } else {
                      pushScreen(context, CoachGroupScreen(clubId: g['club'].toString(), groupId: g['_id'].toString(), title: g['name'].toString()));
                    }
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(g['name'].toString(), style: AppTheme.titleMedium),
                    Text('${g['clubName']} · ${g['memberCount']} atleta${g['memberCount'] == 1 ? '' : 's'}', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                    if ((g['planName'] ?? '').toString().isNotEmpty)
                      Text('📅 ${g['planName']}${g['raceDate'] != null ? ' · ${fmtDay(g['raceDate'])}' : ''}', style: AppTheme.bodySmall),
                  ]),
                ),
              ),
            for (final c in clubs)
              TextButton.icon(onPressed: () => _create(c['_id'].toString()), icon: const Icon(Icons.add, size: 18), label: Text('Nuevo grupo en ${c['name']}')),
          ],
        );
        if (!wide) return list;
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: 320, child: list),
          const VerticalDivider(width: 1),
          Expanded(
            child: CoachGroupPanel(
              key: ValueKey(selected['_id']),
              clubId: selected['club'].toString(),
              groupId: selected['_id'].toString(),
              onChanged: reload,
            ),
          ),
        ]);
      },
    );
    return Scaffold(appBar: AppBar(title: const Text('Panel del coach')), body: body);
  }
}

class CoachGroupScreen extends StatelessWidget {
  final String clubId;
  final String groupId;
  final String title;
  const CoachGroupScreen({super.key, required this.clubId, required this.groupId, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: Text(title)), body: CoachGroupPanel(clubId: clubId, groupId: groupId));
  }
}

/// Panel de un grupo: resumen, plan, coaches y tabla de atletas.
class CoachGroupPanel extends StatefulWidget {
  final String clubId;
  final String groupId;
  final VoidCallback? onChanged;
  const CoachGroupPanel({super.key, required this.clubId, required this.groupId, this.onChanged});

  @override
  State<CoachGroupPanel> createState() => _CoachGroupPanelState();
}

class _CoachGroupPanelState extends State<CoachGroupPanel> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();

  String get _base => '/clubs/${widget.clubId}/groups/${widget.groupId}';

  Future<Map<String, dynamic>> _load() => RunFeaturesApi.instance.get('$_base/athletes', {'tz': '${RunFeaturesApi.tzOffsetMin}'});

  void _changed() {
    _key.currentState?.reload();
    widget.onChanged?.call();
  }

  Future<void> _uploadPlan(Map group) async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => SmartImportScreen(group: GroupPlanTarget(clubId: widget.clubId, groupId: widget.groupId, groupName: group['name'].toString()))),
    );
    if (ok == true) _changed();
  }

  Future<bool> _confirm(String title, String text, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await action();
      if (mounted) rfSnack(context, done);
      _changed();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  Future<void> _menu(String v, Map group) async {
    final api = RunFeaturesApi.instance;
    switch (v) {
      case 'coach':
        await _pickCoach(group);
      case 'removePlan':
        if (await _confirm('Quitar el plan del grupo', 'Los atletas conservan su copia, pero ya no se actualizará.', 'Quitar')) {
          await _run(() => api.delete('$_base/plan'), 'Plan quitado');
        }
      case 'delete':
        if (await _confirm('Borrar «${group['name']}»', 'Los atletas conservan su plan. No se puede deshacer.', 'Borrar')) {
          try {
            await api.delete(_base);
            if (!mounted) return;
            rfSnack(context, 'Grupo borrado');
            widget.onChanged?.call();
            if (Navigator.canPop(context) && widget.onChanged == null) Navigator.pop(context);
          } catch (e) {
            if (mounted) rfSnack(context, rfError(e));
          }
        }
    }
  }

  Future<void> _pickCoach(Map group) async {
    final coaches = (group['coaches'] as List? ?? const []).map((c) => (c as Map)['_id'].toString()).toSet();
    Map<String, dynamic> data;
    try {
      data = await RunFeaturesApi.instance.clubMembers(widget.clubId);
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
      return;
    }
    if (!mounted) return;
    final members = (data['members'] as List? ?? const []).cast<Map>();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (sheet) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Coaches del grupo', style: TextStyle(fontWeight: FontWeight.w700))),
          for (final m in members)
            CheckboxListTile(
              value: coaches.contains(m['_id'].toString()),
              title: Text(m['name'].toString()),
              subtitle: Text(m['role'] == 'member' ? 'Miembro' : 'Organizador'),
              onChanged: (v) {
                Navigator.pop(sheet);
                _run(
                  () => RunFeaturesApi.instance.put('$_base/coaches/${m['_id']}', {'coach': v == true}),
                  v == true ? '${m['name']} ahora es coach del grupo' : '${m['name']} ya no es coach',
                );
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LoadBuilder<Map<String, dynamic>>(
      key: _key,
      load: _load,
      builder: (context, data, reload) {
        final group = (data['group'] as Map).cast<String, dynamic>();
        final summary = (data['summary'] as Map).cast<String, dynamic>();
        final athletes = (data['athletes'] as List? ?? const []).cast<Map>();
        final canManageClub = data['canManage'] == true;
        final plan = group['plan'] as Map?;
        final coaches = (group['coaches'] as List? ?? const []).map((c) => (c as Map)['name']).join(', ');
        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(group['name'].toString(), style: AppTheme.titleLarge),
                    if ((group['description'] ?? '').toString().isNotEmpty) Text(group['description'].toString(), style: AppTheme.bodySmall),
                    Text('Coach${coaches.contains(',') ? 'es' : ''}: $coaches', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                  ]),
                ),
                FilledButton.icon(
                  onPressed: () => _uploadPlan(group),
                  icon: const Icon(Icons.auto_awesome, size: 18),
                  label: Text(plan == null ? 'Subir plan' : 'Actualizar plan'),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) => _menu(v, group),
                  itemBuilder: (_) => [
                    if (canManageClub) const PopupMenuItem(value: 'coach', child: Text('Coaches del grupo')),
                    if (plan != null) const PopupMenuItem(value: 'removePlan', child: Text('Quitar plan')),
                    if (canManageClub) const PopupMenuItem(value: 'delete', child: Text('Borrar grupo', style: TextStyle(color: AppTheme.error))),
                  ],
                ),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 24, runSpacing: 12, children: [
                StatBlock(value: '${summary['athletes']}', label: 'atletas'),
                StatBlock(value: '${summary['following']}', label: 'siguen el plan'),
                StatBlock(value: pctLabel(summary['avgAdherence14'] as num?), label: 'cumplimiento 14 d', color: adherenceColor(summary['avgAdherence14'] as num?)),
                StatBlock(value: (summary['weekKm'] as num? ?? 0).toStringAsFixed(0), unit: 'km', label: 'esta semana'),
                StatBlock(value: '${summary['atRisk']}', label: 'en riesgo', color: (summary['atRisk'] as int? ?? 0) > 0 ? AppTheme.gold : AppTheme.white),
              ]),
              const SizedBox(height: 16),
              _planCard(plan),
              SectionLabel('Atletas', trailing: Text('${athletes.length}', style: AppTheme.mono(color: AppTheme.grey))),
              if (athletes.isEmpty)
                RfEmpty(
                  icon: Icons.group_add_outlined,
                  title: 'Aún no hay atletas',
                  subtitle: 'Los miembros del club se unen desde el club → Grupos de entrenamiento. Al unirse comparten contigo su carga y su cumplimiento.',
                )
              else
                LayoutBuilder(
                  builder: (context, c) => c.maxWidth >= Breakpoints.content
                      ? _athletesTable(athletes)
                      : Column(children: [for (final a in athletes) _athleteCard(a)]),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _planCard(Map? plan) {
    if (plan == null) {
      return RfCard(
        color: AppTheme.primary.withValues(alpha: 0.08),
        child: Text(
          'Sube el plan del grupo: copias un prompt, se lo das a tu IA junto con tu plan (hoja, PDF o foto) y pegas la respuesta. '
          'Cada atleta elige seguirlo y, cuando lo actualices, le llegan los cambios.',
          style: AppTheme.bodySmall,
        ),
      );
    }
    final updated = parseDate(plan['updatedAt']);
    return RfCard(
      child: Row(children: [
        const Text('📅', style: TextStyle(fontSize: 22)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((plan['raceName'] ?? '').toString().isNotEmpty ? plan['raceName'].toString() : 'Plan del grupo', style: AppTheme.titleMedium),
            Text(
              '${plan['count']} sesiones · ${plan['totalKm']} km · del ${fmtDay(plan['startDate'])} al ${fmtDay(plan['raceDate'])}'
              '${updated != null ? ' · actualizado ${timeAgo(updated)}' : ''}',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _spark(List weekly) {
    final kms = weekly.map((w) => ((w as Map)['km'] as num? ?? 0).toDouble()).toList();
    final max = kms.fold<double>(1, (a, b) => b > a ? b : a);
    return Tooltip(
      message: kms.map((k) => k.toStringAsFixed(0)).join(' · '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < kms.length; i++)
            Container(
              width: 7,
              height: 2 + 22 * kms[i] / max,
              margin: const EdgeInsets.only(right: 2),
              color: i == kms.length - 1 ? AppTheme.primary : AppTheme.grey.withValues(alpha: 0.6),
            ),
        ],
      ),
    );
  }

  Widget _alerts(List alerts) {
    if (alerts.isEmpty) return Text('Todo en orden', style: AppTheme.bodySmall.copyWith(color: AppTheme.tertiary));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      for (final a in alerts.cast<Map>().take(2))
        Text(
          a['text'].toString(),
          style: AppTheme.bodySmall.copyWith(color: a['level'] == 'high' ? AppTheme.error : a['level'] == 'moderate' ? AppTheme.gold : AppTheme.grey),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
    ]);
  }

  Widget _athletesTable(List<Map> athletes) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columnSpacing: 22,
        dataRowMinHeight: 52,
        dataRowMaxHeight: 64,
        columns: const [
          DataColumn(label: Text('Atleta')),
          DataColumn(label: Text('Avisos')),
          DataColumn(label: Text('6 semanas')),
          DataColumn(label: Text('Semana'), numeric: true),
          DataColumn(label: Text('Riesgo')),
          DataColumn(label: Text('Cumpl. 14 d'), numeric: true),
          DataColumn(label: Text('Plan semana')),
          DataColumn(label: Text('Última')),
        ],
        rows: [
          for (final a in athletes)
            DataRow(
              onSelectChanged: (_) => _athleteSheet(a),
              cells: [
                DataCell(Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text((a['user'] as Map)['name'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(a['planName']?.toString() ?? 'Sin plan', style: AppTheme.bodySmall.copyWith(color: a['following'] == true ? AppTheme.tertiary : AppTheme.grey)),
                ])),
                DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240), child: _alerts(a['alerts'] as List))),
                DataCell(_spark((a['load'] as Map)['weekly'] as List)),
                DataCell(Text(fmtKm((((a['load'] as Map)['weekly'] as List).last as Map)['km'] as num, decimals: 1), style: AppTheme.mono())),
                DataCell(_riskCell(a['load'] as Map)),
                DataCell(Text(pctLabel((a['compliance'] as Map?)?['adherence14'] as num?), style: AppTheme.mono(color: adherenceColor((a['compliance'] as Map?)?['adherence14'] as num?)))),
                DataCell(Text(_weekPlan(a['compliance'] as Map?), style: AppTheme.mono())),
                DataCell(Text(daysAgoLabel((a['load'] as Map)['daysSinceRun'] as int?))),
              ],
            ),
        ],
      ),
    );
  }

  String _weekPlan(Map? c) => c == null ? '—' : '${c['weekDoneKm']} / ${c['weekPlannedKm']} km';

  Widget _riskCell(Map load) {
    final risk = load['risk'] as Map;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 8, height: 8, color: riskColor(risk['level'] as String?)),
      const SizedBox(width: 6),
      Text(riskLabel(risk['level'] as String?)),
      if (risk['acwr'] != null) Text('  ${risk['acwr']}', style: AppTheme.mono(size: 12, color: AppTheme.grey)),
    ]);
  }

  Widget _athleteCard(Map a) {
    final load = a['load'] as Map;
    final c = a['compliance'] as Map?;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RfCard(
        onTap: () => _athleteSheet(a),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text((a['user'] as Map)['name'].toString(), style: AppTheme.titleMedium)),
            _spark(load['weekly'] as List),
          ]),
          const SizedBox(height: 4),
          _alerts(a['alerts'] as List),
          const SizedBox(height: 6),
          Wrap(spacing: 14, runSpacing: 4, children: [
            _riskCell(load),
            Text('Cumpl. ${pctLabel(c?['adherence14'] as num?)}', style: AppTheme.bodySmall.copyWith(color: adherenceColor(c?['adherence14'] as num?))),
            Text('Semana ${_weekPlan(c)}', style: AppTheme.bodySmall),
            Text(daysAgoLabel(load['daysSinceRun'] as int?), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          ]),
        ]),
      ),
    );
  }

  void _athleteSheet(Map a) {
    final load = a['load'] as Map;
    final c = a['compliance'] as Map?;
    final risk = load['risk'] as Map;
    final weekly = (load['weekly'] as List).cast<Map>();
    final maxKm = weekly.fold<double>(1, (m, w) => (w['km'] as num).toDouble() > m ? (w['km'] as num).toDouble() : m);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((a['user'] as Map)['name'].toString(), style: AppTheme.titleLarge),
            Text(a['planName']?.toString() ?? 'Sin plan activo', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
            const SizedBox(height: 12),
            _alerts(a['alerts'] as List),
            const SectionLabel('Carga (km por semana)'),
            SizedBox(
              height: 90,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final w in weekly)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                        Text((w['km'] as num).toStringAsFixed(0), style: AppTheme.mono(size: 11)),
                        const SizedBox(height: 2),
                        Container(height: 2 + 50 * (w['km'] as num) / maxKm, color: w == weekly.last ? AppTheme.primary : AppTheme.grey.withValues(alpha: 0.6)),
                        const SizedBox(height: 2),
                        Text(fmtDay(w['weekStart']), style: AppTheme.bodySmall.copyWith(fontSize: 10, color: AppTheme.grey)),
                      ]),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 22, runSpacing: 10, children: [
              StatBlock(value: (load['km28'] as num).toStringAsFixed(0), unit: 'km', label: '28 días'),
              StatBlock(value: load['avgPace'] == null ? '—' : fmtPaceMin(load['avgPace'] as num), label: 'ritmo medio'),
              StatBlock(value: risk['acwr']?.toString() ?? '—', label: 'ACWR', color: riskColor(risk['level'] as String?)),
              StatBlock(value: ((risk['acuteKm'] as num?) ?? 0).toStringAsFixed(1), unit: 'km', label: '7 días'),
            ]),
            if (c != null) ...[
              const SectionLabel('Plan'),
              Wrap(spacing: 22, runSpacing: 10, children: [
                StatBlock(value: pctLabel(c['adherence'] as num?), label: 'cumplimiento total', color: adherenceColor(c['adherence'] as num?)),
                StatBlock(value: pctLabel(c['adherence14'] as num?), label: 'últimos 14 días', color: adherenceColor(c['adherence14'] as num?)),
                StatBlock(value: '${c['done']}/${c['due']}', label: 'sesiones hechas'),
                StatBlock(value: _weekPlan(c), label: 'esta semana'),
              ]),
              const SizedBox(height: 8),
              if (c['next'] != null)
                Text('Próxima: ${fmtDay((c['next'] as Map)['date'])} · ${(c['next'] as Map)['title']} ${(c['next'] as Map)['distanceKm']} km', style: AppTheme.bodySmall),
              if (c['lastMissed'] != null)
                Text('Última sin hacer: ${fmtDay((c['lastMissed'] as Map)['date'])} · ${(c['lastMissed'] as Map)['title']}', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Grupos de entrenamiento dentro del detalle del club: unirse, seguir el
/// plan del grupo y (coaches) abrir el panel.
class ClubGroupsCard extends StatefulWidget {
  final String clubId;
  const ClubGroupsCard({super.key, required this.clubId});

  @override
  State<ClubGroupsCard> createState() => _ClubGroupsCardState();
}

class _ClubGroupsCardState extends State<ClubGroupsCard> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();
  String get _base => '/clubs/${widget.clubId}/groups';

  Future<void> _act(Future<void> Function() action, String done) async {
    try {
      await action();
      if (mounted) rfSnack(context, done);
      _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  Future<bool> _confirm(String title, String text, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _join(Map g) async {
    if (!await _confirm('Unirte a ${g['name']}', 'Los coaches del grupo verán tus km, tu carga y cuánto cumples del plan. Puedes salir cuando quieras.', 'Unirme')) return;
    await _act(() => RunFeaturesApi.instance.post('$_base/${g['_id']}/join'), 'Te uniste a ${g['name']}');
  }

  Future<void> _follow(Map g) async {
    if (!await _confirm('Seguir el plan de ${g['name']}', 'Reemplaza tu plan actual. Cuando el coach lo actualice, te llegan los cambios y se conserva lo que ya hiciste.', 'Seguir plan')) return;
    await _act(() => RunFeaturesApi.instance.post('$_base/${g['_id']}/plan/follow', {'tzOffsetMin': RunFeaturesApi.tzOffsetMin}), '📋 Ahora sigues el plan de ${g['name']}');
  }

  Future<void> _leave(Map g) async {
    if (!await _confirm('Salir de ${g['name']}', 'Tu plan se queda, pero ya no recibirá los cambios del coach.', 'Salir')) return;
    await _act(() => RunFeaturesApi.instance.post('$_base/${g['_id']}/leave'), 'Saliste de ${g['name']}');
  }

  @override
  Widget build(BuildContext context) {
    return LoadBuilder<Map<String, dynamic>>(
      key: _key,
      load: () => RunFeaturesApi.instance.get(_base),
      builder: (context, data, reload) {
        final groups = (data['groups'] as List? ?? const []).cast<Map>();
        final canManage = data['canManage'] == true;
        if (groups.isEmpty && !canManage) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RfSectionTitle(
            '🎯 Grupos de entrenamiento',
            trailing: canManage
                ? TextButton.icon(
                    onPressed: () async {
                      if (await createGroupDialog(context, widget.clubId) != null) reload();
                    },
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Nuevo'),
                  )
                : null,
          ),
          if (groups.isEmpty)
            Text('Crea grupos (p. ej. «Maratón 2027», «Principiantes 10K»), sube su plan y sigue a cada atleta.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          for (final g in groups) _groupTile(g),
        ]);
      },
    );
  }

  Widget _groupTile(Map g) {
    final plan = g['plan'] as Map?;
    final coaches = (g['coaches'] as List? ?? const []).map((c) => (c as Map)['name'] ?? '').where((n) => n.toString().isNotEmpty).join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RfCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(g['name'].toString(), style: AppTheme.titleMedium)),
            if (g['following'] == true)
              Text('Sigues su plan', style: AppTheme.bodySmall.copyWith(color: AppTheme.tertiary))
            else if (g['isMember'] == true)
              Text('Eres parte', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          ]),
          Text('${g['memberCount']} atleta${g['memberCount'] == 1 ? '' : 's'}${coaches.isNotEmpty ? ' · coach: $coaches' : ''}', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          if ((g['description'] ?? '').toString().isNotEmpty) Text(g['description'].toString(), style: AppTheme.bodySmall),
          if (plan != null)
            Text('📅 ${(plan['raceName'] ?? '').toString().isNotEmpty ? plan['raceName'] : 'Plan'} · ${plan['count']} sesiones hasta el ${fmtDay(plan['raceDate'])}', style: AppTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (g['canCoach'] == true)
              FilledButton.icon(
                onPressed: () async {
                  await pushScreen(context, CoachGroupScreen(clubId: widget.clubId, groupId: g['_id'].toString(), title: g['name'].toString()));
                  _key.currentState?.reload();
                },
                icon: const Icon(Icons.assignment_ind_outlined, size: 18),
                label: const Text('Panel del coach'),
              ),
            if (g['isMember'] != true)
              OutlinedButton(onPressed: () => _join(g), child: const Text('Unirme'))
            else ...[
              if (plan != null && g['following'] != true) OutlinedButton(onPressed: () => _follow(g), child: const Text('Seguir su plan')),
              TextButton(onPressed: () => _leave(g), child: const Text('Salir')),
            ],
          ]),
        ]),
      ),
    );
  }
}
