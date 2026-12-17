import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../screens/main_shell.dart';
import '../screens/run_features/rf_common.dart';
import '../screens/tracking/run_detail_screen.dart';
import '../services/run_features_api.dart';
import 'ui_kit.dart';

/// Carreras grabadas con la app de las que se puede crear una portada. Tocar
/// una abre su detalle y, al cargar el recorrido, la galería de diseños.
class CoverRunPicker extends StatefulWidget {
  /// Solo para tests; por defecto `GET /tracking/sessions`.
  final Future<List<Map<String, dynamic>>> Function()? load;
  const CoverRunPicker({super.key, this.load});

  @override
  State<CoverRunPicker> createState() => CoverRunPickerState();
}

class CoverRunPickerState extends State<CoverRunPicker> {
  static const _preview = 5;

  List<Map<String, dynamic>>? _runs;
  bool _failed = false;
  bool _all = false;

  @override
  void initState() {
    super.initState();
    reload();
  }

  static Future<List<Map<String, dynamic>>> _fetch() async {
    final d = await RunFeaturesApi.instance.get('/tracking/sessions');
    return [for (final s in (d['sessions'] as List? ?? const [])) Map<String, dynamic>.from(s as Map)];
  }

  Future<void> reload() async {
    if (_failed) setState(() => _failed = false);
    try {
      final all = await (widget.load ?? _fetch)();
      final runs = all.where((s) => s['status'] != 'active' && ((s['totalDistance'] as num?) ?? 0) > 0).toList();
      if (mounted) setState(() => _runs = runs);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _goRun() {
    // Esta pantalla se abre encima de las pestañas: se vuelve a ellas.
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MainShell(initialTab: MainShell.tabRun)),
      (_) => false,
    );
  }

  Widget _info(String text, String action, VoidCallback onPressed) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: AppTheme.panel(),
        child: Column(
          children: [
            Text(text, textAlign: TextAlign.center, style: AppTheme.bodyMedium),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onPressed, child: Text(action)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final runs = _runs;
    if (runs == null) {
      if (_failed) return _info('No se pudieron cargar tus carreras.', 'Reintentar', reload);
      return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    if (runs.isEmpty) {
      return _info('Graba una carrera con la app y aquí podrás convertirla en una imagen para compartir.', 'Ir a correr', _goRun);
    }
    return Column(
      children: [
        RowGroup(
          margin: EdgeInsets.zero,
          children: [
            for (final s in _all ? runs : runs.take(_preview))
              NavRow(
                icon: Icons.auto_awesome_outlined,
                title: s['title']?.toString() ?? 'Carrera en vivo',
                subtitle: '${fmtDay(s['startedAt'])} · ${fmtKm(s['totalDistance'] as num, decimals: 2)}',
                onTap: () => pushScreen(context, RunDetailScreen(session: s, openCover: true)),
              ),
          ],
        ),
        if (!_all && runs.length > _preview)
          TextButton(onPressed: () => setState(() => _all = true), child: Text('Ver las ${runs.length} carreras')),
      ],
    );
  }
}
