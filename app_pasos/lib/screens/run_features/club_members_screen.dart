import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import 'rf_common.dart';

/// Nombre visible de cada rol de club (ver backend/utils/clubRoles.js).
String clubRoleLabel(String? role) => switch (role) {
  'owner' => 'Creador',
  'admin' => 'Organizador',
  _ => 'Miembro',
};

/// Etiqueta compacta para dueño / co-admin.
class ClubRoleBadge extends StatelessWidget {
  final String role;
  const ClubRoleBadge({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    final accent = role == 'owner';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: accent ? AppTheme.primary.withValues(alpha: 0.16) : AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        border: Border.all(color: accent ? AppTheme.primary : AppTheme.border),
      ),
      child: Text(
        clubRoleLabel(role),
        style: AppTheme.mono(size: 10, weight: FontWeight.w700, color: accent ? AppTheme.primary : AppTheme.grey),
      ),
    );
  }
}

/// Lista de miembros con su rol. Si el usuario es el creador, puede nombrar
/// o quitar organizadores (co-admins).
class ClubMembersList extends StatefulWidget {
  final String clubId;
  final bool shrinkWrap;
  final VoidCallback? onChanged;

  const ClubMembersList({super.key, required this.clubId, this.shrinkWrap = false, this.onChanged});

  @override
  State<ClubMembersList> createState() => _ClubMembersListState();
}

class _ClubMembersListState extends State<ClubMembersList> {
  final _key = GlobalKey<LoadBuilderState<Map<String, dynamic>>>();
  final _api = RunFeaturesApi.instance;

  Future<void> _setAdmin(Map m, bool admin) async {
    try {
      await _api.setClubAdmin(widget.clubId, m['_id'].toString(), admin);
      if (!mounted) return;
      rfSnack(context, admin ? '${m['name']} ahora es organizador/a' : '${m['name']} ya no es organizador/a');
      await _key.currentState?.reload();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return LoadBuilder<Map<String, dynamic>>(
      key: _key,
      load: () => _api.clubMembers(widget.clubId),
      builder: (context, d, reload) {
        final members = (d['members'] as List).cast<Map>();
        final iAmOwner = d['myRole'] == 'owner';
        return ListView(
          shrinkWrap: widget.shrinkWrap,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(
              iAmOwner
                  ? 'Los organizadores pueden editar metas, programar salidas y, pronto, gestionar eventos e inscritos.'
                  : 'Los organizadores gestionan las salidas y eventos del club.',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
            ),
            const SizedBox(height: 8),
            for (final m in members)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: AppTheme.surfaceAlt,
                  child: Text(
                    (m['name']?.toString() ?? '?').characters.first.toUpperCase(),
                    style: AppTheme.titleMedium,
                  ),
                ),
                title: Text(m['name']?.toString() ?? ''),
                subtitle: Text('@${m['username']}', style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (m['role'] != 'member') ClubRoleBadge(role: m['role'].toString()),
                    if (iAmOwner && m['role'] != 'owner')
                      PopupMenuButton<bool>(
                        tooltip: 'Cambiar rol',
                        onSelected: (admin) => _setAdmin(m, admin),
                        itemBuilder:
                            (_) => [
                              if (m['role'] == 'member')
                                const PopupMenuItem(value: true, child: Text('Hacer organizador/a'))
                              else
                                const PopupMenuItem(value: false, child: Text('Quitar como organizador/a')),
                            ],
                      )
                    else if (iAmOwner)
                      const SizedBox(width: 40), // alinea con las filas que tienen menú
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Pantalla de miembros (móvil). En escritorio la lista va dentro del Panel.
class ClubMembersScreen extends StatelessWidget {
  final String clubId;
  const ClubMembersScreen({super.key, required this.clubId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Miembros y organizadores')),
      body: ClubMembersList(clubId: clubId),
    );
  }
}
