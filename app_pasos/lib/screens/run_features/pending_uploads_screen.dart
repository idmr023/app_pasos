import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/location_uploader.dart';
import 'rf_common.dart';

/// Modo sin conexión: puntos GPS guardados en el celular que aún no llegan
/// al servidor, con "Subir ahora".
class PendingUploadsScreen extends StatefulWidget {
  const PendingUploadsScreen({super.key});

  @override
  State<PendingUploadsScreen> createState() => _PendingUploadsScreenState();
}

class _PendingUploadsScreenState extends State<PendingUploadsScreen> {
  final _up = LocationUploader.instance;
  List<PendingQueue>? _queues;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final q = await _up.listPendingQueues();
    if (mounted) setState(() => _queues = q);
  }

  Future<void> _uploadNow() async {
    setState(() => _busy = true);
    final before = _queues?.fold<int>(0, (a, q) => a + q.count) ?? 0;
    await _up.uploadAllNow();
    await _load();
    final after = _queues?.fold<int>(0, (a, q) => a + q.count) ?? 0;
    if (mounted) {
      setState(() => _busy = false);
      rfSnack(
        context,
        after == 0
            ? '¡Todo subido! ✅'
            : after < before
                ? 'Subidos ${before - after} puntos; faltan $after (sin señal estable)'
                : 'Sin conexión: se reintentará solo',
      );
    }
  }

  Future<void> _discard(PendingQueue q) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Descartar puntos'),
        content: Text('Se borrarán ${q.count} puntos de la carrera ${q.roomCode} que no se subieron. No se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Descartar')),
        ],
      ),
    );
    if (ok != true) return;
    await _up.discardQueue(q.roomCode);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final queues = _queues;
    final total = queues?.fold<int>(0, (a, q) => a + q.count) ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Pendientes de subir')),
      body: queues == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  RfCard(
                    child: Row(
                      children: [
                        Icon(total == 0 ? Icons.cloud_done : Icons.cloud_upload_outlined,
                            color: total == 0 ? AppTheme.tertiary : AppTheme.gold, size: 36),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            total == 0
                                ? 'Todo está sincronizado.'
                                : '$total puntos GPS guardados en el celular esperando señal.',
                            style: AppTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Si corres sin datos, la carrera sigue grabándose aquí y se sube sola al volver la conexión '
                    '(también al abrir la app). Se guardan hasta 3 días.',
                    style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                  ),
                  const SizedBox(height: 12),
                  for (final q in queues)
                    Card(
                      color: AppTheme.surface,
                      child: ListTile(
                        leading: Icon(q.isActive ? Icons.directions_run : Icons.inventory_2_outlined),
                        title: Text('Carrera ${q.roomCode}${q.isActive ? ' (en curso)' : ''}'),
                        subtitle: Text(
                          '${q.count} puntos'
                          '${q.oldest != null ? ' · ${fmtDayTime(q.oldest)}' : ''}',
                        ),
                        trailing: q.isActive
                            ? null
                            : IconButton(tooltip: 'Descartar', icon: const Icon(Icons.delete_outline), onPressed: () => _discard(q)),
                      ),
                    ),
                  if (total > 0) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _busy ? null : _uploadNow,
                      icon: _busy
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.cloud_upload),
                      label: const Text('Subir ahora'),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
