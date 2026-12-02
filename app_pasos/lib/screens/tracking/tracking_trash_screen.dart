import 'package:flutter/material.dart';

import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/services/tracking_trash_api.dart';

/// Papelera de "Mis carreras": lo eliminado se guarda 15 días y luego se
/// borra solo.
class TrackingTrashScreen extends StatefulWidget {
  const TrackingTrashScreen({super.key});

  @override
  State<TrackingTrashScreen> createState() => _TrackingTrashScreenState();
}

class _TrackingTrashScreenState extends State<TrackingTrashScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await TrackingTrashApi.list();
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await action();
      _snack(done);
      await _load();
    } catch (e) {
      _snack(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  String _date(dynamic iso) {
    try {
      final d = DateTime.parse(iso.toString()).toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      return '${two(d.day)}/${two(d.month)}/${d.year}';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        appBar: AppBar(
          title: const Text('Papelera'),
          actions: [
            if (_items.isNotEmpty)
              TextButton(
                onPressed: () async {
                  if (await _confirm(
                    'Vaciar papelera',
                    'Se borrarán ${_items.length} carrera(s) con sus recorridos. No se puede deshacer.',
                    'Vaciar',
                  )) {
                    await _run(TrackingTrashApi.emptyTrash, 'Papelera vaciada');
                  }
                },
                child: const Text('Vaciar'),
              ),
          ],
        ),
        body: RefreshIndicator(onRefresh: _load, child: _body()),
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null || _items.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 120),
          Icon(Icons.delete_outline, size: 56, color: AppTheme.grey),
          const SizedBox(height: 12),
          Text(
            _error ?? 'La papelera está vacía',
            textAlign: TextAlign.center,
            style: AppTheme.bodyMedium.copyWith(color: AppTheme.darkGrey),
          ),
          const SizedBox(height: 6),
          Text(
            'Las carreras eliminadas se guardan aquí 15 días.',
            textAlign: TextAlign.center,
            style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey),
          ),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _items.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Text(
            'Se borran solas a los 15 días de eliminarlas.',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey),
          );
        }
        final s = _items[i - 1];
        final code = s['code'].toString();
        final km = (s['totalDistance'] as num?)?.toDouble() ?? 0;
        final days = (s['daysLeft'] as num?)?.toInt() ?? 0;
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s['title']?.toString() ?? 'Carrera en Vivo',
                      style: AppTheme.bodyMedium.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${_date(s['endedAt'] ?? s['startedAt'])} · ${km.toStringAsFixed(2)} km',
                      style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey),
                    ),
                    Text(
                      days <= 1 ? 'Se borra en menos de 24 h' : 'Se borra en $days días',
                      style: AppTheme.bodySmall.copyWith(
                        color: days <= 3 ? Colors.redAccent : AppTheme.grey,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Restaurar',
                icon: const Icon(Icons.restore),
                color: AppTheme.primary,
                onPressed: () => _run(() => TrackingTrashApi.restore(code), 'Carrera restaurada'),
              ),
              IconButton(
                tooltip: 'Borrar para siempre',
                icon: const Icon(Icons.delete_forever),
                color: Colors.redAccent,
                onPressed: () async {
                  if (await _confirm(
                    'Borrar para siempre',
                    'Se borrará el recorrido, el chat y los ánimos de esta carrera. No se puede deshacer.',
                    'Borrar',
                  )) {
                    await _run(() => TrackingTrashApi.deleteForever(code), 'Carrera borrada');
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
