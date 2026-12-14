import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../services/run_features_api.dart';
import '../../../widgets/ui_kit.dart';
import '../rf_common.dart';

/// "1:02:03" / "45:12" a partir de segundos.
String fmtRaceTime(num? sec) {
  if (sec == null) return '';
  final s = sec.round();
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final ss = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}

const Map<String, String> kResultStatusLabels = {'finished': 'Llegó', 'dnf': 'No terminó', 'dns': 'No largó', 'dq': 'Descalificado'};

/// Resultados de un evento (organizadores): pegar tiempos por dorsal,
/// corregir uno a uno, ver la clasificación por categoría y publicarla en la
/// página del evento. Backend: routes/clubEvents.js (Sprint 6).
class EventResultsScreen extends StatefulWidget {
  final String clubId;
  final String eventId;
  final String title;
  const EventResultsScreen({super.key, required this.clubId, required this.eventId, required this.title});

  @override
  State<EventResultsScreen> createState() => _EventResultsScreenState();
}

class _EventResultsScreenState extends State<EventResultsScreen> {
  final _api = RunFeaturesApi.instance;
  final _text = TextEditingController();
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();
  Map<String, dynamic>? _preview;
  bool _busy = false;
  int _cat = 0;

  String get _base => '/clubs/${widget.clubId}/events/${widget.eventId}';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData('text/plain');
    if (d?.text == null) return;
    _text.text = d!.text!;
    await _upload(preview: true);
  }

  Future<void> _upload({required bool preview}) async {
    if (_text.text.trim().isEmpty) return rfSnack(context, 'Pega los tiempos: dorsal y tiempo por línea');
    setState(() => _busy = true);
    try {
      final r = await _api.put('$_base/results', {'text': _text.text, 'preview': preview});
      if (preview) {
        setState(() => _preview = r);
      } else {
        if (!mounted) return;
        rfSnack(context, '🏁 ${r['saved']} tiempos guardados');
        setState(() => _preview = null);
        _text.clear();
        _key.currentState?.reload();
      }
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _publish(bool on) async {
    try {
      await _api.post('$_base/results/publish', {'published': on});
      if (mounted) rfSnack(context, on ? 'Resultados publicados en la página del evento' : 'Resultados ocultos');
      _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  Future<void> _edit(Map r) async {
    final time = TextEditingController(text: (r['time'] ?? '').toString());
    String status = (r['status'] ?? 'finished').toString();
    final out = await showDialog<Object>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: Text('#${r['bib'] ?? '—'} · ${r['name']}'),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 6, children: [
                for (final s in kResultStatusLabels.entries)
                  ChoiceChip(
                    label: Text(s.value, style: TextStyle(color: status == s.key ? AppTheme.background : null)),
                    selected: status == s.key,
                    onSelected: (_) => setD(() => status = s.key),
                  ),
              ]),
              if (status == 'finished')
                TextField(controller: time, autofocus: true, decoration: const InputDecoration(labelText: 'Tiempo', hintText: '45:12 o 1:02:03')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, 'clear'), child: const Text('Quitar resultado', style: TextStyle(color: AppTheme.error))),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(d, {'status': status, 'time': time.text.trim()}), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (out == null || !mounted) return;
    try {
      await _api.updateRegistration(widget.clubId, widget.eventId, r['_id'].toString(), {'result': out == 'clear' ? null : out});
      _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Resultados · ${widget.title}')),
      body: LoadBuilder<Map<String, dynamic>>(
        key: _key,
        load: () => _api.get('$_base/results'),
        builder: (context, data, reload) {
          final cats = (data['categories'] as List? ?? const []).cast<Map>();
          final pending = (data['pending'] as List? ?? const []).cast<Map>();
          final published = data['publishedAt'] != null;
          if (_cat >= cats.length) _cat = 0;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                children: [
                  Wrap(spacing: 24, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    StatBlock(value: '${data['recorded']}', label: 'con resultado'),
                    StatBlock(value: '${data['total']}', label: 'confirmados'),
                    StatBlock(value: '${pending.length}', label: 'con dorsal sin tiempo', color: pending.isEmpty ? AppTheme.white : AppTheme.gold),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Switch(value: published, onChanged: _publish),
                      Text(published ? 'Publicados en la página' : 'Sin publicar', style: AppTheme.bodySmall),
                    ]),
                  ]),
                  const SizedBox(height: 12),
                  _uploadCard(),
                  if (_preview != null) _previewCard(_preview!),
                  for (final c in cats.isEmpty ? const <Map>[] : [cats[_cat]]) ...[
                    SectionLabel('Clasificación'),
                    if (cats.length > 1)
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (var i = 0; i < cats.length; i++)
                          ChoiceChip(
                            label: Text('${(cats[i]['category'] as Map)['name']} · ${cats[i]['finished']}', style: TextStyle(color: i == _cat ? AppTheme.background : null)),
                            selected: i == _cat,
                            onSelected: (_) => setState(() => _cat = i),
                          ),
                      ]),
                    _table((c['rows'] as List).cast<Map>()),
                  ],
                  if (pending.isNotEmpty) ...[
                    SectionLabel('Sin tiempo (${pending.length})'),
                    Text(pending.map((p) => '#${p['bib']} ${p['name']}').join(' · '), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _uploadCard() {
    return RfCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Cargar tiempos', style: AppTheme.titleMedium),
        Text(
          'Pega la planilla del cronometraje o escríbelos: un dorsal y su tiempo por línea (también DNF, DNS o DQ). Puedes cargar por partes.',
          style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _text,
          minLines: 3,
          maxLines: 8,
          style: AppTheme.mono(size: 12),
          decoration: InputDecoration(
            hintText: '1001  41:30\n1002  45:12\n1003  DNF',
            suffixIcon: IconButton(tooltip: 'Pegar', icon: const Icon(Icons.content_paste), onPressed: _busy ? null : _paste),
          ),
          onChanged: (_) => setState(() => _preview = null),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(onPressed: _busy ? null : () => _upload(preview: true), icon: const Icon(Icons.visibility), label: const Text('Revisar')),
        ),
      ]),
    );
  }

  Widget _previewCard(Map p) {
    final matched = (p['matched'] as List? ?? const []).cast<Map>();
    final unknown = (p['unknown'] as List? ?? const []);
    final skipped = (p['skipped'] as List? ?? const []).cast<Map>();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: RfCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${matched.length} dorsales encontrados', style: AppTheme.titleMedium),
          const SizedBox(height: 6),
          for (final m in matched.take(12))
            Text(
              '#${m['bib']} ${m['name']} · ${m['categoryName']} → ${m['status'] == 'finished' ? m['time'] : kResultStatusLabels[m['status']]}'
              '${m['replaces'] != null ? ' (antes ${m['replaces']})' : ''}',
              style: AppTheme.bodySmall,
            ),
          if (matched.length > 12) Text('… y ${matched.length - 12} más', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          if (unknown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('⚠️ Dorsales sin inscripción confirmada: ${unknown.join(', ')}', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
            ),
          for (final s in skipped.take(5)) Text('⚠️ Línea ${s['line']}: ${s['reason']} — ${s['text']}', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _busy || matched.isEmpty ? null : () => _upload(preview: false),
            icon: const Icon(Icons.check),
            label: Text('Guardar ${matched.length} resultados'),
          ),
        ]),
      ),
    );
  }

  Widget _table(List<Map> rows) {
    if (rows.isEmpty) return Text('Aún no hay tiempos en esta categoría.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columnSpacing: 22,
        columns: const [
          DataColumn(label: Text('Puesto')),
          DataColumn(label: Text('Dorsal')),
          DataColumn(label: Text('Nombre')),
          DataColumn(label: Text('Tiempo')),
          DataColumn(label: Text('Ritmo')),
          DataColumn(label: Text('Género')),
          DataColumn(label: Text('Diferencia')),
        ],
        rows: [
          for (final r in rows)
            DataRow(
              onSelectChanged: (_) => _edit(r),
              cells: [
                DataCell(Text(r['position'] != null ? '${r['position']}°' : '—', style: AppTheme.mono())),
                DataCell(Text(r['bib']?.toString() ?? '—', style: AppTheme.mono())),
                DataCell(Text(r['name'].toString())),
                DataCell(Text(r['status'] == 'finished' ? r['time'].toString() : (r['statusLabel'] ?? '').toString(),
                    style: AppTheme.mono(color: r['status'] == 'finished' ? AppTheme.white : AppTheme.grey))),
                DataCell(Text(r['pace'] == null ? '' : fmtPaceMin(r['pace'] as num), style: AppTheme.mono(color: AppTheme.grey))),
                DataCell(Text(r['genderPosition'] != null ? '${r['genderPosition']}° ${r['gender']}' : '', style: AppTheme.mono(color: AppTheme.grey))),
                DataCell(Text((r['gap'] as num? ?? 0) > 0 ? '+${fmtRaceTime(r['gap'] as num)}' : '', style: AppTheme.mono(color: AppTheme.grey))),
              ],
            ),
        ],
      ),
    );
  }
}
