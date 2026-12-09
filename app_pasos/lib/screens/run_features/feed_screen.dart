import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/run_features_api.dart';
import '../tracking/tracking_spectator_screen.dart';
import 'clubs_screen.dart';
import 'rf_common.dart';

/// Feed de actividad: carreras de compañeros de club y rivales de retos, con
/// reacciones de power-up (🔥💧👏🏁⚡💪). Si la carrera está en vivo, el
/// corredor escucha la reacción.
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final _api = RunFeaturesApi.instance;
  List<Map<String, dynamic>>? _items;
  List<Map<String, dynamic>> _types = const [];
  int _friends = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _api.feed();
      if (!mounted) return;
      setState(() {
        _error = null;
        _friends = (d['friendsCount'] as num?)?.toInt() ?? 0;
        _types = (d['reactionTypes'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _items = (d['items'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      });
    } catch (e) {
      if (mounted) setState(() => _error = rfError(e));
    }
  }

  Future<void> _react(int index, String type) async {
    final item = _items![index];
    try {
      final d = await _api.react(item['code'].toString(), type);
      if (mounted) setState(() => _items![index] = Map<String, dynamic>.from(d['item'] as Map));
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  String _emoji(String type) => _types.firstWhere((t) => t['type'] == type, orElse: () => {'emoji': '👍'})['emoji'].toString();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Amigos')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _items == null
            ? (_error == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(children: [RfEmpty(icon: Icons.cloud_off, title: 'No se pudo cargar', subtitle: _error)]))
            : _items!.isEmpty
                ? ListView(children: [
                    RfEmpty(
                      icon: Icons.dynamic_feed,
                      title: _friends == 0 ? 'Aún no tienes amigos en la app' : 'Sin carreras recientes',
                      subtitle: _friends == 0
                          ? 'Tus amigos son tus compañeros de club y tus rivales de retos. Únete a un club para ver sus carreras aquí.'
                          : 'Cuando tus amigos corran, sus carreras aparecerán aquí para que les mandes energía.',
                      action: _friends == 0
                          ? FilledButton.icon(
                              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ClubsScreen())),
                              icon: const Icon(Icons.groups),
                              label: const Text('Ir a clubes'),
                            )
                          : null,
                    ),
                  ])
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    itemCount: _items!.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) => _item(i),
                  ),
      ),
    );
  }

  Widget _item(int i) {
    final it = _items![i];
    final runner = Map<String, dynamic>.from((it['runner'] as Map?) ?? {});
    final live = it['status'] == 'active';
    final ach = Map<String, dynamic>.from((it['achievements'] as Map?) ?? {});
    final records = (ach['records'] as List?)?.cast<Map>() ?? const [];
    final segments = (ach['segments'] as List?)?.cast<Map>() ?? const [];
    final reactions = Map<String, dynamic>.from((it['reactions'] as Map?) ?? {});
    final mine = it['myReaction'] as String?;
    final isMine = it['isMine'] == true;

    return RfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: live ? Colors.redAccent : AppTheme.primary,
                child: Text((runner['name']?.toString() ?? '?').characters.first.toUpperCase(), style: const TextStyle(color: Colors.white)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(isMine ? 'Tú' : runner['name']?.toString() ?? 'Corredor', style: AppTheme.titleMedium),
                    Text(live ? '🔴 Corriendo ahora' : timeAgo(it['endedAt'] ?? it['startedAt']),
                        style: AppTheme.bodySmall.copyWith(color: live ? Colors.redAccent : AppTheme.grey)),
                  ],
                ),
              ),
              if (live && !isMine)
                FilledButton(
                  onPressed: () {
                    final u = context.read<AuthProvider>().user;
                    final name = (u?.displayName.isNotEmpty ?? false) ? u!.displayName : u?.username;
                    Navigator.push(context, MaterialPageRoute(builder: (_) => TrackingSpectatorScreen(roomCode: it['code'].toString(), spectatorName: name)));
                  },
                  child: const Text('Ver en vivo'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(it['title']?.toString() ?? 'Carrera', style: AppTheme.bodyMedium),
          if (!live)
            Text(
              '${fmtKm(it['totalDistance'] as num?, decimals: 2)} · ${fmtPaceMin(it['avgPace'] as num?)}',
              style: AppTheme.titleLarge,
            ),
          for (final r in records)
            Text('🏅 Récord personal en ${r['label']}: ${fmtSec(r['seconds'] as num?)}', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
          for (final sg in segments)
            Text(
              sg['rank'] == 1 ? '👑 Rey de "${sg['name']}" (${fmtSec(sg['elapsedSec'] as num?)})' : '🥇 #${sg['rank']} en "${sg['name']}"',
              style: AppTheme.bodySmall.copyWith(color: AppTheme.tertiary),
            ),
          const SizedBox(height: 10),
          if (reactions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                reactions.entries.map((e) => '${_emoji(e.key)} ${e.value}').join('  '),
                style: AppTheme.bodySmall,
              ),
            ),
          if (!isMine)
            Wrap(
              spacing: 6,
              children: [
                for (final t in _types)
                  ChoiceChip(
                    label: Text(t['emoji'].toString(), style: const TextStyle(fontSize: 18)),
                    tooltip: t['label']?.toString(),
                    selected: mine == t['type'],
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _react(i, t['type'].toString()),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
