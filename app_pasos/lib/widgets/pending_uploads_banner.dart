import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../screens/run_features/pending_uploads_screen.dart';
import '../services/location_uploader.dart';

/// Aviso en Tracking si hay puntos GPS sin subir (modo sin conexión).
class PendingUploadsBanner extends StatefulWidget {
  const PendingUploadsBanner({super.key});

  @override
  State<PendingUploadsBanner> createState() => _PendingUploadsBannerState();
}

class _PendingUploadsBannerState extends State<PendingUploadsBanner> {
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final q = await LocationUploader.instance.listPendingQueues();
    if (mounted) setState(() => _count = q.fold<int>(0, (a, e) => a + e.count));
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: AppTheme.gold.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          leading: const Icon(Icons.cloud_upload_outlined, color: AppTheme.gold),
          title: Text('$_count puntos GPS pendientes de subir'),
          subtitle: const Text('Toca para verlos o subirlos ahora'),
          onTap: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const PendingUploadsScreen()));
            await _load();
          },
        ),
      ),
    );
  }
}
