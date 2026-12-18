import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../models/exercise_progress.dart' show formatKg;
import '../utils/plate_calculator.dart';

/// Hoja con los discos a poner a cada lado de la barra para [initialKg].
/// [unit] (`kg` o `lb`) es la unidad con la que abre; se puede cambiar dentro.
Future<void> showPlateCalculator(BuildContext context, double initialKg, {String unit = 'kg'}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.radius))),
    builder: (_) => PlateCalculatorSheet(initialKg: initialKg, unit: unit),
  );
}

class PlateCalculatorSheet extends StatefulWidget {
  final double initialKg;
  final String unit;
  const PlateCalculatorSheet({super.key, required this.initialKg, this.unit = 'kg'});

  @override
  State<PlateCalculatorSheet> createState() => _PlateCalculatorSheetState();
}

class _PlateCalculatorSheetState extends State<PlateCalculatorSheet> {
  static const _barsKg = [20.0, 15.0, 10.0];
  static const _barsLb = [45.0, 35.0, 15.0];
  late final TextEditingController _ctrl;
  late bool _lb = widget.unit == 'lb';
  // Barra y objetivo en la unidad visible (kg o lb).
  late double _bar = _lb ? kDefaultBarLb : kDefaultBarKg;
  late double _target;

  String get _unit => _lb ? 'lb' : 'kg';
  List<double> get _bars => _lb ? _barsLb : _barsKg;

  /// Un decimal: 60 kg son 132,3 lb, no 132,27736.
  static double _round1(double v) => (v * 10).round() / 10;

  @override
  void initState() {
    super.initState();
    final kg = widget.initialKg > 0 ? widget.initialKg : 60.0;
    _target = _round1(_lb ? kg / kKgPerLb : kg);
    _ctrl = TextEditingController(text: formatKg(_target));
  }

  /// Cambia de unidad convirtiendo el peso escrito y con la barra habitual.
  void _setUnit(bool lb) {
    if (lb == _lb) return;
    setState(() {
      _target = _round1(lb ? _target / kKgPerLb : _target * kKgPerLb);
      _lb = lb;
      _bar = lb ? kDefaultBarLb : kDefaultBarKg;
      _ctrl.text = formatKg(_target);
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final load = calculatePlates(_target, barKg: _bar, plates: _lb ? kStandardPlatesLb : kStandardPlatesKg);
    final u = _unit;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: Text('CALCULADORA DE DISCOS', style: AppTheme.labelLarge)),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(value: false, label: Text('kg')),
                  ButtonSegment(value: true, label: Text('lb')),
                ],
                selected: {_lb},
                onSelectionChanged: (s) => _setUnit(s.first),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: AppTheme.counterMedium,
                  decoration: InputDecoration(labelText: 'Peso total', suffixText: u),
                  onChanged: (v) => setState(() => _target = double.tryParse(v.replaceAll(',', '.')) ?? 0),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<double>(
                showSelectedIcon: false,
                segments: [for (final b in _bars) ButtonSegment(value: b, label: Text(formatKg(b)))],
                selected: {_bar},
                onSelectionChanged: (s) => setState(() => _bar = s.first),
              ),
            ]),
            const SizedBox(height: 4),
            Text('Barra ($u)', style: AppTheme.bodySmall, textAlign: TextAlign.right),
            const SizedBox(height: 16),
            Text(load.barOnly ? 'Solo la barra' : 'POR LADO', style: AppTheme.labelLarge),
            const SizedBox(height: 8),
            if (!load.barOnly)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final p in load.perSide) _Plate(weight: p, max: _lb ? 45 : 25)],
              ),
            const SizedBox(height: 12),
            Text(
              load.exact
                  ? 'Cargado: ${formatKg(load.loadedKg)} $u'
                  : 'Cargado: ${formatKg(load.loadedKg)} $u · faltan ${formatKg(load.missingKg)} $u (no hay discos tan chicos)',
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
  final double weight;
  /// Disco más grande de la unidad (25 kg o 45 lb).
  final double max;
  const _Plate({required this.weight, required this.max});

  @override
  Widget build(BuildContext context) {
    final h = 28 + (weight / max) * 40;
    return Container(
      width: 44,
      height: h,
      alignment: Alignment.center,
      decoration: AppTheme.panel(color: weight >= max * 0.8 ? AppTheme.primary : AppTheme.surfaceAlt),
      child: Text(formatKg(weight), style: AppTheme.mono(size: 12, weight: FontWeight.w700)),
    );
  }
}
