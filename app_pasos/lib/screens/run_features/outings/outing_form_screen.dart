import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../config/theme.dart';
import '../../../services/run_features_api.dart';
import '../../../utils/gpx_picker.dart';
import '../../../widgets/ui_kit.dart';
import '../rf_common.dart';
import 'outing_map.dart';

/// Días de la semana en el orden de la app (lunes primero) con su número del
/// backend (0 = domingo … 6 = sábado).
const List<(int, String)> kWeekdays = [(1, 'L'), (2, 'M'), (3, 'M'), (4, 'J'), (5, 'V'), (6, 'S'), (0, 'D')];
const List<String> kWeekdayNames = ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];

/// Grupos de ritmo sugeridos (min/km).
const List<String> kSuggestedPaceGroups = ['5:00', '5:30', '6:00', '6:30', '7:00', 'Caminata'];

/// Crear o editar una salida grupal: única o recurrente (solo organizadores),
/// punto de encuentro en el mapa, ruta .gpx, grupos de ritmo y cupo.
/// Devuelve `true` al guardar.
class OutingFormScreen extends StatefulWidget {
  final String clubId;
  final bool canManage;

  /// Detalle de la salida a editar (de `GET /clubs/:id/outings/:oid`).
  final Map<String, dynamic>? outing;

  const OutingFormScreen({super.key, required this.clubId, required this.canManage, this.outing});

  bool get editing => outing != null;

  @override
  State<OutingFormScreen> createState() => _OutingFormScreenState();
}

class _OutingFormScreenState extends State<OutingFormScreen> {
  final _api = RunFeaturesApi.instance;
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _place;
  late final TextEditingController _distance;
  late final TextEditingController _capacity;
  final _newGroup = TextEditingController();

  bool _recurring = false;
  final Set<int> _weekdays = {2, 4};
  TimeOfDay _time = const TimeOfDay(hour: 6, minute: 0);
  DateTime? _until;
  late DateTime _date;
  LatLng? _point;
  List<LatLng> _route = [];
  String? _routeName;
  late List<String> _groups;
  bool _applyToSeries = true;
  bool _saving = false;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    final o = widget.outing;
    _title = TextEditingController(text: o?['title']?.toString() ?? 'Salida grupal');
    _description = TextEditingController(text: o?['description']?.toString() ?? '');
    _place = TextEditingController(text: o?['meetingPoint']?.toString() ?? '');
    final km = (o?['distanceKm'] as num?) ?? 0;
    _distance = TextEditingController(text: km > 0 ? km.toString() : '');
    final cap = (o?['capacity'] as num?) ?? 0;
    _capacity = TextEditingController(text: cap > 0 ? '$cap' : '');
    _point = locationFromJson(o?['location']);
    _route = routeFromJson(o?['route']);
    _groups = ((o?['paceGroups'] as List?) ?? const []).map((e) => e.toString()).toList();
    final d = parseDate(o?['date']);
    if (d != null) {
      _date = d;
    } else {
      final t = DateTime.now().add(const Duration(days: 1));
      _date = DateTime(t.year, t.month, t.day, 6);
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _description, _place, _distance, _capacity, _newGroup]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(DateTime.now()) ? DateTime.now() : _date,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_date));
    setState(() => _date = DateTime(d.year, d.month, d.day, t?.hour ?? _date.hour, t?.minute ?? _date.minute));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null) setState(() => _time = t);
  }

  Future<void> _pickUntil() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _until ?? DateTime.now().add(const Duration(days: 90)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (d != null) setState(() => _until = DateTime(d.year, d.month, d.day, 23, 59));
  }

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw Exception('Permite el acceso a tu ubicación');
      }
      final pos = await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 15));
      setState(() => _point = LatLng(pos.latitude, pos.longitude));
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _importGpx() async {
    final r = await pickGpxRoute(context);
    if (r == null || r.points.length < 2) return;
    final simple = r.simplified(1500);
    setState(() {
      _route = simple.points.map((p) => LatLng(p.lat, p.lng)).toList();
      _routeName = r.name;
      _distance.text = r.totalKm.toStringAsFixed(1);
      // Sin punto de encuentro, se usa el inicio de la ruta.
      _point ??= _route.first;
    });
  }

  void _addGroup(String g) {
    final s = g.trim();
    if (s.isEmpty || _groups.length >= 6 || _groups.any((x) => x.toLowerCase() == s.toLowerCase())) return;
    setState(() => _groups.add(s));
    _newGroup.clear();
  }

  Map<String, dynamic> _body() {
    final km = double.tryParse(_distance.text.replaceAll(',', '.'));
    return {
      'title': _title.text.trim(),
      'description': _description.text.trim(),
      'meetingPoint': _place.text.trim(),
      'location': _point == null ? null : {'lat': _point!.latitude, 'lng': _point!.longitude},
      'route': _route.map((p) => [p.latitude, p.longitude]).toList(),
      if (km != null && km > 0) 'distanceKm': km,
      'paceGroups': _groups,
      'capacity': int.tryParse(_capacity.text) ?? 0,
    };
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return rfSnack(context, 'Ponle un título');
    if (_place.text.trim().isEmpty) return rfSnack(context, 'Escribe el punto de encuentro');
    if (_recurring && _weekdays.isEmpty) return rfSnack(context, 'Elige al menos un día');
    setState(() => _saving = true);
    try {
      final body = _body();
      if (widget.editing) {
        final o = widget.outing!;
        if (o['recurring'] != true) body['date'] = _date.toUtc().toIso8601String();
        if (o['recurring'] == true) body['applyToSeries'] = _applyToSeries;
        await _api.updateOuting(widget.clubId, o['_id'].toString(), body);
        if (mounted) rfSnack(context, 'Salida actualizada');
      } else if (_recurring) {
        body['recurrence'] = {
          'weekdays': _weekdays.toList(),
          'time': '${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}',
          'tzOffsetMin': DateTime.now().timeZoneOffset.inMinutes,
          if (_until != null) 'until': _until!.toUtc().toIso8601String(),
        };
        final r = await _api.createOuting(widget.clubId, body);
        if (mounted) {
          rfSnack(
            context,
            r['nextDate'] != null ? 'Salida recurrente creada. Próxima: ${fmtDayTime(r['nextDate'])}' : 'Salida recurrente creada',
          );
        }
      } else {
        body['date'] = _date.toUtc().toIso8601String();
        await _api.createOuting(widget.clubId, body);
        if (mounted) rfSnack(context, 'Salida programada 🏃‍♀️🏃');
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
    final recurringOuting = widget.outing?['recurring'] == true;
    return Scaffold(
      appBar: AppBar(title: Text(widget.editing ? 'Editar salida' : 'Programar salida')),
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 900;
          final form = _formFields(recurringOuting);
          final map = _mapSection(height: wide ? 420 : 240);
          final content =
              wide
                  ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: form)),
                      const SizedBox(width: 24),
                      Expanded(child: map),
                    ],
                  )
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...form, map]);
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
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: _saving ? null : _save,
                        child:
                            _saving
                                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                : Text(widget.editing ? 'Guardar cambios' : 'Programar salida'),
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

  List<Widget> _formFields(bool recurringOuting) {
    return [
      TextField(controller: _title, decoration: const InputDecoration(labelText: 'Título'), maxLength: 60),
      TextField(
        controller: _description,
        decoration: const InputDecoration(labelText: 'Detalles (opcional)', hintText: 'Qué llevar, hidratación, etc.'),
        maxLength: 500,
        maxLines: 2,
      ),
      const SectionLabel('Cuándo', padding: EdgeInsets.fromLTRB(0, 8, 0, 8)),
      if (!widget.editing && widget.canManage)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Se repite cada semana'),
          subtitle: Text(
            'Ej. martes y jueves 6:00. Se generan solas las próximas 2 semanas.',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
          ),
          value: _recurring,
          onChanged: (v) => setState(() => _recurring = v),
        ),
      if (_recurring) ...[
        Wrap(
          spacing: 6,
          children: [
            for (final (n, l) in kWeekdays)
              FilterChip(
                // El tema pinta el chip elegido en blanco: el texto va oscuro.
                label: Text(
                  l,
                  style: TextStyle(color: _weekdays.contains(n) ? AppTheme.background : AppTheme.white),
                ),
                tooltip: kWeekdayNames[n],
                selected: _weekdays.contains(n),
                onSelected: (v) => setState(() => v ? _weekdays.add(n) : _weekdays.remove(n)),
              ),
          ],
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.schedule),
          title: Text('A las ${_time.format(context)}'),
          onTap: _pickTime,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_busy),
          title: Text(_until == null ? 'Sin fecha de fin' : 'Hasta el ${fmtDay(_until)}'),
          trailing:
              _until == null
                  ? null
                  : IconButton(tooltip: 'Quitar fecha de fin', icon: const Icon(Icons.close), onPressed: () => setState(() => _until = null)),
          onTap: _pickUntil,
        ),
      ] else
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event),
          title: Text(fmtDayTime(_date)),
          subtitle: recurringOuting ? const Text('Fecha fija: es parte de una salida recurrente') : null,
          onTap: recurringOuting ? null : _pickDate,
        ),
      if (recurringOuting)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _applyToSeries,
          onChanged: (v) => setState(() => _applyToSeries = v ?? false),
          title: const Text('Aplicar también a las próximas salidas de la serie'),
        ),
      const SectionLabel('Dónde', padding: EdgeInsets.fromLTRB(0, 16, 0, 8)),
      TextField(
        controller: _place,
        decoration: const InputDecoration(labelText: 'Punto de encuentro', hintText: 'Parque Kennedy, frente a la iglesia'),
        maxLength: 120,
      ),
      const SectionLabel('Recorrido y grupos', padding: EdgeInsets.fromLTRB(0, 8, 0, 8)),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _distance,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Distancia (km)'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _capacity,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Cupo', hintText: 'Vacío = sin límite'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Text('Grupos de ritmo (min/km)', style: AppTheme.titleMedium),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final g in _groups) InputChip(label: Text(g), onDeleted: () => setState(() => _groups.remove(g))),
          for (final g in kSuggestedPaceGroups.where((s) => !_groups.contains(s)))
            if (_groups.length < 6) ActionChip(avatar: const Icon(Icons.add, size: 16), label: Text(g), onPressed: () => _addGroup(g)),
        ],
      ),
      if (_groups.length < 6)
        TextField(
          controller: _newGroup,
          decoration: InputDecoration(
            labelText: 'Otro grupo',
            suffixIcon: IconButton(tooltip: 'Agregar grupo', icon: const Icon(Icons.add), onPressed: () => _addGroup(_newGroup.text)),
          ),
          maxLength: 20,
          onSubmitted: _addGroup,
        ),
    ];
  }

  Widget _mapSection({required double height}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Mapa', padding: EdgeInsets.fromLTRB(0, 16, 0, 8)),
        Text(
          _point == null ? 'Toca el mapa para marcar el punto de encuentro.' : 'Punto marcado. Toca otra parte para moverlo.',
          style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: height,
          child: OutingMap(meetingPoint: _point, route: _route, onTap: (p) => setState(() => _point = p)),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _locating ? null : _useMyLocation,
              icon: const Icon(Icons.my_location, size: 18),
              label: Text(_locating ? 'Buscando…' : 'Mi ubicación'),
            ),
            OutlinedButton.icon(
              onPressed: _importGpx,
              icon: const Icon(Icons.route, size: 18),
              label: Text(_route.isEmpty ? 'Importar ruta .gpx' : 'Cambiar ruta'),
            ),
            if (_route.isNotEmpty)
              TextButton.icon(
                onPressed: () => setState(() {
                  _route = [];
                  _routeName = null;
                }),
                icon: const Icon(Icons.close, size: 18),
                label: const Text('Quitar ruta'),
              ),
          ],
        ),
        if (_routeName != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Ruta: $_routeName', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          ),
      ],
    );
  }
}
