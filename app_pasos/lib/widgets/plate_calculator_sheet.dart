import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../models/exercise_progress.dart' show formatKg;
import '../utils/plate_calculator.dart';

/// Hoja con los discos a poner a cada lado de la barra para [initialKg].
Future<void> showPlateCalculator(BuildContext context, double initialKg) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.radius))),
    builder: (_) => PlateCalculatorSheet(initialKg: initialKg),
  );
}

class PlateCalculatorSheet extends StatefulWidget {
  final double initialKg;
  const PlateCalculatorSheet({super.key, required this.initialKg});

  @override
  State<PlateCalculatorSheet> createState() => _PlateCalculatorSheetState();
}

class _PlateCalculatorSheetState extends State<PlateCalculatorSheet> {
  static const _bars = [20.0, 15.0, 10.0];
  late final TextEditingController _ctrl;
  double _barKg = kDefaultBarKg;
  late double _targetKg;

  @override
  void initState() {
    super.initState();
    _targetKg = widget.initialKg > 0 ? widget.initialKg : 60;
    _ctrl = TextEditingController(text: formatKg(_targetKg));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final load = calculatePlates(_targetKg, barKg: _barKg);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('CALCULADORA DE DISCOS', style: AppTheme.labelLarge),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: AppTheme.counterMedium,
                  decoration: const InputDecoration(labelText: 'Peso total', suffixText: 'kg'),
                  onChanged: (v) => setState(() => _targetKg = double.tryParse(v.replaceAll(',', '.')) ?? 0),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<double>(
                showSelectedIcon: false,
                segments: [for (final b in _bars) ButtonSegment(value: b, label: Text('${formatKg(b)} kg'))],
                selected: {_barKg},
                onSelectionChanged: (s) => setState(() => _barKg = s.first),
              ),
            ]),
            const SizedBox(height: 4),
            Text('Barra', style: AppTheme.bodySmall, textAlign: TextAlign.right),
            const SizedBox(height: 16),
            Text(load.barOnly ? 'Solo la barra' : 'POR LADO', style: AppTheme.labelLarge),
            const SizedBox(height: 8),
            if (!load.barOnly)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final p in load.perSide) _Plate(kg: p)],
              ),
            const SizedBox(height: 12),
            Text(
              load.exact
                  ? 'Cargado: ${formatKg(load.loadedKg)} kg'
                  : 'Cargado: ${formatKg(load.loadedKg)} kg · faltan ${formatKg(load.missingKg)} kg (no hay discos tan chicos)',
              style: AppTheme.bodyMedium.copyWith(color: load.exact ? AppTheme.white : AppTheme.gold),
            ),
          ],
        ),
      ),
    );
  }
}

/// Disco dibujado con alto proporcional al peso.
class _Plate extends StatelessWidget {
  final double kg;
  const _Plate({required this.kg});

  @override
  Widget build(BuildContext context) {
    final h = 28 + (kg / 25) * 40;
    return Container(
      width: 44,
      height: h,
      alignment: Alignment.center,
      decoration: AppTheme.panel(color: kg >= 20 ? AppTheme.primary : AppTheme.surfaceAlt),
      child: Text(formatKg(kg), style: AppTheme.mono(size: 12, weight: FontWeight.w700)),
    );
  }
}
