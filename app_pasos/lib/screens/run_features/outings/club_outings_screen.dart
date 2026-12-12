import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/run_features_api.dart';
import '../../../widgets/ui_kit.dart';
import '../rf_common.dart';
import 'outing_detail_screen.dart';
import 'outing_form_screen.dart';

/// Tarjeta de una salida en listas: fecha, punto, inscritos/cupo y estado.
class OutingTile extends StatelessWidget {
  final Map o;
  final VoidCallback onTap;

  const OutingTile({super.key, required this.o, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final date = parseDate(o['date']);
    final cancelled = o['cancelled'] == true;
    final capacity = (o['capacity'] as num?)?.toInt() ?? 0;
    final km = (o['distanceKm'] as num?) ?? 0;
    final checkins = (o['checkins'] as num?)?.toInt() ?? 0;
    final past = date != null && DateTime.now().isAfter(date.add(const Duration(hours: 3)));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RfCard(
        padding: const EdgeInsets.all(12),
        onTap: onTap,
        child: Row(
          children: [
            // Bloque de fecha.
            Container(
              width: 52,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: cancelled ? AppTheme.surfaceAlt : AppTheme.primary.withValues(alpha: 0.14),
                borderRadius: AppTheme.corners,
              ),
              child: Column(
                children: [
                  Text(
                    date == null ? '' : weekdayShort[date.weekday - 1].toUpperCase(),
                    style: AppTheme.mono(size: 10, color: cancelled ? AppTheme.darkGrey : AppTheme.primary),
                  ),
                  Text('${date?.day ?? ''}', style: AppTheme.counterMedium.copyWith(fontSize: 20)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          o['title'].toString(),
                          style: AppTheme.titleMedium.copyWith(
                            decoration: cancelled ? TextDecoration.lineThrough : null,
                            color: cancelled ? AppTheme.darkGrey : null,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (o['recurring'] == true) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.repeat, size: 14, color: AppTheme.grey),
                      ],
                    ],
                  ),
                  Text(
                    [
                      if (date != null) '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}',
                      if ((o['meetingPoint'] as String?)?.isNotEmpty == true) o['meetingPoint'],
                    ].join(' · '),
                    style: AppTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    cancelled
                        ? 'Cancelada'
                        : [
                          capacity > 0 ? '${o['attendees']}/$capacity van' : '${o['attendees']} van',
                          if (past || checkins > 0) '$checkins llegaron',
                          if (km > 0) '${km.toStringAsFixed(1)} km',
                          if ((o['paceGroups'] as List?)?.isNotEmpty == true) '${(o['paceGroups'] as List).length} grupos',
                        ].join(' · '),
                    style: AppTheme.bodySmall.copyWith(color: cancelled ? AppTheme.error : AppTheme.grey),
                  ),
                ],
              ),
            ),
            if (!cancelled && o['checkedIn'] == true)
              const Icon(Icons.verified, color: AppTheme.tertiary)
            else if (!cancelled && o['going'] == true)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(border: Border.all(color: AppTheme.tertiary), borderRadius: AppTheme.corners),
                child: Text(
                  o['myPaceGroup'] != null ? 'Voy · ${o['myPaceGroup']}' : 'Voy',
                  style: AppTheme.mono(size: 11, color: AppTheme.tertiary),
                ),
              )
            else
              const Icon(Icons.chevron_right, color: AppTheme.darkGrey),
          ],
        ),
      ),
    );
  }
}

/// Abre el detalle de una salida; devuelve true si algo cambió.
Future<bool> openOuting(BuildContext context, String clubId, Map o) async =>
    await pushScreen<bool>(context, OutingDetailScreen(clubId: clubId, outingId: o['_id'].toString())) == true;

/// Todas las salidas del club: próximas (2 semanas de recurrentes generadas),
/// pasadas (8 semanas, con asistencia) y, para organizadores, las series.
class ClubOutingsScreen extends StatefulWidget {
  final String clubId;
  final bool canManage;

  const ClubOutingsScreen({super.key, required this.clubId, required this.canManage});

  @override
  State<ClubOutingsScreen> createState() => _ClubOutingsScreenState();
}

class _ClubOutingsScreenState extends State<ClubOutingsScreen> {
  final _api = RunFeaturesApi.instance;
  int _rev = 0;

  void _refresh() => setState(() => _rev++);

  Future<void> _new() async {
    final ok = await pushScreen<bool>(context, OutingFormScreen(clubId: widget.clubId, canManage: widget.canManage));
    if (ok == true) _refresh();
  }

  Widget _list({required bool past}) {
    return LoadBuilder<Map<String, dynamic>>(
      key: ValueKey('$past-$_rev'),
      load: () => _api.clubOutings(widget.clubId, past: past),
      builder: (context, d, reload) {
        final outings = (d['outings'] as List).cast<Map>();
        if (outings.isEmpty) {
          return ListView(
            children: [
              RfEmpty(
                icon: Icons.event_available,
                title: past ? 'Sin salidas pasadas' : 'No hay salidas programadas',
                subtitle: past ? 'Aquí verás las últimas 8 semanas con su asistencia.' : '¡Organiza la primera!',
              ),
            ],
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            for (final o in outings)
              OutingTile(
                o: o,
                onTap: () async {
                  if (await openOuting(context, widget.clubId, o)) _refresh();
                },
              ),
          ],
        );
      },
    );
  }

  Widget _series() {
    return LoadBuilder<Map<String, dynamic>>(
      key: ValueKey('series-$_rev'),
      load: () => _api.clubSeries(widget.clubId),
      builder: (context, d, reload) {
        final series = (d['series'] as List).cast<Map>();
        if (series.isEmpty) {
          return ListView(
            children: const [
              RfEmpty(
                icon: Icons.repeat,
                title: 'Sin salidas recurrentes',
                subtitle: 'Crea una con "Se repite cada semana" (ej. martes y jueves 6:00) y se programan solas.',
              ),
            ],
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            for (final s in series)
              RfCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.repeat, color: AppTheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s['title'].toString(), style: AppTheme.titleMedium),
                          Text(
                            '${_days((s['weekdays'] as List).cast<num>())} · ${s['time']}'
                            '${s['until'] != null ? ' · hasta el ${fmtDay(s['until'])}' : ''}',
                            style: AppTheme.bodySmall,
                          ),
                          if ((s['meetingPoint'] as String?)?.isNotEmpty == true)
                            Text(s['meetingPoint'], style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        try {
                          await _api.stopSeries(widget.clubId, s['_id'].toString());
                          if (!context.mounted) return;
                          rfSnack(context, 'La salida ya no se repite');
                          _refresh();
                        } catch (e) {
                          if (context.mounted) rfSnack(context, rfError(e));
                        }
                      },
                      child: const Text('Detener'),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  static String _days(List<num> days) {
    const names = ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];
    final sorted = [...days.map((e) => e.toInt())]..sort((a, b) => ((a + 6) % 7) - ((b + 6) % 7));
    return sorted.map((d) => names[d]).join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [const Tab(text: 'Próximas'), const Tab(text: 'Pasadas'), if (widget.canManage) const Tab(text: 'Recurrentes')];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(title: const Text('Salidas grupales'), bottom: TabBar(tabs: tabs)),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _new,
          icon: const Icon(Icons.add),
          label: const Text('Programar'),
        ),
        body: TabBarView(children: [_list(past: false), _list(past: true), if (widget.canManage) _series()]),
      ),
    );
  }
}
