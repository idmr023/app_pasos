import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/run_features_api.dart';
import '../tracking/tracking_spectator_screen.dart';
import '../../widgets/ui_kit.dart';
import 'club_members_screen.dart';
import 'rf_common.dart';

/// Mis clubes de running: crear, unirse por código y abrir el detalle.
class ClubsScreen extends StatefulWidget {
  const ClubsScreen({super.key});

  @override
  State<ClubsScreen> createState() => _ClubsScreenState();
}

class _ClubsScreenState extends State<ClubsScreen> {
  final _key = GlobalKey<LoadBuilderState<List<Map<String, dynamic>>>>();
  final _api = RunFeaturesApi.instance;

  Future<List<Map<String, dynamic>>> _load() async {
    final d = await _api.clubs();
    return (d['clubs'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _join() async {
    if (await showJoinClubDialog(context)) await _key.currentState?.reload();
  }

  Future<void> _create() async {
    if (await showCreateClubDialog(context)) await _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Clubes'),
        actions: [IconButton(onPressed: _join, icon: const Icon(Icons.group_add), tooltip: 'Unirme con código')],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('Crear club'),
      ),
      body: LoadBuilder<List<Map<String, dynamic>>>(
        key: _key,
        load: _load,
        builder: (context, clubs, reload) {
          if (clubs.isEmpty) {
            return ListView(
              children: [
                RfEmpty(
                  icon: Icons.groups_outlined,
                  title: 'Corre en equipo',
                  subtitle:
                      'Crea un club con tus amigos o únete con un código: ranking del mes, meta colectiva, retos solidarios y salidas grupales.',
                  action: OutlinedButton.icon(
                    onPressed: _join,
                    icon: const Icon(Icons.group_add),
                    label: const Text('Tengo un código'),
                  ),
                ),
              ],
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            itemCount: clubs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final c = clubs[i];
              final month = Map<String, dynamic>.from(c['month'] as Map);
              return RfCard(
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => ClubDetailScreen(clubId: c['_id'].toString())),
                  );
                  await reload();
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const CircleAvatar(
                          backgroundColor: AppTheme.primary,
                          child: Icon(Icons.groups, color: Colors.white),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c['name'].toString(), style: AppTheme.titleMedium),
                              Text(
                                '${c['membersCount']} miembros · código ${c['code']}',
                                style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    const SizedBox(height: 10),
                    RfProgressBar(percent: (month['percent'] as num).toDouble()),
                    const SizedBox(height: 4),
                    Text('Este mes: ${fmtKm(month['km'] as num)} de ${month['goalKm']} km', style: AppTheme.bodySmall),
                    if (c['causeTitle'] != null)
                      Text(
                        '💚 Reto solidario: ${c['causeTitle']}',
                        style: AppTheme.bodySmall.copyWith(color: AppTheme.tertiary),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Diálogo "Unirme a un club". Devuelve true si se unió (o ya era miembro).
Future<bool> showJoinClubDialog(BuildContext context) async {
  final code = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder:
        (ctx) => AlertDialog(
          title: const Text('Unirme a un club'),
          content: TextField(
            controller: code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Código del club'),
            maxLength: 6,
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Unirme')),
          ],
        ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    final d = await RunFeaturesApi.instance.post('/clubs/join', {'code': code.text.trim()});
    if (!context.mounted) return true;
    rfSnack(context, d['already'] == true ? 'Ya eres miembro' : '¡Bienvenida/o a ${d['club']['name']}! 🎉');
    return true;
  } catch (e) {
    if (context.mounted) rfSnack(context, rfError(e));
    return false;
  }
}

/// Diálogo "Crear club". Devuelve true si lo creó.
Future<bool> showCreateClubDialog(BuildContext context) async {
  final name = TextEditingController();
  final desc = TextEditingController();
  final goal = TextEditingController(text: '200');
  final ok = await showDialog<bool>(
    context: context,
    builder:
        (ctx) => AlertDialog(
          title: const Text('Crear club'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Nombre'), maxLength: 50),
                TextField(
                  controller: desc,
                  decoration: const InputDecoration(labelText: 'Descripción (opcional)'),
                  maxLength: 280,
                  maxLines: 2,
                ),
                TextField(
                  controller: goal,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Meta colectiva del mes (km)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Crear')),
          ],
        ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    final d = await RunFeaturesApi.instance.post('/clubs', {
      'name': name.text.trim(),
      'description': desc.text.trim(),
      'monthlyGoalKm': double.tryParse(goal.text) ?? 100,
    });
    if (!context.mounted) return true;
    rfSnack(context, 'Club creado. Código: ${d['club']['code']}');
    return true;
  } catch (e) {
    if (context.mounted) rfSnack(context, rfError(e));
    return false;
  }
}

/// Detalle del club: meta del mes, reto solidario, quién corre en vivo,
/// salidas grupales y ranking interno.
class ClubDetailScreen extends StatefulWidget {
  final String clubId;

  /// Dentro del Panel de escritorio: sin flecha de volver.
  final bool embedded;

  /// Se llama tras salir del club (por defecto, cierra la pantalla).
  final VoidCallback? onLeft;

  /// Se llama cuando cambia algo del club (para refrescar listas vecinas).
  final VoidCallback? onChanged;

  /// Mostrar "Miembros y organizadores" en el menú (el Panel ancho ya los
  /// muestra en su propia columna).
  final bool showMembersMenu;

  const ClubDetailScreen({
    super.key,
    required this.clubId,
    this.embedded = false,
    this.onLeft,
    this.onChanged,
    this.showMembersMenu = true,
  });

  @override
  State<ClubDetailScreen> createState() => _ClubDetailScreenState();
}

class _ClubDetailScreenState extends State<ClubDetailScreen> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();
  final _api = RunFeaturesApi.instance;

  Future<void> _act(Future<void> Function() f, [String? done]) async {
    try {
      await f();
      if (done != null && mounted) rfSnack(context, done);
      await _key.currentState?.reload();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  Future<void> _editCause(Map<String, dynamic> club, Map? cause) async {
    final title = TextEditingController(text: cause?['title']?.toString() ?? '');
    final desc = TextEditingController(text: cause?['description']?.toString() ?? '');
    final pledge = TextEditingController(text: cause?['pledge']?.toString() ?? '');
    final goal = TextEditingController(text: cause == null ? '500' : '${cause['goalKm']}');
    final monthGoal = TextEditingController(text: '${club['monthlyGoalKm']}');
    DateTime end = parseDate(cause?['endDate']) ?? DateTime.now().add(const Duration(days: 30));
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setD) => AlertDialog(
                  title: const Text('Metas y reto solidario'),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: monthGoal,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Meta colectiva del mes (km)'),
                        ),
                        const Divider(height: 28),
                        TextField(
                          controller: title,
                          decoration: const InputDecoration(labelText: 'Causa (ej. Albergue de perritos)'),
                          maxLength: 80,
                        ),
                        TextField(
                          controller: desc,
                          decoration: const InputDecoration(labelText: 'Descripción'),
                          maxLength: 280,
                          maxLines: 2,
                        ),
                        TextField(
                          controller: pledge,
                          decoration: const InputDecoration(labelText: 'Compromiso (ej. 1 km = 1 sol)'),
                          maxLength: 120,
                        ),
                        TextField(
                          controller: goal,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Meta de km para la causa'),
                        ),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Termina'),
                          subtitle: Text(fmtDay(end)),
                          trailing: const Icon(Icons.event),
                          onTap: () async {
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate: end,
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(const Duration(days: 365)),
                            );
                            if (d != null) setD(() => end = d);
                          },
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
                  ],
                ),
          ),
    );
    if (ok != true) return;
    await _act(
      () => _api.put('/clubs/${widget.clubId}', {
        'monthlyGoalKm': double.tryParse(monthGoal.text) ?? club['monthlyGoalKm'],
        'cause':
            title.text.trim().isEmpty
                ? null
                : {
                  'title': title.text.trim(),
                  'description': desc.text.trim(),
                  'pledge': pledge.text.trim(),
                  'goalKm': double.tryParse(goal.text) ?? 0,
                  'startDate': (cause?['startDate'] ?? DateTime.now().toUtc().toIso8601String()),
                  'endDate': DateTime(end.year, end.month, end.day, 23, 59).toUtc().toIso8601String(),
                },
      }),
      'Guardado',
    );
  }

  Future<void> _newOuting() async {
    final title = TextEditingController(text: 'Salida grupal');
    final place = TextEditingController();
    var date = DateTime.now().add(const Duration(days: 1));
    date = DateTime(date.year, date.month, date.day, 6, 30);
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setD) => AlertDialog(
                  title: const Text('Programar salida'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: title,
                        decoration: const InputDecoration(labelText: 'Título'),
                        maxLength: 60,
                      ),
                      TextField(
                        controller: place,
                        decoration: const InputDecoration(labelText: 'Punto de encuentro'),
                        maxLength: 120,
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(fmtDayTime(date)),
                        trailing: const Icon(Icons.schedule),
                        onTap: () async {
                          final d = await showDatePicker(
                            context: ctx,
                            initialDate: date,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(const Duration(days: 120)),
                          );
                          if (d == null || !ctx.mounted) return;
                          final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(date));
                          setD(
                            () =>
                                date = DateTime(d.year, d.month, d.day, t?.hour ?? date.hour, t?.minute ?? date.minute),
                          );
                        },
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Programar')),
                  ],
                ),
          ),
    );
    if (ok != true) return;
    await _act(
      () => _api.post('/clubs/${widget.clubId}/outings', {
        'title': title.text.trim(),
        'meetingPoint': place.text.trim(),
        'date': date.toUtc().toIso8601String(),
      }),
      'Salida programada 🏃‍♀️🏃',
    );
  }

  void _watchLive(Map live) {
    final user = context.read<AuthProvider>().user;
    final name = (user?.displayName.isNotEmpty ?? false) ? user!.displayName : user?.username;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TrackingSpectatorScreen(roomCode: live['code'].toString(), spectatorName: name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // En el Panel el club ya tiene su título grande: sin barra superior.
      appBar: widget.embedded ? null : AppBar(title: const Text('Club')),
      body: LoadBuilder<Map<String, dynamic>>(
        key: _key,
        load: () => _api.club(widget.clubId),
        builder: (context, d, reload) {
          final club = Map<String, dynamic>.from(d['club'] as Map);
          final month = Map<String, dynamic>.from(d['month'] as Map);
          final cause = d['cause'] as Map?;
          final live = (d['live'] as List).cast<Map>();
          final outings = (d['outings'] as List).cast<Map>();
          final ranking = (d['ranking'] as List).cast<Map>();
          // Dueño o co-admin: editan metas y reto solidario.
          final canManage = club['canManage'] == true || club['isOwner'] == true;
          return ListView(
            padding: EdgeInsets.fromLTRB(16, widget.embedded ? 20 : 8, 16, 32),
            children: [
              Row(
                children: [
                  Expanded(child: Text(club['name'].toString(), style: AppTheme.headlineMedium)),
                  IconButton(
                    tooltip: 'Invitar',
                    icon: const Icon(Icons.person_add_alt),
                    onPressed:
                        () =>
                            Share.share('¡Únete a mi club "${club['name']}" en App Pasos! Código: ${club['code']} 🏃'),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'edit') await _editCause(club, cause);
                      if (v == 'members' && context.mounted) {
                        await pushScreen(context, ClubMembersScreen(clubId: widget.clubId));
                        await _key.currentState?.reload();
                      }
                      if (v == 'leave') {
                        await _act(() => _api.post('/clubs/${widget.clubId}/leave'));
                        if (widget.onLeft != null) {
                          widget.onLeft!();
                        } else if (context.mounted) {
                          Navigator.pop(context);
                        }
                      }
                    },
                    itemBuilder:
                        (_) => [
                          if (canManage) const PopupMenuItem(value: 'edit', child: Text('Metas y reto solidario')),
                          if (widget.showMembersMenu)
                            const PopupMenuItem(value: 'members', child: Text('Miembros y organizadores')),
                          const PopupMenuItem(value: 'leave', child: Text('Salir del club')),
                        ],
                  ),
                ],
              ),
              if ((club['description'] as String?)?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(club['description'], style: AppTheme.bodyMedium),
                ),
              RfCard(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: club['code'].toString()));
                  rfSnack(context, 'Código copiado');
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('Meta colectiva del mes', style: AppTheme.titleMedium)),
                        Text(
                          '${club['membersCount']} 👥 · ${club['code']}',
                          style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    RfProgressBar(percent: (month['percent'] as num).toDouble()),
                    const SizedBox(height: 4),
                    Text(
                      '${fmtKm(month['km'] as num)} de ${month['goalKm']} km${month['completed'] == true ? ' · ¡Meta cumplida! 🎉' : ''}',
                      style: AppTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (cause != null && (cause['title'] as String?)?.isNotEmpty == true) ...[
                const SizedBox(height: 10),
                RfCard(
                  color: AppTheme.tertiary.withValues(alpha: 0.12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('💚 Reto solidario: ${cause['title']}', style: AppTheme.titleMedium),
                      if ((cause['description'] as String?)?.isNotEmpty == true)
                        Text(cause['description'], style: AppTheme.bodySmall),
                      if ((cause['pledge'] as String?)?.isNotEmpty == true)
                        Text(
                          cause['pledge'],
                          style: AppTheme.bodySmall.copyWith(color: AppTheme.tertiary, fontWeight: FontWeight.w700),
                        ),
                      const SizedBox(height: 8),
                      RfProgressBar(percent: (cause['percent'] as num).toDouble(), color: AppTheme.tertiary),
                      const SizedBox(height: 4),
                      Text(
                        '${fmtKm(cause['km'] as num)} de ${cause['goalKm']} km'
                        '${cause['endDate'] != null ? ' · hasta el ${fmtDay(cause['endDate'])}' : ''}'
                        '${cause['completed'] == true
                            ? ' · ¡Lo lograron! 🎉'
                            : cause['active'] == false
                            ? ' · finalizado'
                            : ''}',
                        style: AppTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ] else if (canManage) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _editCause(club, null),
                  icon: const Icon(Icons.volunteer_activism),
                  label: const Text('Crear reto solidario'),
                ),
              ],
              if (live.isNotEmpty) ...[
                const RfSectionTitle('🔴 Corriendo ahora'),
                for (final l in live)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Colors.redAccent,
                      child: Icon(Icons.directions_run, color: Colors.white),
                    ),
                    title: Text(l['name']?.toString() ?? 'Corredor'),
                    subtitle: Text('${l['title']} · desde ${fmtDayTime(l['startedAt']).split(', ').last}'),
                    trailing: FilledButton(onPressed: () => _watchLive(l), child: const Text('Ver')),
                  ),
              ],
              RfSectionTitle(
                'Salidas grupales',
                trailing: TextButton.icon(
                  onPressed: _newOuting,
                  icon: const Icon(Icons.add),
                  label: const Text('Programar'),
                ),
              ),
              if (outings.isEmpty)
                Text(
                  'No hay salidas programadas. ¡Organiza una!',
                  style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                )
              else
                for (final o in outings)
                  RfCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        const Text('📍', style: TextStyle(fontSize: 24)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(o['title'].toString(), style: AppTheme.titleMedium),
                              Text(fmtDayTime(o['date']), style: AppTheme.bodySmall),
                              if ((o['meetingPoint'] as String?)?.isNotEmpty == true)
                                Text(o['meetingPoint'], style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                              Text('${o['attendees']} van', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                            ],
                          ),
                        ),
                        o['going'] == true
                            ? OutlinedButton(
                              onPressed:
                                  () => _act(() => _api.post('/clubs/${widget.clubId}/outings/${o['_id']}/rsvp')),
                              child: const Text('Voy ✓'),
                            )
                            : FilledButton(
                              onPressed:
                                  () => _act(() => _api.post('/clubs/${widget.clubId}/outings/${o['_id']}/rsvp')),
                              child: const Text('Me apunto'),
                            ),
                      ],
                    ),
                  ),
              const RfSectionTitle('🏆 Ranking del mes'),
              for (final r in ranking)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: switch (r['rank']) {
                      1 => AppTheme.gold,
                      2 => const Color(0xFFC0C0C0),
                      3 => const Color(0xFFCD7F32),
                      _ => AppTheme.surfaceAlt,
                    },
                    child: Text(
                      '${r['rank']}',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.black),
                    ),
                  ),
                  title: Row(
                    children: [
                      Flexible(child: Text((r['user'] as Map)['name']?.toString() ?? '', overflow: TextOverflow.ellipsis)),
                      if (r['role'] == 'owner' || r['role'] == 'admin') ...[
                        const SizedBox(width: 6),
                        ClubRoleBadge(role: r['role'].toString()),
                      ],
                    ],
                  ),
                  subtitle: Text('${r['runs']} carreras'),
                  trailing: Text(fmtKm(r['km'] as num), style: AppTheme.titleMedium),
                ),
            ],
          );
        },
      ),
    );
  }
}
