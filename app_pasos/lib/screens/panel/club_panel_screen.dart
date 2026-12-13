import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../run_features/club_members_screen.dart';
import '../run_features/clubs_screen.dart';
import '../run_features/outings/club_attendance_screen.dart';
import '../run_features/rf_common.dart';

/// Panel de clubes para escritorio (ver docs/PANEL.md): lista de mis clubes
/// a la izquierda, detalle del club al centro y, en pantallas anchas,
/// miembros y organizadores a la derecha.
///
/// Es la base de la gestión de salidas, eventos e inscritos (fases 1 y 2).
class ClubPanelScreen extends StatefulWidget {
  const ClubPanelScreen({super.key});

  /// Desde este ancho (del área de contenido) se muestra la columna de miembros.
  static const double membersColumnFrom = 1100;

  @override
  State<ClubPanelScreen> createState() => _ClubPanelScreenState();
}

class _ClubPanelScreenState extends State<ClubPanelScreen> {
  final _listKey = GlobalKey<LoadBuilderState<List<Map<String, dynamic>>>>();
  final _api = RunFeaturesApi.instance;
  String? _selectedId;

  // Rol en cada club (de la lista), para mostrar la asistencia a organizadores.
  final Map<String, String> _roles = {};

  // Cambia al refrescar para que el detalle y los miembros se recarguen.
  int _rev = 0;

  Future<List<Map<String, dynamic>>> _load() async {
    final d = await _api.clubs();
    final clubs = (d['clubs'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    _roles
      ..clear()
      ..addAll({for (final c in clubs) c['_id'].toString(): c['role']?.toString() ?? 'member'});
    // Selecciona el primero si no hay selección (o si ya no existe).
    if (clubs.isNotEmpty && !clubs.any((c) => c['_id'].toString() == _selectedId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _selectedId = clubs.first['_id'].toString());
      });
    } else if (clubs.isEmpty && _selectedId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _selectedId = null);
      });
    }
    return clubs;
  }

  Future<void> _reloadList() async => _listKey.currentState?.reload();

  Future<void> _join() async {
    if (await showJoinClubDialog(context)) await _reloadList();
  }

  Future<void> _create() async {
    if (await showCreateClubDialog(context)) await _reloadList();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final showMembers = box.maxWidth >= ClubPanelScreen.membersColumnFrom;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 300, child: _clubList()),
            const VerticalDivider(width: 1, color: AppTheme.border),
            Expanded(child: _detail(showMembersMenu: !showMembers)),
            if (showMembers && _selectedId != null) ...[
              const VerticalDivider(width: 1, color: AppTheme.border),
              SizedBox(width: 340, child: _members()),
            ],
          ],
        );
      },
    );
  }

  Widget _clubList() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(title: 'Clubes', subtitle: 'Panel del organizador'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _create,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Crear'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _join,
                  icon: const Icon(Icons.group_add, size: 18),
                  label: const Text('Unirme'),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppTheme.border),
        Expanded(
          child: LoadBuilder<List<Map<String, dynamic>>>(
            key: _listKey,
            load: _load,
            builder: (context, clubs, reload) {
              if (clubs.isEmpty) {
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      'Aún no tienes clubes. Crea uno para organizar salidas y eventos, o únete con un código.',
                      style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                    ),
                  ],
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: clubs.length,
                itemBuilder: (context, i) => _clubTile(clubs[i]),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _clubTile(Map<String, dynamic> c) {
    final id = c['_id'].toString();
    final selected = id == _selectedId;
    final month = Map<String, dynamic>.from(c['month'] as Map);
    final role = c['role']?.toString() ?? (c['isOwner'] == true ? 'owner' : 'member');
    return Material(
      color: selected ? AppTheme.surface : Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _selectedId = id),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: selected ? AppTheme.primary : Colors.transparent, width: 2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(c['name'].toString(), style: AppTheme.titleMedium, overflow: TextOverflow.ellipsis),
                  ),
                  if (role != 'member') ClubRoleBadge(role: role),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${c['membersCount']} miembros · ${c['code']}',
                style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
              ),
              const SizedBox(height: 8),
              RfProgressBar(percent: (month['percent'] as num).toDouble()),
              const SizedBox(height: 4),
              Text(
                '${fmtKm(month['km'] as num)} de ${month['goalKm']} km este mes',
                style: AppTheme.mono(size: 11, color: AppTheme.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detail({required bool showMembersMenu}) {
    final id = _selectedId;
    if (id == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.groups_outlined, size: 48, color: AppTheme.darkGrey),
              const SizedBox(height: 12),
              Text('Elige un club', style: AppTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Aquí verás su meta del mes, salidas grupales, quién corre en vivo y el ranking.',
                textAlign: TextAlign.center,
                style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
              ),
            ],
          ),
        ),
      );
    }
    return ClubDetailScreen(
      key: ValueKey('club-$id-$_rev'),
      clubId: id,
      embedded: true,
      showMembersMenu: showMembersMenu,
      onChanged: _reloadList,
      onLeft: () {
        setState(() => _selectedId = null);
        _reloadList();
      },
    );
  }

  Widget _members() {
    final id = _selectedId!;
    final manager = _roles[id] == 'owner' || _roles[id] == 'admin';
    final members = ClubMembersList(
      key: ValueKey('members-$id-$_rev'),
      clubId: id,
      onChanged: () => setState(() => _rev++),
    );
    if (!manager) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [const SectionLabel('Miembros y organizadores'), Expanded(child: members)],
      );
    }
    return DefaultTabController(
      key: ValueKey('tabs-$id'),
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const TabBar(tabs: [Tab(text: 'Miembros'), Tab(text: 'Asistencia')]),
          Expanded(
            child: TabBarView(
              children: [members, ClubAttendanceList(key: ValueKey('att-$id-$_rev'), clubId: id)],
            ),
          ),
        ],
      ),
    );
  }
}
