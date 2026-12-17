import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/run_features_api.dart';
import '../rf_common.dart';
import 'event_common.dart';

/// Una categoría editable (5K, 10K…).
class _Cat {
  final String? id;
  final TextEditingController name, km, price, capacity, minAge, bibStart;

  _Cat({this.id, String name = '', num? km, num? price, num? capacity, num? minAge, num? bibStart})
    : name = TextEditingController(text: name),
      km = TextEditingController(text: _n(km)),
      price = TextEditingController(text: _n(price)),
      capacity = TextEditingController(text: _n(capacity)),
      minAge = TextEditingController(text: _n(minAge)),
      bibStart = TextEditingController(text: _n(bibStart));

  static String _n(num? v) => v == null || v == 0 ? '' : (v == v.roundToDouble() ? '${v.toInt()}' : '$v');

  Map<String, dynamic> toJson() => {
    if (id != null) '_id': id,
    'name': name.text.trim(),
    'distanceKm': double.tryParse(km.text.replaceAll(',', '.')) ?? 0,
    'price': double.tryParse(price.text.replaceAll(',', '.')) ?? 0,
    'capacity': int.tryParse(capacity.text) ?? 0,
    'minAge': int.tryParse(minAge.text) ?? 0,
    'bibStart': int.tryParse(bibStart.text),
  };

  void dispose() {
    for (final c in [name, km, price, capacity, minAge, bibStart]) {
      c.dispose();
    }
  }
}

/// Una pregunta extra del formulario.
class _Field {
  final String? key;
  final TextEditingController label, options;
  String type;
  bool required;

  _Field({this.key, String label = '', this.type = 'text', this.required = false, List? options})
    : label = TextEditingController(text: label),
      options = TextEditingController(text: (options ?? const []).join(', '));

  Map<String, dynamic> toJson() => {
    if (key != null) 'key': key,
    'label': label.text.trim(),
    'type': type,
    'required': required,
    'options': options.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
  };

  void dispose() {
    label.dispose();
    options.dispose();
  }
}

const Map<String, String> _fieldTypes = {
  'text': 'Texto',
  'number': 'Número',
  'select': 'Lista de opciones',
  'checkbox': 'Casilla (sí/no)',
};

/// Crear o editar un evento con inscripción pública: categorías con precio y
/// cupo, pago por Yape/Plin, talla de polo, preguntas extra y deslinde.
/// Devuelve `true` al guardar.
class EventFormScreen extends StatefulWidget {
  final String clubId;

  /// Evento a editar (de `GET /clubs/:id/events/:eid`).
  final Map<String, dynamic>? event;

  const EventFormScreen({super.key, required this.clubId, this.event});

  bool get editing => event != null;

  @override
  State<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends State<EventFormScreen> {
  final _api = RunFeaturesApi.instance;
  late final TextEditingController _title, _description, _place, _phone, _holder, _instructions, _waiver;
  late DateTime _date;
  DateTime? _closes;
  late final List<_Cat> _cats;
  late final List<_Field> _fields;
  late final Set<String> _methods;
  bool _askShirt = true;
  bool _publish = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    final pay = (e?['payment'] as Map?) ?? const {};
    _title = TextEditingController(text: e?['title']?.toString() ?? '');
    _description = TextEditingController(text: e?['description']?.toString() ?? '');
    _place = TextEditingController(text: e?['place']?.toString() ?? '');
    _phone = TextEditingController(text: pay['phone']?.toString() ?? '');
    _holder = TextEditingController(text: pay['holderName']?.toString() ?? '');
    _instructions = TextEditingController(text: pay['instructions']?.toString() ?? '');
    _waiver = TextEditingController(text: e?['waiver']?.toString() ?? '');
    _methods = {...((pay['methods'] as List?) ?? const ['yape', 'plin']).map((m) => m.toString())};
    _askShirt = e == null ? true : e['askShirtSize'] == true;
    _publish = e == null ? true : e['status'] != 'draft';
    final d = parseDate(e?['date']);
    final t = DateTime.now().add(const Duration(days: 30));
    _date = d ?? DateTime(t.year, t.month, t.day, 7);
    // Si cierra cuando empieza el evento, no hay fecha de cierre propia.
    final closes = parseDate(e?['registrationClosesAt']);
    _closes = closes != null && d != null && closes.isBefore(d) ? closes : null;
    _cats =
        e == null
            ? [_Cat(name: '5K', km: 5), _Cat(name: '10K', km: 10)]
            : [
              for (final c in (e['categories'] as List).cast<Map>())
                _Cat(
                  id: c['_id']?.toString(),
                  name: c['name'].toString(),
                  km: c['distanceKm'] as num?,
                  price: c['price'] as num?,
                  capacity: c['capacity'] as num?,
                  minAge: c['minAge'] as num?,
                  bibStart: c['bibStart'] as num?,
                ),
            ];
    _fields = [
      for (final f in ((e?['customFields'] as List?) ?? const []).cast<Map>())
        _Field(
          key: f['key']?.toString(),
          label: f['label'].toString(),
          type: f['type']?.toString() ?? 'text',
          required: f['required'] == true,
          options: f['options'] as List?,
        ),
    ];
  }

  @override
  void dispose() {
    for (final c in [_title, _description, _place, _phone, _holder, _instructions, _waiver]) {
      c.dispose();
    }
    for (final c in _cats) {
      c.dispose();
    }
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _paid => _cats.any((c) => (double.tryParse(c.price.text.replaceAll(',', '.')) ?? 0) > 0);

  Future<DateTime?> _pickDateTime(DateTime initial) async {
    final d = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(DateTime.now()) ? DateTime.now() : initial,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 540)),
    );
    if (d == null || !mounted) return null;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
    return DateTime(d.year, d.month, d.day, t?.hour ?? initial.hour, t?.minute ?? initial.minute);
  }

  Map<String, dynamic> _body() => {
    'title': _title.text.trim(),
    'description': _description.text.trim(),
    'date': _date.toUtc().toIso8601String(),
    'place': _place.text.trim(),
    'registrationClosesAt': _closes?.toUtc().toIso8601String(),
    'categories': _cats.map((c) => c.toJson()).toList(),
    'payment': {
      'methods': _methods.toList(),
      'phone': _phone.text.trim(),
      'holderName': _holder.text.trim(),
      'instructions': _instructions.text.trim(),
    },
    'askShirtSize': _askShirt,
    'customFields': _fields.map((f) => f.toJson()).toList(),
    'waiver': _waiver.text.trim(),
    // Al editar no se cambia el estado (cerrar/reabrir va en el panel del evento).
    if (!widget.editing) 'status': _publish ? 'published' : 'draft',
    if (widget.editing && widget.event!['status'] == 'draft' && _publish) 'status': 'published',
  };

  Future<void> _save() async {
    if (_title.text.trim().length < 3) return rfSnack(context, 'Ponle un nombre al evento');
    if (_cats.isEmpty || _cats.any((c) => c.name.text.trim().isEmpty)) {
      return rfSnack(context, 'Cada categoría necesita un nombre (ej. 5K)');
    }
    if (_paid && _phone.text.trim().isEmpty && !_methods.contains('efectivo')) {
      return rfSnack(context, 'Escribe el número de Yape/Plin donde te pagarán');
    }
    setState(() => _saving = true);
    try {
      if (widget.editing) {
        await _api.updateEvent(widget.clubId, widget.event!['_id'].toString(), _body());
        if (mounted) rfSnack(context, 'Evento actualizado');
      } else {
        final r = await _api.createEvent(widget.clubId, _body());
        if (mounted) {
          final ev = r['event'] as Map;
          if (_publish) {
            await copyEventLink(context, ev['url'].toString());
          } else {
            rfSnack(context, 'Guardado como borrador');
          }
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.editing ? 'Editar evento' : 'Nuevo evento')),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 900;
          final left = [..._basics(), ..._categories()];
          final right = [..._payment(), ..._form()];
          final content =
              wide
                  ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
                      const SizedBox(width: 24),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
                    ],
                  )
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...left, ...right]);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      content,
                      if (!widget.editing || widget.event!['status'] == 'draft')
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _publish,
                          onChanged: (v) => setState(() => _publish = v),
                          title: const Text('Abrir inscripciones ahora'),
                          subtitle: const Text('Si lo apagas, queda como borrador y nadie lo ve.'),
                        ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _saving ? null : _save,
                        child:
                            _saving
                                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                : Text(
                                  widget.editing
                                      ? 'Guardar cambios'
                                      : _publish
                                      ? 'Publicar y copiar enlace'
                                      : 'Guardar borrador',
                                ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _basics() => [
    const RfSectionTitle('El evento'),
    TextField(
      controller: _title,
      maxLength: 80,
      decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Corre por Lima 10K'),
    ),
    TextField(
      controller: _description,
      maxLines: 4,
      minLines: 2,
      maxLength: 2000,
      decoration: const InputDecoration(labelText: 'Descripción', hintText: 'Kit, causa solidaria, horarios de entrega…'),
    ),
    TextField(
      controller: _place,
      maxLength: 120,
      decoration: const InputDecoration(labelText: 'Lugar de largada', hintText: 'Parque Kennedy, Miraflores'),
    ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.event),
      title: Text(fmtDayTime(_date)),
      subtitle: const Text('Fecha y hora de largada'),
      trailing: const Icon(Icons.edit_calendar),
      onTap: () async {
        final d = await _pickDateTime(_date);
        if (d != null) setState(() => _date = d);
      },
    ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.lock_clock),
      title: Text(_closes == null ? 'Hasta la largada' : fmtDayTime(_closes)),
      subtitle: const Text('Cierre de inscripciones'),
      trailing:
          _closes == null
              ? const Icon(Icons.edit_calendar)
              : IconButton(tooltip: 'Quitar fecha de cierre', icon: const Icon(Icons.close), onPressed: () => setState(() => _closes = null)),
      onTap: () async {
        final d = await _pickDateTime(_closes ?? _date.subtract(const Duration(days: 3)));
        if (d != null) setState(() => _closes = d);
      },
    ),
  ];

  List<Widget> _categories() => [
    RfSectionTitle(
      'Categorías',
      trailing: TextButton.icon(
        onPressed: _cats.length >= 10 ? null : () => setState(() => _cats.add(_Cat())),
        icon: const Icon(Icons.add),
        label: const Text('Agregar'),
      ),
    ),
    for (final c in _cats)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: RfCard(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(controller: c.name, decoration: const InputDecoration(labelText: 'Nombre (ej. 10K)')),
                  ),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: _num(c.km, 'Km', decimal: true)),
                  IconButton(
                    tooltip: 'Quitar categoría',
                    onPressed: _cats.length <= 1 ? null : () => setState(() => _cats.remove(c)),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _num(c.price, 'Precio S/', decimal: true, hint: '0 = gratis', onChanged: true)),
                  const SizedBox(width: 8),
                  Expanded(child: _num(c.capacity, 'Cupo', hint: 'Sin límite')),
                  const SizedBox(width: 8),
                  Expanded(child: _num(c.minAge, 'Edad mín.')),
                  const SizedBox(width: 8),
                  Expanded(child: _num(c.bibStart, 'Dorsal desde', hint: 'Auto')),
                  const SizedBox(width: 44),
                ],
              ),
            ],
          ),
        ),
      ),
  ];

  Widget _num(TextEditingController c, String label, {bool decimal = false, String? hint, bool onChanged = false}) {
    return TextField(
      controller: c,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      onChanged: onChanged ? (_) => setState(() {}) : null,
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
  }

  List<Widget> _payment() => [
    const RfSectionTitle('Pago'),
    if (!_paid)
      Text(
        'Todas las categorías son gratis: las inscripciones se confirman solas.',
        style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
      )
    else ...[
      Wrap(
        spacing: 8,
        children: [
          for (final m in kPaymentMethodLabels.entries)
            FilterChip(
              label: Text(m.value, style: TextStyle(color: _methods.contains(m.key) ? AppTheme.background : null)),
              selected: _methods.contains(m.key),
              onSelected:
                  (v) => setState(() {
                    if (v) {
                      _methods.add(m.key);
                    } else if (_methods.length > 1) {
                      _methods.remove(m.key);
                    }
                  }),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Celular Yape/Plin', hintText: '987 654 321'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(controller: _holder, decoration: const InputDecoration(labelText: 'A nombre de')),
          ),
        ],
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _instructions,
        maxLines: 2,
        decoration: const InputDecoration(
          labelText: 'Indicaciones (opcional)',
          hintText: 'Pon tu DNI en el mensaje del Yape. Cuenta BCP para transferencias: …',
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'La persona sube su número de operación o captura y tú lo apruebas en el panel del evento.',
        style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
      ),
    ],
  ];

  List<Widget> _form() => [
    const RfSectionTitle('Formulario'),
    Text(
      'Siempre se pide: nombre, documento, correo, celular, fecha de nacimiento, sexo y contacto de emergencia.',
      style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: _askShirt,
      onChanged: (v) => setState(() => _askShirt = v),
      title: const Text('Pedir talla de polo'),
    ),
    for (final f in _fields)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: RfCard(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: f.label,
                      decoration: const InputDecoration(labelText: 'Pregunta', hintText: '¿Perteneces a algún team?'),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Quitar pregunta',
                    onPressed: () => setState(() => _fields.remove(f)),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
              Row(
                children: [
                  DropdownButton<String>(
                    value: f.type,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final t in _fieldTypes.entries) DropdownMenuItem(value: t.key, child: Text(t.value)),
                    ],
                    onChanged: (v) => setState(() => f.type = v ?? 'text'),
                  ),
                  const Spacer(),
                  const Text('Obligatoria'),
                  Switch(value: f.required, onChanged: (v) => setState(() => f.required = v)),
                ],
              ),
              if (f.type == 'select')
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextField(
                    controller: f.options,
                    decoration: const InputDecoration(labelText: 'Opciones separadas por coma', hintText: 'Sí, No'),
                  ),
                ),
            ],
          ),
        ),
      ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _fields.length >= 10 ? null : () => setState(() => _fields.add(_Field())),
        icon: const Icon(Icons.add),
        label: const Text('Agregar pregunta'),
      ),
    ),
    const SizedBox(height: 8),
    TextField(
      controller: _waiver,
      maxLines: 5,
      minLines: 3,
      maxLength: 3000,
      decoration: const InputDecoration(
        labelText: 'Deslinde de responsabilidad',
        hintText: 'Vacío = texto estándar (salud, riesgos, uso de fotos)',
        alignLabelWithHint: true,
      ),
    ),
  ];
}
