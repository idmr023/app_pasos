import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import 'rf_common.dart';

/// Kilometraje de zapatillas: cada carrera suma km a la activa; alerta a los
/// 600 km y "cámbialas" a los 800 km (configurables).
class ShoesScreen extends StatefulWidget {
  const ShoesScreen({super.key});

  @override
  State<ShoesScreen> createState() => _ShoesScreenState();
}

class _ShoesScreenState extends State<ShoesScreen> {
  final _key = GlobalKey<LoadBuilderState<List<Map<String, dynamic>>>>();
  final _api = RunFeaturesApi.instance;

  Future<List<Map<String, dynamic>>> _load() async {
    final d = await _api.shoes();
    return (d['shoes'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _act(Future<void> Function() f, [String? done]) async {
    try {
      await f();
      if (done != null && mounted) rfSnack(context, done);
      await _key.currentState?.reload();
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    }
  }

  Future<void> _edit([Map<String, dynamic>? shoe]) async {
    final name = TextEditingController(text: shoe?['name']?.toString() ?? '');
    final brand = TextEditingController(text: shoe?['brand']?.toString() ?? '');
    final initial = TextEditingController(text: shoe == null ? '0' : '${shoe['initialKm']}');
    final limit = TextEditingController(text: shoe == null ? '800' : '${shoe['limitKm']}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(shoe == null ? 'Nueva zapatilla' : 'Editar zapatilla'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Nombre (ej. Pegasus 41)'), maxLength: 60),
              TextField(controller: brand, decoration: const InputDecoration(labelText: 'Marca (opcional)'), maxLength: 40),
              TextField(
                controller: initial,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Km que ya tenían', helperText: 'Si no son nuevas'),
              ),
              TextField(
                controller: limit,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Cambiar a los (km)', helperText: 'Recomendado: 600–800 km'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true) return;
    final limitKm = double.tryParse(limit.text.replaceAll(',', '.')) ?? 800;
    final body = {
      'name': name.text.trim(),
      'brand': brand.text.trim(),
      'initialKm': double.tryParse(initial.text.replaceAll(',', '.')) ?? 0,
      'limitKm': limitKm,
      'warnKm': (limitKm * 0.75).roundToDouble(),
    };
    await _act(
      () => shoe == null ? _api.post('/shoes', body) : _api.put('/shoes/${shoe['_id']}', body),
      shoe == null ? 'Zapatilla agregada 👟' : 'Guardado',
    );
  }

  Future<void> _menu(Map<String, dynamic> s) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppTheme.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (s['active'] != true && s['retired'] != true)
              ListTile(leading: const Icon(Icons.check_circle_outline), title: const Text('Usar por defecto'), onTap: () => Navigator.pop(ctx, 'active')),
            ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Editar'), onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(
              leading: Icon(s['retired'] == true ? Icons.unarchive_outlined : Icons.archive_outlined),
              title: Text(s['retired'] == true ? 'Reactivar' : 'Jubilar (ya no las uso)'),
              onTap: () => Navigator.pop(ctx, 'retire'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('Eliminar', style: TextStyle(color: Colors.redAccent)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    final id = s['_id'];
    switch (action) {
      case 'active':
        await _act(() => _api.put('/shoes/$id', {'active': true}), 'Ahora sumas km a ${s['name']}');
      case 'edit':
        await _edit(s);
      case 'retire':
        await _act(() => _api.put('/shoes/$id', {'retired': s['retired'] != true}));
      case 'delete':
        await _act(() => _api.delete('/shoes/$id'), 'Zapatilla eliminada');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mis zapatillas')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Agregar'),
      ),
      body: LoadBuilder<List<Map<String, dynamic>>>(
        key: _key,
        load: _load,
        builder: (context, shoes, reload) {
          if (shoes.isEmpty) {
            return ListView(children: const [
              RfEmpty(
                icon: Icons.directions_run,
                title: 'Registra tus zapatillas',
                subtitle: 'Cada carrera suma km a la zapatilla activa. Te aviso a los 600 km y te recomiendo cambiarlas a los 800 km para evitar lesiones.',
              ),
            ]);
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            itemCount: shoes.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final s = shoes[i];
              final status = s['status'];
              final color = status == 'replace' ? AppTheme.error : status == 'warn' ? AppTheme.gold : AppTheme.tertiary;
              final retired = s['retired'] == true;
              return Opacity(
                opacity: retired ? 0.55 : 1,
                child: RfCard(
                  onTap: () => _menu(s),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text('👟', style: TextStyle(fontSize: 28)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s['name'].toString(), style: AppTheme.titleMedium),
                                Text(
                                  [
                                    if ((s['brand'] ?? '').toString().isNotEmpty) s['brand'],
                                    '${s['runs']} carreras',
                                    if (s['active'] == true) 'ACTIVA',
                                    if (retired) 'jubilada',
                                  ].join(' · '),
                                  style: AppTheme.bodySmall.copyWith(color: s['active'] == true ? AppTheme.primary : AppTheme.grey),
                                ),
                              ],
                            ),
                          ),
                          Text('${(s['totalKm'] as num).toStringAsFixed(0)} km', style: AppTheme.titleLarge.copyWith(color: color)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      RfProgressBar(percent: (s['percent'] as num).toDouble(), color: color),
                      const SizedBox(height: 6),
                      Text(
                        status == 'replace'
                            ? '⚠️ Pasaron los ${s['limitKm']} km: la amortiguación ya no protege. Hora de cambiarlas.'
                            : status == 'warn'
                                ? 'Se están gastando: te quedan ~${((s['limitKm'] as num) - (s['totalKm'] as num)).toStringAsFixed(0)} km.'
                                : 'Te quedan ~${((s['limitKm'] as num) - (s['totalKm'] as num)).toStringAsFixed(0)} km de vida útil.',
                        style: AppTheme.bodySmall.copyWith(color: status == 'ok' ? AppTheme.grey : color),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
