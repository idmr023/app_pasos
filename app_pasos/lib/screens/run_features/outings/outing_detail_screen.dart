import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/theme.dart';
import '../../../services/outing_reminders.dart';
import '../../../services/run_features_api.dart';
import '../../../widgets/ui_kit.dart';
import '../rf_common.dart';
import 'outing_form_screen.dart';
import 'outing_map.dart';

/// ¿Está abierto el check-in propio? (1 h antes a 3 h después; igual que el backend).
bool outingCheckinOpen(DateTime date, [DateTime? now]) {
  final t = now ?? DateTime.now();
  return !t.isBefore(date.subtract(const Duration(hours: 1))) && !t.isAfter(date.add(const Duration(hours: 3)));
}

/// ¿El organizador puede pasar lista? (desde 1 h antes hasta 7 días después).
bool outingRollCallOpen(DateTime date, [DateTime? now]) {
  final t = now ?? DateTime.now();
  return !t.isBefore(date.subtract(const Duration(hours: 1))) && !t.isAfter(date.add(const Duration(days: 7)));
}

/// Detalle de una salida grupal: mapa, inscripción por grupo de ritmo,
/// "Llegué" (check-in con GPS) y, para organizadores, pasar lista.
/// Devuelve `true` si algo cambió.
class OutingDetailScreen extends StatefulWidget {
  final String clubId;
  final String outingId;

  const OutingDetailScreen({super.key, required this.clubId, required this.outingId});

  @override
  State<OutingDetailScreen> createState() => _OutingDetailScreenState();
}

class _OutingDetailScreenState extends State<OutingDetailScreen> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();
  final _api = RunFeaturesApi.instance;
  bool _changed = false;
  bool _busy = false;

  Future<void> _act(Future<void> Function() f, [String? done]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      _changed = true;
      if (done != null && mounted) rfSnack(context, done);
      await _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rsvp(bool going, [String? group]) =>
      _act(() async {
        await _api.outingRsvp(widget.clubId, widget.outingId, going: going, paceGroup: group);
        OutingReminders.instance.sync(); // reprograma los avisos (no bloquea)
      }, going ? '¡Te esperamos! 🏃' : null);

  Future<void> _checkin() => _act(() async {
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      throw Exception('Permite el acceso a tu ubicación para marcar que llegaste');
    }
    final pos = await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 20));
    await _api.outingCheckin(widget.clubId, widget.outingId, lat: pos.latitude, lng: pos.longitude);
  }, '¡Asistencia marcada! ✅');

  Future<void> _edit(Map<String, dynamic> o, bool canManage) async {
    final ok = await pushScreen<bool>(context, OutingFormScreen(clubId: widget.clubId, canManage: canManage, outing: o));
    if (ok == true) {
      _changed = true;
      await _key.currentState?.reload();
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder:
            (ctx) => AlertDialog(
              title: Text(title),
              content: Text(body),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Volver')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
              ],
            ),
      ) ==
      true;

  Future<void> _cancel() async {
    if (!await _confirm('Cancelar salida', 'Los inscritos verán que se canceló.', 'Cancelar salida')) return;
    await _act(() => _api.cancelOuting(widget.clubId, widget.outingId), 'Salida cancelada');
  }

  Future<void> _stopSeries(String seriesId) async {
    if (!await _confirm(
      'Dejar de repetir',
      'Se cancelan las próximas salidas de esta serie. Las pasadas y su asistencia se conservan.',
      'Dejar de repetir',
    )) {
      return;
    }
    await _act(() => _api.stopSeries(widget.clubId, seriesId), 'La salida ya no se repite');
  }

  void _directions(Map o) {
    final loc = locationFromJson(o['location']);
    if (loc == null) return;
    launchUrl(
      Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${loc.latitude},${loc.longitude}'),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Salida grupal')),
        body: LoadBuilder<Map<String, dynamic>>(
          key: _key,
          load: () => _api.clubOuting(widget.clubId, widget.outingId),
          builder: (context, d, reload) {
            final o = Map<String, dynamic>.from(d['outing'] as Map);
            final canManage = d['canManage'] == true;
            final canEdit = d['canEdit'] == true;
            return LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 900;
                final info = _info(o, canManage, canEdit);
                final people = _people(o, canManage);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: info)),
                          const SizedBox(width: 24),
                          Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: people)),
                        ],
                      )
                    else
                      ...[...info, ...people],
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  List<Widget> _info(Map<String, dynamic> o, bool canManage, bool canEdit) {
    final date = parseDate(o['date']) ?? DateTime.now();
    final cancelled = o['cancelled'] == true;
    final going = o['going'] == true;
    final checkedIn = o['checkedIn'] == true;
    final groups = ((o['paceGroups'] as List?) ?? const []).map((e) => e.toString()).toList();
    final capacity = (o['capacity'] as num?)?.toInt() ?? 0;
    final attendees = (o['attendees'] as num?)?.toInt() ?? 0;
    final full = capacity > 0 && attendees >= capacity && !going;
    final past = DateTime.now().isAfter(date.add(const Duration(hours: 3)));
    final loc = locationFromJson(o['location']);
    final route = routeFromJson(o['route']);
    final km = (o['distanceKm'] as num?) ?? 0;

    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o['title'].toString(), style: AppTheme.headlineMedium),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(fmtDayTime(date), style: AppTheme.bodyMedium),
                    if (o['recurring'] == true) ...[
                      const SizedBox(width: 8),
                      const Icon(Icons.repeat, size: 16, color: AppTheme.grey),
                      Text(' Semanal', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (canEdit && !cancelled)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'edit') _edit(o, canManage);
                if (v == 'cancel') _cancel();
                if (v == 'stop') _stopSeries(o['seriesId'].toString());
              },
              itemBuilder:
                  (_) => [
                    const PopupMenuItem(value: 'edit', child: Text('Editar')),
                    const PopupMenuItem(value: 'cancel', child: Text('Cancelar esta salida')),
                    if (canManage && o['recurring'] == true && o['seriesId'] != null)
                      const PopupMenuItem(value: 'stop', child: Text('Dejar de repetir')),
                  ],
            ),
        ],
      ),
      if (cancelled)
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppTheme.error.withValues(alpha: 0.12),
            border: Border.all(color: AppTheme.error),
            borderRadius: AppTheme.corners,
          ),
          child: Text('Esta salida fue cancelada', style: AppTheme.titleMedium.copyWith(color: AppTheme.error)),
        ),
      if ((o['description'] as String?)?.isNotEmpty == true)
        Padding(padding: const EdgeInsets.only(top: 10), child: Text(o['description'], style: AppTheme.bodyMedium)),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(child: StatBlock(value: attendees.toString(), unit: capacity > 0 ? '/ $capacity' : null, label: 'van')),
          Expanded(child: StatBlock(value: (o['checkins'] ?? 0).toString(), label: 'llegaron')),
          Expanded(child: StatBlock(value: km > 0 ? km.toStringAsFixed(1) : '—', unit: km > 0 ? 'km' : null, label: 'distancia')),
        ],
      ),
      const SizedBox(height: 12),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.location_on, color: AppTheme.primary),
        title: Text(o['meetingPoint']?.toString().isNotEmpty == true ? o['meetingPoint'] : 'Punto de encuentro por confirmar'),
        trailing:
            loc == null
                ? null
                : TextButton.icon(
                  onPressed: () => _directions(o),
                  icon: const Icon(Icons.directions, size: 18),
                  label: const Text('Cómo llegar'),
                ),
      ),
      if (loc != null || route.length > 1)
        SizedBox(height: 240, child: OutingMap(meetingPoint: loc, route: route)),
      if (!cancelled && !past) ...[
        const SectionLabel('Tu lugar', padding: EdgeInsets.fromLTRB(0, 20, 0, 8)),
        if (groups.isNotEmpty) ...[
          Text(going ? 'Tu grupo de ritmo' : 'Elige tu grupo de ritmo', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final g in groups)
                ChoiceChip(
                  label: Text(
                    g,
                    style: TextStyle(color: o['myPaceGroup'] == g ? AppTheme.background : AppTheme.white),
                  ),
                  selected: o['myPaceGroup'] == g,
                  onSelected: _busy || full ? null : (_) => _rsvp(true, g),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (going)
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _rsvp(false),
            icon: const Icon(Icons.check),
            label: Text(o['myPaceGroup'] != null ? 'Voy · grupo ${o['myPaceGroup']} (toca para salir)' : 'Voy (toca para salir)'),
          )
        else
          ElevatedButton.icon(
            onPressed: _busy || full ? null : () => _rsvp(true),
            icon: const Icon(Icons.directions_run),
            label: Text(full ? 'Cupo lleno' : 'Me apunto'),
          ),
      ],
      if (!cancelled && outingCheckinOpen(date)) ...[
        const SizedBox(height: 10),
        checkedIn
            ? Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.tertiary.withValues(alpha: 0.12),
                border: Border.all(color: AppTheme.tertiary),
                borderRadius: AppTheme.corners,
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified, color: AppTheme.tertiary),
                  const SizedBox(width: 8),
                  Text('Asistencia marcada', style: AppTheme.titleMedium.copyWith(color: AppTheme.tertiary)),
                ],
              ),
            )
            : ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.tertiary),
              onPressed: _busy ? null : _checkin,
              icon: const Icon(Icons.how_to_reg),
              label: const Text('Llegué al punto de encuentro'),
            ),
        if (!checkedIn && loc != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Usa tu GPS: tienes que estar a menos de 300 m del punto.',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
          ),
      ],
    ];
  }

  List<Widget> _people(Map<String, dynamic> o, bool canManage) {
    final date = parseDate(o['date']) ?? DateTime.now();
    final people = ((o['people'] as List?) ?? const []).cast<Map>();
    final rollCall = canManage && o['cancelled'] != true && outingRollCallOpen(date);
    // Agrupados por grupo de ritmo, en el orden de la salida.
    final order = [...((o['paceGroups'] as List?) ?? const []).map((e) => e.toString()), null];
    final byGroup = <String?, List<Map>>{};
    for (final p in people) {
      final g = order.contains(p['paceGroup']) ? p['paceGroup'] as String? : null;
      byGroup.putIfAbsent(g, () => []).add(p);
    }
    return [
      SectionLabel(
        'Quiénes van (${people.length})',
        padding: const EdgeInsets.fromLTRB(0, 20, 0, 4),
        trailing:
            rollCall
                ? Text('Pasar lista', style: AppTheme.mono(size: 11, color: AppTheme.primary))
                : null,
      ),
      if (people.isEmpty)
        Text('Nadie se ha apuntado todavía.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
      for (final g in order)
        if (byGroup[g]?.isNotEmpty == true) ...[
          if (order.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 2),
              child: Text(
                g == null ? 'Sin grupo' : 'Grupo $g',
                style: AppTheme.mono(size: 12, weight: FontWeight.w700, color: AppTheme.grey),
              ),
            ),
          for (final p in byGroup[g]!)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 16,
                backgroundColor: p['checkedIn'] == true ? AppTheme.tertiary : AppTheme.surfaceAlt,
                child:
                    p['checkedIn'] == true
                        ? const Icon(Icons.check, size: 18, color: Colors.black)
                        : Text((p['name']?.toString() ?? '?').characters.first.toUpperCase(), style: AppTheme.bodySmall),
              ),
              title: Text(p['name']?.toString() ?? ''),
              subtitle:
                  p['walkIn'] == true
                      ? Text('Llegó sin apuntarse', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))
                      : null,
              trailing:
                  rollCall
                      ? Checkbox(
                        value: p['checkedIn'] == true,
                        onChanged:
                            _busy
                                ? null
                                : (v) => _act(
                                  () => _api.outingMark(widget.clubId, widget.outingId, p['_id'].toString(), v == true),
                                ),
                      )
                      : null,
            ),
        ],
    ];
  }
}
