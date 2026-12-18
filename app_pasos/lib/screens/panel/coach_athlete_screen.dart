import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../body/body_widgets.dart';
import '../run_features/plan_screen.dart' show planTypeIcon, withGym;
import '../run_features/rf_common.dart';
import 'coach_athlete_extras.dart';
import 'payment_receipt.dart';
import 'coach_panel_screen.dart' show adherenceColor, pctLabel, riskColor, riskLabel, daysAgoLabel;
import 'session_comments.dart';

// Detalle de un atleta para el coach (Sprint 7): sus sesiones de las últimas
// 3 semanas y las próximas 2 con el origen de cada una (app, GPX, Strava o
// marcada a mano), comentarios por sesión y sus ritmos.
// Backend: GET /clubs/:id/groups/:gid/athletes/:uid. Ver docs/PANEL.md.

const _statusLabel = {'done': 'Hecha', 'missed': 'Sin hacer', 'before': 'Antes de empezar', 'today': 'Hoy', 'upcoming': 'Próxima'};

Color _statusColor(String? s) => switch (s) {
      'done' => AppTheme.tertiary,
      'missed' => AppTheme.error,
      'today' => AppTheme.primary,
      _ => AppTheme.grey,
    };

class CoachAthleteScreen extends StatefulWidget {
  final String clubId;
  final String groupId;

  /// Fila del panel (GET …/athletes): carga, cumplimiento y avisos.
  final Map row;
  const CoachAthleteScreen({super.key, required this.clubId, required this.groupId, required this.row});

  @override
  State<CoachAthleteScreen> createState() => _CoachAthleteScreenState();
}

class _CoachAthleteScreenState extends State<CoachAthleteScreen> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();
  final _api = RunFeaturesApi.instance;

  String get _uid => (widget.row['user'] as Map)['_id'].toString();
  String get _base => '/clubs/${widget.clubId}/groups/${widget.groupId}/athletes/$_uid';

  Future<Map<String, dynamic>> _load() => _api.get(_base, {'tz': '${RunFeaturesApi.tzOffsetMin}'});

  Future<void> _comments(Map s, String name) async {
    final day = s['date'].toString();
    final sent = await showSessionComments(
      context,
      title: '${weekdayShort[DateTime.parse(day).weekday - 1]} ${fmtDay(day)} · ${s['title'] ?? s['name'] ?? 'Entreno'}',
      subtitle: 'Lo verá $name en su plan',
      initial: () async => (s['comments'] as List? ?? const []).cast<Map>(),
      send: (t) async => (await _api.post('$_base/comments', {'date': day, 'text': t}))['comment'] as Map,
      hint: 'Ej.: Buen ritmo. El jueves, más suave.',
    );
    if (sent) _key.currentState?.reload();
  }

  Future<void> _editPaces(Map? current, Map? suggested) async {
    String fmt(num? sec) => sec == null ? '' : '${sec ~/ 60}:${(sec % 60).round().toString().padLeft(2, '0')}';
    final c = {
      for (final k in ['easyFrom', 'easyTo', 'marathon', 'threshold', 'interval']) k: TextEditingController(text: fmt(current?[k] as num?)),
    };
    final note = TextEditingController(text: current?['note']?.toString() ?? '');
    Widget field(String k, String label) => SizedBox(
          width: 120,
          child: TextField(controller: c[k], keyboardType: TextInputType.datetime, decoration: InputDecoration(labelText: label, hintText: '5:45', suffixText: '/km')),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Ritmos del atleta'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('min:seg por km. Se muestran en cada sesión de su plan según el tipo.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
            const SizedBox(height: 8),
            Wrap(spacing: 12, runSpacing: 8, children: [
              field('easyFrom', 'Suave desde'),
              field('easyTo', 'Suave hasta'),
              field('threshold', 'Umbral / tempo'),
              field('interval', 'Series'),
              field('marathon', 'Ritmo carrera'),
            ]),
            TextField(controller: note, maxLength: 200, decoration: const InputDecoration(labelText: 'Nota (opcional)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true) return;
    await _act(() => _api.put('$_base/paces', {for (final e in c.entries) e.key: e.value.text.trim(), 'note': note.text.trim()}), 'Ritmos guardados');
  }

  Future<void> _act(Future<Object?> Function() f, String done) async {
    try {
      await f();
      if (mounted) rfSnack(context, done);
      _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.row['user'] as Map)['name'].toString();
    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        actions: [
          IconButton(tooltip: 'Constancia de pago', icon: const Icon(Icons.receipt_long_outlined), onPressed: () => showPaymentReceiptDialog(context, payerName: name)),
        ],
      ),
      body: LoadBuilder<Map<String, dynamic>>(
        key: _key,
        load: _load,
        builder: (context, d, reload) {
          final sessions = (d['sessions'] as List? ?? const []).cast<Map>();
          final extra = (d['extra'] as List? ?? const []).cast<Map>();
          final loose = (d['looseComments'] as List? ?? const []).cast<Map>();
          return RefreshIndicator(
            onRefresh: () async => reload(),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                  children: [
                    _header(d),
                    const SizedBox(height: 12),
                    _pacesCard(d['paces'] as Map?, d['suggested'] as Map?),
                    if (d['nutrition'] != null) ...[
                      const SizedBox(height: 8),
                      CoachNutritionCard(base: _base, nutrition: d['nutrition'] as Map, athleteName: name.split(' ').first, onChanged: reload),
                    ],
                    if (d['changeRequests'] != null)
                      ChangeRequestsSection(
                        base: _base,
                        requests: (d['changeRequests'] as List).cast<Map>(),
                        quota: d['changeQuota'] as Map?,
                        sessions: sessions,
                        athleteName: name.split(' ').first,
                        onChanged: reload,
                      ),
                    if (d['body'] != null) ..._bodySection(d['body'] as Map),
                    SectionLabel('Sesiones', trailing: Text('${fmtDay(d['from'])} – ${fmtDay(d['to'])}', style: AppTheme.mono(color: AppTheme.grey))),
                    if (sessions.isEmpty)
                      RfEmpty(icon: Icons.event_busy_outlined, title: 'Sin sesiones en estas semanas', subtitle: d['planName'] == null ? 'No tiene un plan activo.' : 'Su plan no tiene sesiones en este rango.')
                    else
                      for (final s in sessions) _sessionRow(s, name, d['today'].toString()),
                    if (extra.isNotEmpty) ...[
                      const SectionLabel('Entrenos fuera del plan'),
                      for (final e in extra) _extraRow(e, name),
                    ],
                    if (loose.isNotEmpty) ...[
                      const SectionLabel('Otros comentarios'),
                      for (final c in loose) CommentBubble(comment: c),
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

  Widget _header(Map d) {
    final r = widget.row;
    final load = r['load'] as Map;
    final c = r['compliance'] as Map?;
    final risk = load['risk'] as Map;
    final synced = d['stravaSyncedAt'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
        d['planName'] == null ? 'Sin plan activo' : '${d['planName']}${d['following'] == true ? ' · sigue el plan del grupo' : ' · plan propio'}',
        style: AppTheme.bodySmall.copyWith(color: d['following'] == true ? AppTheme.tertiary : AppTheme.grey),
      ),
      Text(
        d['hasStrava'] == true ? 'Strava conectado${synced != null ? ' · al día ${timeAgo(synced)}' : ''}' : 'Sin Strava: cuentan sus carreras de la app, .gpx y las marcadas a mano',
        style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 22, runSpacing: 10, children: [
        StatBlock(value: pctLabel(c?['adherence14'] as num?), label: 'cumplimiento 14 d', color: adherenceColor(c?['adherence14'] as num?)),
        StatBlock(value: c == null ? '—' : '${c['weekDoneKm']}/${c['weekPlannedKm']}', unit: 'km', label: 'plan esta semana'),
        StatBlock(value: (load['km28'] as num).toStringAsFixed(0), unit: 'km', label: '28 días'),
        StatBlock(value: load['avgPace'] == null ? '—' : fmtPaceMin(load['avgPace'] as num), label: 'ritmo medio'),
        StatBlock(value: riskLabel(risk['level'] as String?), label: 'riesgo${risk['acwr'] != null ? ' · ACWR ${risk['acwr']}' : ''}', color: riskColor(risk['level'] as String?)),
        StatBlock(value: daysAgoLabel(load['daysSinceRun'] as int?), label: 'última carrera'),
      ]),
    ]);
  }

  // Peso y medidas: solo si el atleta lo compartió (Sprint 8, opt-in).
  List<Widget> _bodySection(Map body) {
    final summary = body['summary'] as Map;
    final entries = (body['entries'] as List? ?? const []).cast<Map>();
    final measures = (summary['measures'] as List? ?? const []).cast<Map>();
    return [
      SectionLabel('Peso', trailing: Text('90 días', style: AppTheme.mono(color: AppTheme.grey))),
      RfCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          BodyStatsRow(summary: summary),
          const SizedBox(height: 12),
          BodyTrendChart(entries: entries, goalKg: (body['profile'] as Map?)?['goalWeightKg'] as num?, height: 160),
          if (summary['warning'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('⚠️ ${summary['warning']}', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
            ),
        ]),
      ),
      if (summary['goal'] != null) ...[const SizedBox(height: 8), BodyGoalCard(goal: summary['goal'] as Map)],
      if (measures.isNotEmpty) ...[const SizedBox(height: 8), BodyMeasuresList(measures: measures)],
    ];
  }

  Widget _pacesCard(Map? p, Map? suggested) {
    final labels = (p?['labels'] as Map?) ?? const {};
    String l(String k) => labels[k]?.toString() ?? '—';
    return RfCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('🎯 Ritmos', style: AppTheme.titleMedium)),
          if (suggested != null)
            TextButton(
              onPressed: () => _act(() => _api.put('$_base/paces', {'suggested': true}), 'Ritmos sugeridos aplicados'),
              child: Text('Usar sugeridos (VDOT ${suggested['vdot']})'),
            ),
          TextButton.icon(onPressed: () => _editPaces(p, suggested), icon: const Icon(Icons.edit, size: 16), label: Text(p == null ? 'Poner' : 'Editar')),
          if (p != null)
            IconButton(
              tooltip: 'Quitar ritmos',
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => _act(() => _api.delete('$_base/paces'), 'Ritmos quitados'),
            ),
        ]),
        if (p == null)
          Text(
            suggested == null
                ? 'Aún no tiene ritmos. Necesita una carrera de 3 km o más en los últimos 90 días para sugerirlos, o ponlos tú.'
                : 'Aún no tiene ritmos. Sugeridos con su ${(suggested['basedOn'] as Map)['km']} km del ${fmtDay((suggested['basedOn'] as Map)['date'])}.',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
          )
        else ...[
          Wrap(spacing: 22, runSpacing: 8, children: [
            StatBlock(value: l('easy'), unit: '/km', label: 'suave y fondo'),
            StatBlock(value: l('threshold'), unit: '/km', label: 'umbral / tempo'),
            StatBlock(value: l('interval'), unit: '/km', label: 'series'),
            StatBlock(value: l('marathon'), unit: '/km', label: 'ritmo carrera'),
          ]),
          if ((p['note'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(p['note'].toString(), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))),
        ],
      ]),
    );
  }

  Widget _sessionRow(Map s, String name, String today) {
    final comments = (s['comments'] as List? ?? const []).cast<Map>();
    final status = s['status']?.toString();
    final km = s['distanceKm'];
    final done = status == 'done';
    final detail = [
      if (done) '${s['sourceLabel']}${s['doneKm'] != null ? ' · ${s['doneKm']} km' : ''}${s['durationSec'] != null ? ' · ${fmtSec(s['durationSec'] as num)}' : ''}',
      if (!done && s['pace'] != null) '🎯 ${s['pace']}',
      if (!done) withGym(s, s['description']?.toString() ?? ''),
    ].where((x) => x.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RfCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        color: status == 'today' ? AppTheme.primary.withValues(alpha: 0.08) : null,
        onTap: () => _comments(s, name),
        child: Row(children: [
          SizedBox(
            width: 52,
            child: Column(children: [
              Text(weekdayShort[DateTime.parse(s['date'].toString()).weekday - 1], style: AppTheme.mono(size: 11, color: AppTheme.grey)),
              Text(s['date'].toString().substring(8), style: AppTheme.mono(size: 18, weight: FontWeight.w700)),
            ]),
          ),
          Text(planTypeIcon[s['type']] ?? '🏃', style: const TextStyle(fontSize: 18)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${s['title']}${km != null ? ' · $km km' : ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
              if (detail.isNotEmpty) Text(detail, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey), maxLines: 2, overflow: TextOverflow.ellipsis),
              if (comments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '💬 ${comments.last['fromCoach'] == true ? 'Tú' : name.split(' ').first}: ${comments.last['text']}${comments.length > 1 ? '  (+${comments.length - 1})' : ''}',
                    style: AppTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(border: Border.all(color: _statusColor(status)), borderRadius: BorderRadius.circular(AppTheme.radiusSmall)),
            child: Text(_statusLabel[status] ?? '', style: AppTheme.mono(size: 11, color: _statusColor(status))),
          ),
          IconButton(tooltip: 'Comentar', icon: Icon(comments.isEmpty ? Icons.add_comment_outlined : Icons.comment, size: 20), onPressed: () => _comments(s, name)),
        ]),
      ),
    );
  }

  Widget _extraRow(Map e, String name) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RfCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        onTap: () => _comments({...e, 'title': e['name'] ?? 'Entreno', 'comments': const []}, name),
        child: Row(children: [
          SizedBox(width: 52, child: Text(fmtDay(e['date']), style: AppTheme.mono(size: 12, color: AppTheme.grey))),
          const Text('➕', style: TextStyle(fontSize: 16)),
          const SizedBox(width: 10),
          Expanded(child: Text('${(e['name'] ?? '').toString().isEmpty ? 'Entreno libre' : e['name']} · ${e['km']} km · ${e['sourceLabel']}')),
          const Icon(Icons.add_comment_outlined, size: 20),
        ]),
      ),
    );
  }
}
