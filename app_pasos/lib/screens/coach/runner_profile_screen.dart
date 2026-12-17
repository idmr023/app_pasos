import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../run_features/rf_common.dart';
import 'coach_common.dart';

/// Perfil de corredor: datos, FC personal, lesiones, marcas, objetivo,
/// ritmos, semana tipo, días especiales, aprendizajes, nutrición y reglas.
/// GET/PUT /coach/profile. Lo usan el check-in semanal y el Coach del chat.
class RunnerProfileScreen extends StatefulWidget {
  const RunnerProfileScreen({super.key});

  @override
  State<RunnerProfileScreen> createState() => _RunnerProfileScreenState();
}

class _RunnerProfileScreenState extends State<RunnerProfileScreen> {
  final _api = RunFeaturesApi.instance;
  Map<String, dynamic>? _p;
  String? _error;
  bool _saving = false;
  bool _dirty = false;
  final _lessonCtrl = TextEditingController();

  @override
  void dispose() {
    _lessonCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _api.get('/coach/profile');
      final p = d['profile'] is Map ? Map<String, dynamic>.from(d['profile'] as Map) : <String, dynamic>{};
      setState(() => _p = normalizeProfile(p));
    } catch (e) {
      setState(() => _error = rfError(e));
    }
  }

  void _set(VoidCallback f) => setState(() {
        f();
        _dirty = true;
      });

  Map<String, dynamic> _sub(String key) => (_p![key] as Map<String, dynamic>);

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final d = await _api.put('/coach/profile', _p!);
      setState(() {
        _p = normalizeProfile(Map<String, dynamic>.from(d['profile'] as Map));
        _dirty = false;
      });
      if (mounted) rfSnack(context, 'Perfil guardado ✅ Tu coach ya lo usa.');
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<String?> _pickDate(String? current, {DateTime? first, DateTime? last}) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(current ?? '') ?? now,
      firstDate: first ?? DateTime(1940),
      lastDate: last ?? DateTime(now.year + 3),
    );
    return d == null ? null : dateKey(d);
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('¿Salir sin guardar?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Seguir editando')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salir')),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          setState(() => _dirty = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Mi perfil de corredor'),
          actions: [
            TextButton.icon(
              onPressed: p == null || _saving ? null : _save,
              icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save),
              label: const Text('Guardar'),
            ),
          ],
        ),
        body: p == null
            ? (_error != null ? RfEmpty(icon: Icons.person, title: _error!, action: OutlinedButton(onPressed: _load, child: const Text('Reintentar'))) : const Center(child: CircularProgressIndicator()))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                children: [
                  Text('Lo que pongas aquí lo usa tu coach para decidir cada semana. Nada es obligatorio.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                  ..._aboutMe(p),
                  ..._heart(p),
                  ..._injuries(p),
                  ..._marks(p),
                  ..._goal(p),
                  ..._paces(p),
                  ..._week(p),
                  ..._specialDays(p),
                  ..._lessons(p),
                  ..._fueling(p),
                  ..._rules(p),
                  const SizedBox(height: 16),
                  FilledButton.icon(onPressed: _saving ? null : _save, icon: const Icon(Icons.save), label: const Text('Guardar perfil')),
                ],
              ),
      ),
    );
  }

  // ───── Secciones ─────

  List<Widget> _aboutMe(Map<String, dynamic> p) => [
        const SectionTitle('Sobre mí'),
        _DateTile(label: 'Fecha de nacimiento', value: p['birthDate'], onTap: () async {
          final d = await _pickDate(p['birthDate'], last: DateTime.now());
          if (d != null) _set(() => p['birthDate'] = d);
        }),
        Row(children: [
          Expanded(child: _Text('Corro desde (AAAA-MM)', p['runningSince'], (v) => _set(() => p['runningSince'] = v), hint: '2025-10')),
          const SizedBox(width: 12),
          Expanded(child: _Text('Ciudad', p['city'], (v) => _set(() => p['city'] = v))),
        ]),
        _Num('Horas de sueño (promedio)', p['sleepHours'], (v) => _set(() => p['sleepHours'] = v), suffix: 'h'),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Tengo jornadas físicas'), value: p['physicalJob'] == true, onChanged: (v) => _set(() => p['physicalJob'] = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Poco presupuesto'), subtitle: const Text('El coach evita recomendar cosas caras'), value: p['lowBudget'] == true, onChanged: (v) => _set(() => p['lowBudget'] = v)),
        _Text('Notas para tu coach', p['notes'], (v) => _set(() => p['notes'] = v), maxLines: 3),
      ];

  List<Widget> _heart(Map<String, dynamic> p) => [
        const SectionTitle('Frecuencia cardiaca', hint: 'Tu suave en ppm: si tu reloj lo marca como zona 3 pero para ti es suave, ponlo aquí y el coach lo respeta.'),
        Row(children: [
          Expanded(child: _Num('FC máx', p['hrMax'], (v) => _set(() => p['hrMax'] = v), suffix: 'ppm', integer: true)),
          const SizedBox(width: 12),
          Expanded(child: _Num('"Vas rápido" desde', p['fastHr'], (v) => _set(() => p['fastHr'] = v), suffix: 'ppm', integer: true)),
        ]),
        Row(children: [
          Expanded(child: _Num('Suave desde', p['easyHrMin'], (v) => _set(() => p['easyHrMin'] = v), suffix: 'ppm', integer: true)),
          const SizedBox(width: 12),
          Expanded(child: _Num('Suave hasta', p['easyHrMax'], (v) => _set(() => p['easyHrMax'] = v), suffix: 'ppm', integer: true)),
        ]),
      ];

  List<Widget> _injuries(Map<String, dynamic> p) {
    final list = (p['injuries'] as List).cast<Map<String, dynamic>>();
    return [
      const SectionTitle('Lesiones y molestias', hint: 'En el check-in del domingo pondrás el dolor 0–10 de cada una.'),
      for (final i in list)
        Card(
          color: AppTheme.surface,
          child: ListTile(
            leading: Icon(Icons.healing, color: i['status'] == 'resolved' ? AppTheme.grey : (i['status'] == 'recovering' ? AppTheme.gold : AppTheme.error)),
            title: Text(injuryTitle(i)),
            subtitle: Text([
              if ((i['diagnosis'] ?? '').toString().isNotEmpty) i['diagnosis'],
              if ((i['worseWith'] ?? '').toString().isNotEmpty) 'Molesta en: ${i['worseWith']}',
              injuryStatusLabel(i['status']),
            ].join('\n')),
            isThreeLine: true,
            onTap: () async {
              final edited = await _injuryDialog(i);
              if (edited == null) return;
              _set(() => edited.isEmpty ? list.remove(i) : i.addAll(edited));
            },
          ),
        ),
      OutlinedButton.icon(
        onPressed: () async {
          final n = await _injuryDialog({});
          if (n != null && n.isNotEmpty) _set(() => list.add(n));
        },
        icon: const Icon(Icons.add),
        label: const Text('Agregar lesión'),
      ),
    ];
  }

  /// Devuelve el mapa editado, {} para borrar, o null si cancela.
  Future<Map<String, dynamic>?> _injuryDialog(Map<String, dynamic> i) {
    final zone = TextEditingController(text: i['zone'] ?? '');
    final diag = TextEditingController(text: i['diagnosis'] ?? '');
    final worse = TextEditingController(text: i['worseWith'] ?? '');
    final notes = TextEditingController(text: i['notes'] ?? '');
    var side = (i['side'] as String?) ?? 'na';
    var status = (i['status'] as String?) ?? 'active';
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(i.isEmpty ? 'Nueva lesión' : 'Editar lesión'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: zone, decoration: const InputDecoration(labelText: 'Zona', hintText: 'rodilla, tobillo, cadera…')),
              DropdownButtonFormField<String>(
                initialValue: side,
                decoration: const InputDecoration(labelText: 'Lado'),
                items: const [
                  DropdownMenuItem(value: 'derecha', child: Text('Derecha')),
                  DropdownMenuItem(value: 'izquierda', child: Text('Izquierda')),
                  DropdownMenuItem(value: 'ambas', child: Text('Ambas')),
                  DropdownMenuItem(value: 'na', child: Text('No aplica')),
                ],
                onChanged: (v) => setD(() => side = v ?? 'na'),
              ),
              TextField(controller: diag, decoration: const InputDecoration(labelText: 'Diagnóstico', hintText: 'desgarro de menisco grado II…'), maxLines: 2),
              TextField(controller: worse, decoration: const InputDecoration(labelText: 'Molesta más en', hintText: 'bajadas, escaleras…')),
              DropdownButtonFormField<String>(
                initialValue: status,
                decoration: const InputDecoration(labelText: 'Estado'),
                items: const [
                  DropdownMenuItem(value: 'active', child: Text('Activa')),
                  DropdownMenuItem(value: 'recovering', child: Text('Recuperándome')),
                  DropdownMenuItem(value: 'resolved', child: Text('Superada')),
                ],
                onChanged: (v) => setD(() => status = v ?? 'active'),
              ),
              TextField(controller: notes, decoration: const InputDecoration(labelText: 'Notas'), maxLines: 2),
            ]),
          ),
          actions: [
            if (i.isNotEmpty) TextButton(onPressed: () => Navigator.pop(ctx, <String, dynamic>{}), child: const Text('Eliminar', style: TextStyle(color: AppTheme.error))),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                if (zone.text.trim().isEmpty) return;
                Navigator.pop(ctx, <String, dynamic>{
                  'zone': zone.text.trim(),
                  'side': side,
                  'diagnosis': diag.text.trim(),
                  'worseWith': worse.text.trim(),
                  'status': status,
                  'notes': notes.text.trim(),
                });
              },
              child: const Text('Listo'),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _marks(Map<String, dynamic> p) {
    final list = (p['marks'] as List).cast<Map<String, dynamic>>();
    return [
      const SectionTitle('Mis marcas'),
      for (final m in list)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.emoji_events, color: AppTheme.gold),
          title: Text('${m['label']}${(m['time'] ?? '').toString().isNotEmpty ? ' · ${m['time']}' : ''}'),
          subtitle: (m['notes'] ?? '').toString().isEmpty && m['date'] == null ? null : Text([if (m['date'] != null) fmtDay(m['date']), if ((m['notes'] ?? '').toString().isNotEmpty) m['notes']].join(' · ')),
          trailing: IconButton(tooltip: 'Quitar marca', icon: const Icon(Icons.delete_outline), onPressed: () => _set(() => list.remove(m))),
        ),
      OutlinedButton.icon(
        onPressed: () async {
          final m = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _MarkDialog());
          if (m != null) _set(() => list.add(m));
        },
        icon: const Icon(Icons.add),
        label: const Text('Agregar marca'),
      ),
    ];
  }

  List<Widget> _goal(Map<String, dynamic> p) {
    final g = _sub('goal');
    return [
      const SectionTitle('Objetivo'),
      _Text('Carrera', g['raceName'], (v) => _set(() => g['raceName'] = v), hint: 'Maratón de Lima'),
      _DateTile(label: 'Fecha de la carrera', value: g['raceDate'], onTap: () async {
        final d = await _pickDate(g['raceDate'], first: DateTime.now().subtract(const Duration(days: 30)));
        if (d != null) _set(() => g['raceDate'] = d);
      }),
      Wrap(spacing: 8, children: [
        for (final e in const [(10.0, '10K'), (21.1, '21K'), (42.2, '42K')])
          ChoiceChip(label: Text(e.$2), selected: (g['distanceKm'] as num?)?.toDouble() == e.$1, onSelected: (_) => _set(() => g['distanceKm'] = e.$1)),
      ]),
      Row(children: [
        Expanded(child: _Text('Meta desde (h:mm)', g['targetMin'], (v) => _set(() => g['targetMin'] = v), hint: '5:00', validator: isTimeMark)),
        const SizedBox(width: 12),
        Expanded(child: _Text('hasta (h:mm)', g['targetMax'], (v) => _set(() => g['targetMax'] = v), hint: '5:15', validator: isTimeMark)),
      ]),
      _Text('Prioridad', g['priority'], (v) => _set(() => g['priority'] = v), hint: 'llegar sano y terminar fuerte'),
    ];
  }

  List<Widget> _paces(Map<String, dynamic> p) {
    final pc = _sub('paces');
    Widget row(String key, String label, String h1, String h2) {
      final r = List<String>.from((pc[key] as List?) ?? const ['', '']);
      void put(int i, String v) => _set(() {
            r[i] = v;
            pc[key] = r;
          });
      return Row(children: [
        SizedBox(width: 90, child: Text(label, style: AppTheme.bodyMedium)),
        Expanded(child: _Text('desde', r[0], (v) => put(0, v), hint: h1, validator: isPace)),
        const SizedBox(width: 8),
        Expanded(child: _Text('hasta', r[1], (v) => put(1, v), hint: h2, validator: isPace)),
        const SizedBox(width: 4),
        Text('/km', style: AppTheme.bodySmall),
      ]);
    }

    return [
      const SectionTitle('Ritmos (min/km)'),
      row('easy', 'Suave', '7:30', '8:00'),
      row('marathon', 'Maratón', '7:05', '7:20'),
      row('tempo', 'Tempo', '6:30', '6:45'),
    ];
  }

  List<Widget> _week(Map<String, dynamic> p) {
    final tpl = (p['weekTemplate'] as List?)?.cast<Map<String, dynamic>>();
    return [
      const SectionTitle('Mi semana', hint: 'Tu plan automático y el coach respetan estos días (p. ej. calidad el miércoles, fondo el domingo).'),
      if (tpl == null)
        OutlinedButton.icon(
          onPressed: () => _set(() => p['weekTemplate'] = defaultWeekTemplate()),
          icon: const Icon(Icons.calendar_view_week),
          label: const Text('Configurar mi semana tipo'),
        )
      else
        for (var i = 0; i < 7; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              SizedBox(width: 82, child: Text(weekdayNames[i], style: AppTheme.bodyMedium)),
              SizedBox(
                width: 140,
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: tpl[i]['kind'] as String? ?? 'rest',
                  items: [for (final k in dayKinds) DropdownMenuItem(value: k, child: Text(dayKindLabel(k)))],
                  onChanged: (v) => _set(() => tpl[i]['kind'] = v ?? 'rest'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: _Text('Detalle', tpl[i]['label'], (v) => _set(() => tpl[i]['label'] = v), hint: 'con el grupo, piernas…', dense: true)),
            ]),
          ),
    ];
  }

  List<Widget> _specialDays(Map<String, dynamic> p) {
    final list = (p['specialDays'] as List).cast<Map<String, dynamic>>();
    return [
      const SectionTitle('Días especiales', hint: 'Ej.: cumpleaños 24K el viernes como fondo de esa semana.'),
      for (final d in list)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.cake, color: AppTheme.secondary),
          title: Text('${d['label']} · ${d['km'] ?? '—'} km (${dayKindLabel(d['kind'] as String?).toLowerCase()})'),
          subtitle: Text(fmtDay(d['date'])),
          trailing: IconButton(tooltip: 'Quitar día', icon: const Icon(Icons.delete_outline), onPressed: () => _set(() => list.remove(d))),
        ),
      OutlinedButton.icon(
        onPressed: () async {
          final d = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _SpecialDayDialog());
          if (d != null) _set(() => list.add(d));
        },
        icon: const Icon(Icons.add),
        label: const Text('Agregar día especial'),
      ),
    ];
  }

  List<Widget> _lessons(Map<String, dynamic> p) {
    final list = (p['lessons'] as List).cast<String>();
    final ctrl = _lessonCtrl;
    void add() {
      final t = ctrl.text.trim();
      if (t.isEmpty) return;
      _set(() => list.add(t));
      ctrl.clear();
    }

    return [
      const SectionTitle('Lo que ya aprendí'),
      for (final l in list)
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: const Icon(Icons.lightbulb_outline, color: AppTheme.gold),
          title: Text(l),
          trailing: IconButton(tooltip: 'Quitar', icon: const Icon(Icons.close), onPressed: () => _set(() => list.remove(l))),
        ),
      TextField(
        controller: ctrl,
        decoration: InputDecoration(hintText: 'No salir rápido; correr a mi ritmo…', suffixIcon: IconButton(tooltip: 'Agregar', icon: const Icon(Icons.add), onPressed: add)),
        onSubmitted: (_) => add(),
      ),
    ];
  }

  List<Widget> _fueling(Map<String, dynamic> p) {
    final f = _sub('fueling');
    return [
      const SectionTitle('Nutrición en fondos'),
      Row(children: [
        SizedBox(width: 150, child: _Num('Carbohidratos', f['carbsPerHour'], (v) => _set(() => f['carbsPerHour'] = v), suffix: 'g/h', integer: true)),
        const SizedBox(width: 12),
        Expanded(child: _Text('Lo que me funciona', f['products'], (v) => _set(() => f['products'] = v), hint: 'gomitas, geles…')),
      ]),
    ];
  }

  List<Widget> _rules(Map<String, dynamic> p) {
    final r = _sub('rules');
    return [
      const SectionTitle('Reglas de terreno', hint: 'El coach te dice que saltes un trail después de estas fechas.'),
      _DateTile(label: 'Trail técnico hasta', value: r['trailUntil'], onTap: () async {
        final d = await _pickDate(r['trailUntil']);
        if (d != null) _set(() => r['trailUntil'] = d);
      }),
      _DateTile(label: 'Fondos en asfalto desde', value: r['asphaltFrom'], onTap: () async {
        final d = await _pickDate(r['asphaltFrom']);
        if (d != null) _set(() => r['asphaltFrom'] = d);
      }),
      _Num('Trail cada (semanas)', r['trailEveryWeeks'], (v) => _set(() => r['trailEveryWeeks'] = v), integer: true),
    ];
  }
}

/// Asegura listas y sub-mapas para editar sin nulls.
Map<String, dynamic> normalizeProfile(Map<String, dynamic> p) {
  final out = Map<String, dynamic>.from(p)..remove('_id')..remove('user')..remove('createdAt')..remove('updatedAt')..remove('__v');
  for (final k in ['injuries', 'marks', 'specialDays']) {
    out[k] = [for (final e in (out[k] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
  }
  out['lessons'] = [for (final e in (out['lessons'] as List? ?? const [])) e.toString()];
  for (final k in ['goal', 'paces', 'fueling', 'rules']) {
    out[k] = Map<String, dynamic>.from((out[k] as Map?) ?? const {});
  }
  if (out['weekTemplate'] is List) {
    out['weekTemplate'] = [for (final e in out['weekTemplate'] as List) Map<String, dynamic>.from(e as Map)];
  }
  return out;
}

List<Map<String, dynamic>> defaultWeekTemplate() => [
      {'kind': 'gym', 'label': ''},
      {'kind': 'easy', 'label': ''},
      {'kind': 'quality', 'label': ''},
      {'kind': 'gym', 'label': ''},
      {'kind': 'technique', 'label': ''},
      {'kind': 'rest', 'label': ''},
      {'kind': 'long', 'label': ''},
    ];

String injuryTitle(Map i) {
  final side = i['side'];
  return '${i['zone']}${side != null && side != 'na' ? ' $side' : ''}'.trim();
}

String injuryStatusLabel(dynamic s) => switch (s) {
      'recovering' => 'Recuperándome',
      'resolved' => 'Superada',
      _ => 'Activa',
    };

// ───── Campos ─────

class _Text extends StatelessWidget {
  final String label;
  final dynamic value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final int maxLines;
  final bool Function(String)? validator;
  final bool dense;
  const _Text(this.label, this.value, this.onChanged, {this.hint, this.maxLines = 1, this.validator, this.dense = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: dense ? 0 : 8),
        child: TextFormField(
          initialValue: value?.toString() ?? '',
          maxLines: maxLines,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: validator == null ? null : (v) => v == null || v.trim().isEmpty || validator!(v) ? null : 'Formato: $hint',
          decoration: InputDecoration(labelText: label, hintText: hint, isDense: dense),
          onChanged: (v) => onChanged(v.trim()),
        ),
      );
}

class _Num extends StatelessWidget {
  final String label;
  final dynamic value;
  final ValueChanged<num?> onChanged;
  final String? suffix;
  final bool integer;
  const _Num(this.label, this.value, this.onChanged, {this.suffix, this.integer = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextFormField(
          initialValue: value?.toString() ?? '',
          keyboardType: TextInputType.numberWithOptions(decimal: !integer),
          decoration: InputDecoration(labelText: label, suffixText: suffix),
          onChanged: (v) {
            final t = v.trim().replaceAll(',', '.');
            onChanged(t.isEmpty ? null : (integer ? int.tryParse(t) : double.tryParse(t)));
          },
        ),
      );
}

class _DateTile extends StatelessWidget {
  final String label;
  final dynamic value;
  final VoidCallback onTap;
  const _DateTile({required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = DateTime.tryParse(value?.toString() ?? '');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.event),
      title: Text(label),
      subtitle: Text(d == null ? 'Sin fecha' : '${fmtDay(d)} ${d.year}'),
      trailing: const Icon(Icons.edit_calendar),
      onTap: onTap,
    );
  }
}

class _MarkDialog extends StatefulWidget {
  const _MarkDialog();
  @override
  State<_MarkDialog> createState() => _MarkDialogState();
}

class _MarkDialogState extends State<_MarkDialog> {
  final _label = TextEditingController();
  final _time = TextEditingController();
  final _notes = TextEditingController();
  String? _date;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Nueva marca'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: _label, decoration: const InputDecoration(labelText: 'Carrera o distancia', hintText: 'Media maratón, mejor 5K…')),
            TextField(controller: _time, decoration: const InputDecoration(labelText: 'Tiempo o ritmo', hintText: '2:23:02 o 5:50/km')),
            TextField(controller: _notes, decoration: const InputDecoration(labelText: 'Notas', hintText: 'me perdí 3 km, venía de fiebre…')),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_date == null ? 'Fecha (opcional)' : fmtDay(_date)),
              trailing: const Icon(Icons.edit_calendar),
              onTap: () async {
                final d = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime.now());
                if (d != null) setState(() => _date = dateKey(d));
              },
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (_label.text.trim().isEmpty) return;
              final t = _time.text.trim();
              if (t.isNotEmpty && !isTimeMark(t)) {
                rfSnack(context, 'Tiempo: usa 2:23:02, 25:30 o 5:50/km');
                return;
              }
              Navigator.pop(context, <String, dynamic>{'label': _label.text.trim(), 'time': t, 'notes': _notes.text.trim(), 'date': _date});
            },
            child: const Text('Agregar'),
          ),
        ],
      );
}

class _SpecialDayDialog extends StatefulWidget {
  const _SpecialDayDialog();
  @override
  State<_SpecialDayDialog> createState() => _SpecialDayDialogState();
}

class _SpecialDayDialogState extends State<_SpecialDayDialog> {
  final _label = TextEditingController();
  final _km = TextEditingController();
  String? _date;
  String _kind = 'long';

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Día especial'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _label, decoration: const InputDecoration(labelText: 'Qué es', hintText: 'Cumpleaños'), onChanged: (_) => setState(() {})),
          TextField(controller: _km, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Km', suffixText: 'km')),
          DropdownButtonFormField<String>(
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Cuenta como'),
            items: [for (final k in const ['long', 'quality', 'easy']) DropdownMenuItem(value: k, child: Text(dayKindLabel(k)))],
            onChanged: (v) => setState(() => _kind = v ?? 'long'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_date == null ? 'Elige la fecha' : fmtDay(_date)),
            trailing: const Icon(Icons.edit_calendar),
            onTap: () async {
              final now = DateTime.now();
              final d = await showDatePicker(context: context, initialDate: now, firstDate: now.subtract(const Duration(days: 30)), lastDate: DateTime(now.year + 2));
              if (d != null) setState(() => _date = dateKey(d));
            },
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: _date == null || _label.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, <String, dynamic>{
                      'date': _date,
                      'label': _label.text.trim(),
                      'km': double.tryParse(_km.text.replaceAll(',', '.')),
                      'kind': _kind,
                    }),
            child: const Text('Agregar'),
          ),
        ],
      );
}
