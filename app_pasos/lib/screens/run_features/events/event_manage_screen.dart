import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../config/breakpoints.dart';
import '../../../config/theme.dart';
import '../../../services/run_features_api.dart';
import '../../../widgets/ui_kit.dart';
import '../../gym/routine_import_screen.dart' show shareCsv;
import '../rf_common.dart';
import 'event_common.dart';
import 'event_form_screen.dart';
import 'event_live_card.dart';
import 'event_results_screen.dart';
import 'qr_scan_screen.dart';

/// Filtros de la lista de inscritos: (etiqueta, valor de `status` en la API).
const List<(String, String)> kRegFilters = [
  ('Todas', ''),
  ('Por revisar', 'payment_review'),
  ('Sin pagar', 'pending_payment'),
  ('Confirmadas', 'confirmed'),
  ('Rechazadas / anuladas', 'rejected,cancelled'),
];

/// Panel de un evento para organizadores: resumen, check-in (código, QR leído
/// con lector USB o dorsal), inscritos con filtros, revisión de pagos,
/// dorsales y exportación a Excel. Devuelve `true` si algo cambió.
class EventManageScreen extends StatefulWidget {
  final String clubId;
  final String eventId;

  const EventManageScreen({super.key, required this.clubId, required this.eventId});

  @override
  State<EventManageScreen> createState() => _EventManageScreenState();
}

class _EventManageScreenState extends State<EventManageScreen> {
  final _api = RunFeaturesApi.instance;
  final _search = TextEditingController();
  final _checkin = TextEditingController();
  final _checkinFocus = FocusNode();
  Map<String, dynamic>? _detail;
  List<Map<String, dynamic>> _regs = [];
  String _filter = '';
  bool _loading = true;
  Object? _error;
  bool _changed = false;
  bool _busy = false;
  Timer? _debounce;

  /// Resultado del último check-in: (texto, color).
  (String, Color)? _checkinResult;

  Map<String, dynamic> get _event => Map<String, dynamic>.from(_detail!['event'] as Map);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _checkin.dispose();
    _checkinFocus.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _api.clubEvent(widget.clubId, widget.eventId),
        _api.eventRegistrations(widget.clubId, widget.eventId, status: _filter, q: _search.text.trim()),
      ]);
      if (!mounted) return;
      setState(() {
        _detail = results[0];
        _regs = (results[1]['registrations'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      _changed = true;
      await _load();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Lee el QR con la cámara (celular) y hace el check-in.
  Future<void> _scan() async {
    final v = await pushScreen<String>(context, const QrScanScreen(title: 'Check-in por QR'));
    if (v == null || !mounted) return;
    _checkin.text = v;
    await _doCheckin(refocus: false);
  }

  Future<void> _doCheckin({bool refocus = true}) async {
    final v = _checkin.text.trim();
    if (v.isEmpty) return;
    try {
      final r = await _api.eventCheckin(widget.clubId, widget.eventId, v);
      final reg = r['registration'] as Map;
      final who = '${reg['data']['fullName']} · ${reg['categoryName']}${reg['bib'] != null ? ' · #${reg['bib']}' : ''}';
      setState(() => _checkinResult = r['already'] == true ? ('Ya había llegado: $who', AppTheme.gold) : ('✓ $who', AppTheme.tertiary));
      _changed = true;
      unawaited(_load());
    } catch (e) {
      setState(() => _checkinResult = (rfError(e), AppTheme.error));
    } finally {
      _checkin.clear();
      if (refocus) _checkinFocus.requestFocus();
    }
  }

  Future<void> _export() async {
    try {
      final r = await _api.exportRegistrations(widget.clubId, widget.eventId);
      await shareCsv(r['csv'] as String, r['filename'] as String? ?? 'inscritos.csv');
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  Future<void> _bibs() => _run(() async {
    final r = await _api.assignBibs(widget.clubId, widget.eventId);
    final n = (r['assigned'] as num?)?.toInt() ?? 0;
    if (mounted) rfSnack(context, n == 0 ? 'Todas las confirmadas ya tienen dorsal' : 'Dorsales asignados: $n');
  });

  Future<void> _setStatus(String status) async {
    final labels = {'closed': 'Inscripciones cerradas', 'published': 'Inscripciones abiertas'};
    await _run(() async {
      await _api.updateEvent(widget.clubId, widget.eventId, {'status': status});
      if (mounted) rfSnack(context, labels[status] ?? 'Listo');
    });
  }

  Future<void> _cancelEvent() async {
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (d) => AlertDialog(
            title: const Text('¿Cancelar el evento?'),
            content: const Text(
              'Se cierran las inscripciones y la página pública mostrará "Evento cancelado". '
              'Las inscripciones se conservan para que puedas avisar y devolver pagos.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Volver')),
              TextButton(
                onPressed: () => Navigator.pop(d, true),
                child: const Text('Cancelar evento', style: TextStyle(color: AppTheme.error)),
              ),
            ],
          ),
    );
    if (ok == true) await _run(() => _api.cancelEvent(widget.clubId, widget.eventId));
  }

  Future<void> _edit() async {
    final ok = await pushScreen<bool>(context, EventFormScreen(clubId: widget.clubId, event: _event));
    if (ok == true) {
      _changed = true;
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_detail == null ? 'Evento' : _event['title'].toString()),
          actions: _detail == null ? null : _actions(),
        ),
        body: _body(),
      ),
    );
  }

  List<Widget> _actions() {
    final url = _event['url'].toString();
    final status = _event['status']?.toString();
    return [
      if (status != 'draft' && status != 'cancelled')
        IconButton(tooltip: 'Copiar enlace de inscripción', icon: const Icon(Icons.link), onPressed: () => copyEventLink(context, url)),
      if (status != 'draft')
        IconButton(tooltip: 'Ver página pública', icon: const Icon(Icons.open_in_new), onPressed: () => openEventLink(context, url)),
      PopupMenuButton<String>(
        onSelected: (v) {
          switch (v) {
            case 'edit':
              _edit();
            case 'publish':
              _setStatus('published');
            case 'close':
              _setStatus('closed');
            case 'cancel':
              _cancelEvent();
          }
        },
        itemBuilder:
            (_) => [
              if (status != 'cancelled') const PopupMenuItem(value: 'edit', child: Text('Editar evento')),
              if (status == 'draft' || status == 'closed')
                PopupMenuItem(value: 'publish', child: Text(status == 'draft' ? 'Publicar' : 'Reabrir inscripciones')),
              if (status == 'published') const PopupMenuItem(value: 'close', child: Text('Cerrar inscripciones')),
              if (status != 'cancelled')
                const PopupMenuItem(value: 'cancel', child: Text('Cancelar evento', style: TextStyle(color: AppTheme.error))),
            ],
      ),
    ];
  }

  Widget _body() {
    if (_detail == null) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      return RfEmpty(
        icon: Icons.error_outline,
        title: 'No se pudo cargar el evento',
        subtitle: _error == null ? null : rfError(_error!),
        action: OutlinedButton(onPressed: _load, child: const Text('Reintentar')),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= Breakpoints.wide;
        final live = _detail!['liveConfig'];
        final side = [
          _summary(),
          const SizedBox(height: 16),
          if (live is Map) ...[
            EventLiveCard(
              clubId: widget.clubId,
              eventId: widget.eventId,
              config: Map<String, dynamic>.from(live),
              eventUrl: _event['url']?.toString(),
              onChanged: () async {
                _changed = true;
                await _load();
              },
            ),
            const SizedBox(height: 16),
          ],
          _checkinBox(),
          const SizedBox(height: 16),
          _categories(),
        ];
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 360, child: ListView(padding: const EdgeInsets.all(16), children: side)),
              const VerticalDivider(width: 1, color: AppTheme.border),
              Expanded(child: Column(children: [_toolbar(), if (_busy || _loading) const LinearProgressIndicator(minHeight: 2), Expanded(child: _list(wide: true))])),
            ],
          );
        }
        return RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            slivers: [
              SliverPadding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), sliver: SliverList.list(children: side)),
              SliverToBoxAdapter(child: _toolbar()),
              if (_busy || _loading) const SliverToBoxAdapter(child: LinearProgressIndicator(minHeight: 2)),
              _regs.isEmpty
                  ? SliverToBoxAdapter(child: _emptyList())
                  : SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    sliver: SliverList.builder(itemCount: _regs.length, itemBuilder: (_, i) => _regRow(_regs[i], wide: false)),
                  ),
            ],
          ),
        );
      },
    );
  }

  Widget _summary() {
    final ev = _event;
    final stats = Map<String, dynamic>.from((_detail!['stats'] as Map?) ?? const {});
    final byStatus = Map<String, dynamic>.from((stats['byStatus'] as Map?) ?? const {});
    final status = ev['status']?.toString();
    int n(String k) => (byStatus[k] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            StatusTag(kEventStatusLabels[status] ?? '', color: eventStatusColor(status)),
            const SizedBox(width: 8),
            Expanded(child: Text(fmtDayTime(ev['date']), style: AppTheme.bodySmall)),
          ],
        ),
        if ((ev['place'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: 4),
          Text(ev['place'].toString(), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
        ],
        if (status == 'draft') ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _setStatus('published'),
            icon: const Icon(Icons.public),
            label: const Text('Publicar y abrir inscripciones'),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 18,
          runSpacing: 12,
          children: [
            StatBlock(value: '${n('confirmed')}', label: 'Confirmadas'),
            StatBlock(value: '${n('payment_review')}', label: 'Por revisar', color: n('payment_review') > 0 ? AppTheme.gold : AppTheme.white),
            StatBlock(value: '${n('pending_payment')}', label: 'Sin pagar'),
            StatBlock(value: '${stats['checkedIn'] ?? 0}', label: 'Check-in'),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => pushScreen(context, EventResultsScreen(clubId: widget.clubId, eventId: widget.eventId, title: ev['title'].toString())),
          icon: const Icon(Icons.emoji_events_outlined),
          label: Text(ev['hasResults'] == true ? 'Resultados (publicados)' : 'Resultados y tiempos'),
        ),
        const SizedBox(height: 12),
        Text(
          'Recaudado ${fmtSoles(stats['collected'] as num?)}'
          '${((stats['pending'] as num?) ?? 0) > 0 ? ' · por cobrar ${fmtSoles(stats['pending'] as num?)}' : ''}',
          style: AppTheme.mono(size: 12, color: AppTheme.grey),
        ),
      ],
    );
  }

  Widget _checkinBox() {
    final r = _checkinResult;
    return RfCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Check-in / entrega de kit', style: AppTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            qrCameraSupported
                ? 'Escanea el QR del inscrito con la cámara, o escribe el código o el dorsal.'
                : 'Escribe el código o el dorsal y Enter. Un lector de QR USB escribe el código solo.',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _checkin,
            focusNode: _checkinFocus,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _doCheckin(),
            decoration: InputDecoration(
              hintText: 'Código o dorsal',
              prefixIcon: const Icon(Icons.qr_code_scanner),
              suffixIcon: IconButton(tooltip: 'Registrar llegada', icon: const Icon(Icons.check), onPressed: _doCheckin),
            ),
          ),
          if (qrCameraSupported) ...[
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: _scan, icon: const Icon(Icons.photo_camera_outlined), label: const Text('Escanear QR con la cámara')),
          ],
          if (r != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: AppTheme.accentPanel(accent: r.$2),
              child: Text(r.$1, style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _categories() {
    final ev = _event;
    final stats = Map<String, dynamic>.from((_detail!['stats'] as Map?) ?? const {});
    final byCat = Map<String, dynamic>.from((stats['byCategory'] as Map?) ?? const {});
    final cats = (ev['categories'] as List).cast<Map>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Categorías', padding: EdgeInsets.only(bottom: 8)),
        for (final c in cats) ...[
          Builder(
            builder: (_) {
              final s = (byCat[c['_id'].toString()] as Map?) ?? const {};
              final active = (s['active'] as num?)?.toInt() ?? 0;
              final cap = (c['capacity'] as num?)?.toInt() ?? 0;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(c['name'].toString(), style: AppTheme.titleMedium)),
                      Text(fmtSoles(c['price'] as num?), style: AppTheme.mono(size: 12, color: AppTheme.secondary)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (cap > 0) RfProgressBar(percent: (active * 100 / cap).clamp(0, 100).toDouble()),
                  Text(
                    cap > 0 ? '$active de $cap cupos · ${s['confirmed'] ?? 0} confirmadas' : '$active inscritas · ${s['confirmed'] ?? 0} confirmadas',
                    style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                  ),
                  const SizedBox(height: 12),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _toolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: _onSearch,
                  decoration: const InputDecoration(hintText: 'Buscar nombre, DNI, código o dorsal', prefixIcon: Icon(Icons.search), isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(tooltip: 'Asignar dorsales a las confirmadas', onPressed: _busy ? null : _bibs, icon: const Icon(Icons.pin)),
              IconButton(tooltip: 'Exportar a Excel (CSV)', onPressed: _export, icon: const Icon(Icons.download)),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in kRegFilters)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(f.$1, style: TextStyle(color: _filter == f.$2 ? AppTheme.background : null)),
                      selected: _filter == f.$2,
                      onSelected: (_) {
                        setState(() => _filter = f.$2);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyList() => RfEmpty(
    icon: Icons.how_to_reg,
    title: _filter.isEmpty && _search.text.isEmpty ? 'Aún no hay inscritos' : 'Nadie con ese filtro',
    subtitle: _filter.isEmpty && _search.text.isEmpty ? 'Comparte el enlace de inscripción por WhatsApp o Instagram.' : null,
  );

  Widget _list({required bool wide}) {
    if (_regs.isEmpty) return ListView(children: [_emptyList()]);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      itemCount: _regs.length,
      itemBuilder: (_, i) => _regRow(_regs[i], wide: wide),
    );
  }

  Widget _regRow(Map<String, dynamic> r, {required bool wide}) {
    final data = Map<String, dynamic>.from(r['data'] as Map);
    final status = r['status']?.toString();
    final bib = r['bib'];
    final checked = r['checkedInAt'] != null;
    final title = Row(
      children: [
        Flexible(child: Text(data['fullName'].toString(), style: AppTheme.titleMedium, overflow: TextOverflow.ellipsis)),
        if (checked) ...[const SizedBox(width: 6), const Icon(Icons.verified, size: 16, color: AppTheme.tertiary)],
      ],
    );
    final sub = '${r['categoryName']} · ${data['docType']} ${data['docNumber']} · ${r['code']}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RfCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        onTap: () => _openRegistration(r),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              child: Text(
                bib != null ? '#$bib' : '—',
                style: AppTheme.mono(size: 14, weight: FontWeight.w700, color: bib != null ? AppTheme.white : AppTheme.darkGrey),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, Text(sub, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey), overflow: TextOverflow.ellipsis)],
              ),
            ),
            if (wide) ...[
              SizedBox(width: 110, child: Text(data['phone']?.toString() ?? '', style: AppTheme.mono(size: 12, color: AppTheme.grey))),
              SizedBox(width: 90, child: Text(fmtSoles(r['amount'] as num?), style: AppTheme.mono(size: 12))),
            ],
            if (wide)
              SizedBox(
                width: 150,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: StatusTag(kRegStatusLabels[status] ?? status ?? '', color: regStatusColor(status)),
                ),
              )
            else
              StatusTag(kRegStatusLabels[status] ?? status ?? '', color: regStatusColor(status)),
          ],
        ),
      ),
    );
  }

  Future<void> _openRegistration(Map<String, dynamic> r) async {
    await showDialog<void>(
      context: context,
      builder:
          (d) => RegistrationDialog(
            clubId: widget.clubId,
            eventId: widget.eventId,
            reg: r,
            customFields: ((_event['customFields'] as List?) ?? const []).cast<Map>(),
            onAction: (body) async {
              Navigator.pop(d);
              await _run(() async {
                await _api.updateRegistration(widget.clubId, widget.eventId, r['_id'].toString(), body);
                if (mounted) rfSnack(context, 'Inscripción actualizada');
              });
            },
            onUndoCheckin: () async {
              Navigator.pop(d);
              await _run(() => _api.eventCheckin(widget.clubId, widget.eventId, r['code'].toString(), undo: true));
            },
          ),
    );
  }
}

/// Detalle de una inscripción: datos, pago con comprobante y acciones.
class RegistrationDialog extends StatefulWidget {
  final String clubId;
  final String eventId;
  final Map<String, dynamic> reg;
  final List<Map> customFields;
  final Future<void> Function(Map<String, dynamic> body) onAction;
  final Future<void> Function() onUndoCheckin;

  const RegistrationDialog({
    super.key,
    required this.clubId,
    required this.eventId,
    required this.reg,
    required this.customFields,
    required this.onAction,
    required this.onUndoCheckin,
  });

  @override
  State<RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<RegistrationDialog> {
  Future<Map<String, dynamic>>? _proof;

  Map<String, dynamic> get r => widget.reg;

  @override
  void initState() {
    super.initState();
    final payment = r['payment'] as Map?;
    if (payment?['hasProof'] == true) {
      _proof = RunFeaturesApi.instance.registrationProof(widget.clubId, widget.eventId, r['_id'].toString());
    }
  }

  Future<void> _reject() async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (d) => AlertDialog(
            title: const Text('Rechazar pago'),
            content: TextField(
              controller: note,
              autofocus: true,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Motivo (lo verá la persona)', hintText: 'El monto no coincide'),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Volver')),
              TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Rechazar')),
            ],
          ),
    );
    if (ok == true) await widget.onAction({'status': 'rejected', 'note': note.text.trim()});
    note.dispose();
  }

  Future<void> _setBib() async {
    final c = TextEditingController(text: r['bib']?.toString() ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (d) => AlertDialog(
            title: const Text('Dorsal'),
            content: TextField(controller: c, autofocus: true, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'Vacío = sin dorsal')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Volver')),
              TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Guardar')),
            ],
          ),
    );
    if (ok == true) await widget.onAction({'bib': c.text.trim().isEmpty ? null : int.tryParse(c.text.trim())});
    c.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = Map<String, dynamic>.from(r['data'] as Map);
    final payment = Map<String, dynamic>.from((r['payment'] as Map?) ?? const {});
    final answers = Map<String, dynamic>.from((data['answers'] as Map?) ?? const {});
    final status = r['status']?.toString();
    String gender(String? g) => switch (g) {
      'F' => 'Femenino',
      'M' => 'Masculino',
      'X' => 'Prefiere no decir',
      _ => '—',
    };
    final rows = <(String, String)>[
      ('Código', r['code'].toString()),
      ('Categoría', '${r['categoryName']} · ${fmtSoles(r['amount'] as num?)}'),
      ('Documento', '${data['docType']} ${data['docNumber']}'),
      ('Correo', data['email']?.toString() ?? ''),
      ('Celular', data['phone']?.toString() ?? ''),
      ('Nacimiento', '${fmtDay(data['birthDate'])} ${parseDate(data['birthDate'])?.year ?? ''}'),
      ('Sexo', gender(data['gender']?.toString())),
      if (data['shirtSize'] != null && data['shirtSize'] != '') ('Talla', data['shirtSize'].toString()),
      ('Emergencia', '${data['emergencyName']} · ${data['emergencyPhone']}'),
      for (final f in widget.customFields)
        if (answers[f['key']] != null && answers[f['key']] != '')
          (f['label'].toString(), answers[f['key']] is bool ? (answers[f['key']] == true ? 'Sí' : 'No') : answers[f['key']].toString()),
      ('Inscrita', fmtDayTime(r['createdAt'])),
      if (r['checkedInAt'] != null) ('Check-in', fmtDayTime(r['checkedInAt'])),
    ];
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      title: Row(
        children: [
          Expanded(child: Text(data['fullName'].toString())),
          StatusTag(kRegStatusLabels[status] ?? '', color: regStatusColor(status)),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 110, child: Text(row.$1, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))),
                      Expanded(child: SelectableText(row.$2, style: AppTheme.bodyMedium)),
                    ],
                  ),
                ),
              if (payment['submittedAt'] != null) ...[
                const SizedBox(height: 12),
                Text('Pago informado', style: AppTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  '${kPaymentMethodLabels[payment['method']] ?? payment['method'] ?? ''}'
                  '${(payment['operationCode'] as String?)?.isNotEmpty == true ? ' · operación ${payment['operationCode']}' : ''}'
                  ' · ${fmtDayTime(payment['submittedAt'])}',
                  style: AppTheme.bodyMedium,
                ),
              ],
              if ((r['note'] as String?)?.isNotEmpty == true) ...[
                const SizedBox(height: 8),
                Text('Nota: ${r['note']}', style: AppTheme.bodySmall.copyWith(color: AppTheme.error)),
              ],
              if (_proof != null) ...[
                const SizedBox(height: 12),
                FutureBuilder<Map<String, dynamic>>(
                  future: _proof,
                  builder: (context, snap) {
                    if (snap.hasError) return Text(rfError(snap.error!), style: AppTheme.bodySmall);
                    if (!snap.hasData) return const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()));
                    return ClipRRect(
                      borderRadius: AppTheme.corners,
                      child: InteractiveViewer(
                        child: Image.memory(base64Decode(snap.data!['data'] as String), fit: BoxFit.contain, height: 360),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
      actionsOverflowButtonSpacing: 4,
      actions: [
        if (status == 'confirmed') TextButton(onPressed: _setBib, child: Text(r['bib'] != null ? 'Cambiar dorsal (#${r['bib']})' : 'Poner dorsal')),
        if (r['checkedInAt'] != null) TextButton(onPressed: widget.onUndoCheckin, child: const Text('Deshacer check-in')),
        if (status == 'payment_review' || status == 'pending_payment') TextButton(onPressed: _reject, child: const Text('Rechazar pago')),
        if (status != 'cancelled')
          TextButton(
            onPressed: () => widget.onAction({'status': 'cancelled'}),
            child: const Text('Anular', style: TextStyle(color: AppTheme.error)),
          ),
        if ((status == 'cancelled' || status == 'rejected') && ((r['amount'] as num?) ?? 0) > 0)
          TextButton(onPressed: () => widget.onAction({'status': 'pending_payment'}), child: const Text('Reactivar')),
        if (status != 'confirmed')
          ElevatedButton(onPressed: () => widget.onAction({'status': 'confirmed'}), child: Text(status == 'payment_review' ? 'Aprobar pago' : 'Confirmar')),
        if (status == 'confirmed') TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar')),
      ],
    );
  }
}
