import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../run_features/rf_common.dart';

/// Importa el plan propio pegado desde una hoja de cálculo (Google Sheets,
/// Excel, Claude Sheets…): una fila por sesión con fecha, sesión y km.
/// POST /plan/import (vista previa y guardar). Ese plan pasa a mandar.
class PlanImportScreen extends StatefulWidget {
  const PlanImportScreen({super.key});

  @override
  State<PlanImportScreen> createState() => _PlanImportScreenState();
}

class _PlanImportScreenState extends State<PlanImportScreen> {
  final _text = TextEditingController();
  final _name = TextEditingController();
  double _goalKm = 42.2;
  String? _raceDate;
  Map<String, dynamic>? _preview;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData('text/plain');
    if (d?.text != null) setState(() => _text.text = d!.text!);
  }

  Future<void> _submit({required bool preview}) async {
    if (_text.text.trim().isEmpty) {
      rfSnack(context, 'Pega primero las filas de tu hoja');
      return;
    }
    setState(() => _busy = true);
    try {
      final d = await RunFeaturesApi.instance.post('/plan/import', {
        'text': _text.text,
        'raceName': _name.text.trim(),
        'goalKm': _goalKm,
        'raceDate': _raceDate,
        'tzOffsetMin': RunFeaturesApi.tzOffsetMin,
        'preview': preview,
      });
      if (preview) {
        setState(() => _preview = d);
      } else if (mounted) {
        rfSnack(context, '📋 Tu hoja ya es tu plan: ${d['count']} sesiones');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pv = _preview;
    final plan = pv?['plan'] as Map?;
    final skipped = (pv?['skipped'] as List? ?? const []).cast<Map>();
    return Scaffold(
      appBar: AppBar(title: const Text('Importar mi hoja de plan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          RfCard(
            child: Text(
              'En tu hoja, selecciona las filas del plan (fecha · sesión · km), cópialas y pégalas aquí. '
              'Sirven fechas como 2027-01-04, 4/1/2027 o "4 ene". Los días de gym y descanso se ignoran. '
              'Este plan reemplaza al automático y es el que usa tu coach.',
              style: AppTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            maxLines: 10,
            minLines: 6,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: InputDecoration(
              labelText: 'Filas de tu hoja',
              hintText: '4 ene\tLun\tGym\t\n5 ene\tMar\tRodaje suave\t6\n6 ene\tMié\tCalidad 6x800\t8\n…',
              alignLabelWithHint: true,
              suffixIcon: IconButton(tooltip: 'Pegar', icon: const Icon(Icons.content_paste), onPressed: _paste),
            ),
            onChanged: (_) => setState(() => _preview = null),
          ),
          const SizedBox(height: 8),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre de la carrera', hintText: 'Maratón de Lima')),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final g in const [(10.0, '10K'), (21.1, '21K'), (42.2, '42K')])
              ChoiceChip(label: Text(g.$2), selected: _goalKm == g.$1, onSelected: (_) => setState(() => _goalKm = g.$1)),
          ]),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.flag),
            title: Text(_raceDate == null ? 'Fecha de la carrera (opcional)' : 'Carrera: ${fmtDay(_raceDate)} ${_raceDate!.substring(0, 4)}'),
            subtitle: const Text('Si no la pones, uso la fila de carrera o la última fecha'),
            trailing: const Icon(Icons.edit_calendar),
            onTap: () async {
              final now = DateTime.now();
              final d = await showDatePicker(context: context, initialDate: now.add(const Duration(days: 120)), firstDate: now, lastDate: DateTime(now.year + 2));
              if (d != null) {
                setState(() {
                  _raceDate = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                  _preview = null;
                });
              }
            },
          ),
          const SizedBox(height: 8),
          if (pv == null)
            FilledButton.icon(onPressed: _busy ? null : () => _submit(preview: true), icon: const Icon(Icons.visibility), label: const Text('Vista previa'))
          else ...[
            RfCard(
              color: AppTheme.tertiary.withValues(alpha: 0.12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('✅ ${pv['count']} sesiones en ${(plan?['weeks'] as List?)?.length ?? 0} semanas', style: AppTheme.titleMedium),
                Text('Del ${fmtDay(plan?['startDate'])} al ${fmtDay(plan?['raceDate'])}', style: AppTheme.bodySmall),
                const SizedBox(height: 6),
                for (final w in ((plan?['weeks'] as List?) ?? const []).cast<Map>().take(30))
                  Text('Semana ${w['index']} (${fmtDay(w['weekStart'])}): ${w['targetKm']} km', style: AppTheme.bodySmall),
              ]),
            ),
            if (skipped.isNotEmpty) ...[
              const SizedBox(height: 8),
              RfCard(
                color: AppTheme.gold.withValues(alpha: 0.12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('⚠️ ${skipped.length} fila${skipped.length == 1 ? '' : 's'} sin usar', style: AppTheme.titleMedium),
                  for (final s in skipped.take(8)) Text('Fila ${s['line']}: ${s['reason']} — ${s['text']}', style: AppTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: _busy ? null : () => _submit(preview: false), icon: const Icon(Icons.check), label: const Text('Usar esta hoja como mi plan')),
          ],
        ],
      ),
    );
  }
}
