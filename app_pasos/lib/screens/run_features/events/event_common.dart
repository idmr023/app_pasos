import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/theme.dart';
import '../../../services/run_features_api.dart';
import '../../../widgets/ui_kit.dart';
import '../rf_common.dart';
import 'event_form_screen.dart';
import 'event_manage_screen.dart';

/// Estados de inscripción (iguales a backend/utils/eventRegistration.js).
const Map<String, String> kRegStatusLabels = {
  'pending_payment': 'Pendiente de pago',
  'payment_review': 'Pago por revisar',
  'confirmed': 'Confirmada',
  'rejected': 'Pago rechazado',
  'cancelled': 'Anulada',
};

const Map<String, String> kEventStatusLabels = {
  'draft': 'Borrador',
  'published': 'Inscripciones abiertas',
  'closed': 'Inscripciones cerradas',
  'cancelled': 'Cancelado',
};

const Map<String, String> kPaymentMethodLabels = {
  'yape': 'Yape',
  'plin': 'Plin',
  'transferencia': 'Transferencia',
  'efectivo': 'Efectivo',
};

Color regStatusColor(String? s) => switch (s) {
  'confirmed' => AppTheme.tertiary,
  'payment_review' => AppTheme.gold,
  'pending_payment' => AppTheme.secondary,
  'rejected' || 'cancelled' => AppTheme.error,
  _ => AppTheme.grey,
};

Color eventStatusColor(String? s) => switch (s) {
  'published' => AppTheme.tertiary,
  'closed' => AppTheme.gold,
  'cancelled' => AppTheme.error,
  _ => AppTheme.grey,
};

/// "S/ 40.00" o "Gratis".
String fmtSoles(num? n) => (n ?? 0) > 0 ? 'S/ ${n!.toStringAsFixed(2)}' : 'Gratis';

/// Etiqueta con borde del color del estado.
class StatusTag extends StatelessWidget {
  final String text;
  final Color color;

  const StatusTag(this.text, {super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(border: Border.all(color: color), borderRadius: BorderRadius.circular(AppTheme.radiusSmall)),
      child: Text(text, style: AppTheme.mono(size: 11, weight: FontWeight.w700, color: color)),
    );
  }
}

/// Abre el enlace público del evento (inscripción sin cuenta).
Future<void> openEventLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) rfSnack(context, 'No se pudo abrir el enlace');
}

Future<void> copyEventLink(BuildContext context, String url) async {
  await Clipboard.setData(ClipboardData(text: url));
  if (context.mounted) rfSnack(context, 'Enlace copiado: pégalo en WhatsApp o Instagram');
}

/// Tarjeta de un evento en listas.
class EventTile extends StatelessWidget {
  final Map e;
  final bool canManage;
  final VoidCallback onTap;

  const EventTile({super.key, required this.e, required this.canManage, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final date = parseDate(e['date']);
    final status = e['status']?.toString();
    final cats = ((e['categories'] as List?) ?? const []).cast<Map>();
    final mine = e['mine'] as Map?;
    final toReview = (e['toReview'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RfCard(
        padding: const EdgeInsets.all(12),
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 52,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(color: AppTheme.gold.withValues(alpha: 0.14), borderRadius: AppTheme.corners),
              child: Column(
                children: [
                  Text(
                    date == null ? '' : fmtDay(date).split(' ').last.toUpperCase(),
                    style: AppTheme.mono(size: 10, color: AppTheme.gold),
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
                  Text(e['title'].toString(), style: AppTheme.titleMedium, overflow: TextOverflow.ellipsis),
                  Text(
                    [
                      if (cats.isNotEmpty) cats.map((c) => c['name']).join(' · '),
                      if ((e['place'] as String?)?.isNotEmpty == true) e['place'],
                    ].join(' — '),
                    style: AppTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (canManage || status != 'published')
                        StatusTag(kEventStatusLabels[status] ?? '', color: eventStatusColor(status)),
                      if (canManage) Text('${e['registrations']} inscritos', style: AppTheme.bodySmall),
                      if (toReview > 0) StatusTag('$toReview pagos por revisar', color: AppTheme.gold),
                      if (mine != null)
                        StatusTag(
                          mine['bib'] != null ? 'Inscrita · #${mine['bib']}' : kRegStatusLabels[mine['status']] ?? '',
                          color: regStatusColor(mine['status']?.toString()),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppTheme.darkGrey),
          ],
        ),
      ),
    );
  }
}

/// Organizador → panel del evento; corredor → página pública de inscripción.
/// Devuelve true si algo cambió.
Future<bool> openEvent(BuildContext context, String clubId, Map e, {required bool canManage}) async {
  if (canManage) {
    return await pushScreen<bool>(context, EventManageScreen(clubId: clubId, eventId: e['_id'].toString())) == true;
  }
  final mine = e['mine'] as Map?;
  final url = e['url'].toString();
  await openEventLink(context, mine != null ? '$url/r/${mine['code']}' : url);
  return false;
}

/// Sección "Eventos" del detalle de un club: próximos eventos con inscripción.
class ClubEventsSection extends StatefulWidget {
  final String clubId;

  const ClubEventsSection({super.key, required this.clubId});

  @override
  State<ClubEventsSection> createState() => _ClubEventsSectionState();
}

class _ClubEventsSectionState extends State<ClubEventsSection> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();

  Future<void> _reload() async => _key.currentState?.reload();

  @override
  Widget build(BuildContext context) {
    return LoadBuilder<Map<String, dynamic>>(
      key: _key,
      load: () => RunFeaturesApi.instance.clubEvents(widget.clubId),
      builder: (context, d, reload) {
        final canManage = d['canManage'] == true;
        final cutoff = DateTime.now().subtract(const Duration(days: 2));
        final events =
            (d['events'] as List).cast<Map>().where((e) {
              final date = parseDate(e['date']);
              return canManage || (date != null && date.isAfter(cutoff) && e['status'] != 'cancelled');
            }).toList();
        // Primero los que vienen (el más cercano arriba); luego pasados y cancelados.
        bool upcoming(Map e) => e['status'] != 'cancelled' && (parseDate(e['date'])?.isAfter(cutoff) ?? false);
        events.sort((a, b) {
          final ua = upcoming(a), ub = upcoming(b);
          if (ua != ub) return ua ? -1 : 1;
          final da = parseDate(a['date']) ?? DateTime(0), db = parseDate(b['date']) ?? DateTime(0);
          return ua ? da.compareTo(db) : db.compareTo(da);
        });
        if (!canManage && events.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RfSectionTitle(
              'Eventos',
              trailing:
                  canManage
                      ? TextButton.icon(
                        onPressed: () async {
                          final ok = await pushScreen<bool>(context, EventFormScreen(clubId: widget.clubId));
                          if (ok == true) await _reload();
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('Crear evento'),
                      )
                      : null,
            ),
            if (events.isEmpty)
              Text(
                'Organiza una carrera con inscripción online: categorías, pago por Yape/Plin, dorsales y lista en Excel. '
                'Reemplaza al formulario de Google.',
                style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
              )
            else
              for (final e in events)
                EventTile(
                  e: e,
                  canManage: canManage,
                  onTap: () async {
                    if (await openEvent(context, widget.clubId, e, canManage: canManage)) await _reload();
                  },
                ),
          ],
        );
      },
    );
  }
}
