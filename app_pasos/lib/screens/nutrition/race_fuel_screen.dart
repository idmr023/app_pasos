import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../widgets/ui_kit.dart';
import '../body/body_widgets.dart' show fmtKg, parseBodyNum;
import '../run_features/rf_common.dart';

/// Plan de carrera (Sprint 9): carga de carbohidratos, desayuno, geles con su
/// minuto y km, líquidos y recuperación. Por defecto, la carrera del plan
/// activo y el tiempo estimado con tu ritmo medio; se puede cambiar.
/// Backend: GET /api/nutrition/race. Ver docs/NUTRITION.md.
class RaceFuelScreen extends StatefulWidget {
  const RaceFuelScreen({super.key});

  @override
  State<RaceFuelScreen> createState() => _RaceFuelScreenState();
}

/// "3:45" → 225 min; "50" → 50 min. null si no se entiende.
int? parseRaceTime(String s) {
  final t = s.trim();
  final m = RegExp(r'^(\d{1,2})[:h.](\d{1,2})$').firstMatch(t);
  if (m != null) {
    final min = int.parse(m.group(2)!);
    return min < 60 ? int.parse(m.group(1)!) * 60 + min : null;
  }
  final n = int.tryParse(t);
  return n != null && n > 0 ? n : null;
}

String fmtRaceTime(num min) => '${min ~/ 60}:${(min % 60).round().toString().padLeft(2, '0')}';

class _RaceFuelScreenState extends State<RaceFuelScreen> {
  final _api = RunFeaturesApi.instance;
  final _km = TextEditingController();
  final _time = TextEditingController();
  final _gel = TextEditingController();
  Map<String, dynamic>? _r;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load(initial: true);
  }

  @override
  void dispose() {
    _km.dispose();
    _time.dispose();
    _gel.dispose();
    super.dispose();
  }

  Future<void> _load({bool initial = false}) async {
    final q = <String, String>{'tz': '${RunFeaturesApi.tzOffsetMin}'};
    if (!initial) {
      final km = parseBodyNum(_km.text);
      final min = parseRaceTime(_time.text);
      final gel = parseBodyNum(_gel.text);
      if (km == null || km <= 0) {
        rfSnack(context, 'Escribe la distancia en km');
        return;
      }
      if (_time.text.trim().isNotEmpty && min == null) {
        rfSnack(context, 'Tiempo como h:mm (ej. 3:45)');
        return;
      }
      q['distanceKm'] = '$km';
      if (min != null) q['targetMin'] = '$min';
      if (gel != null) q['gelCarbsG'] = '$gel';
    }
    setState(() => _busy = true);
    try {
      final r = await _api.get('/nutrition/race', q);
      if (!mounted) return;
      setState(() {
        _r = r;
        _error = null;
        _km.text = '${r['distanceKm']}';
        _time.text = fmtRaceTime(r['targetMin'] as num);
        _gel.text = '${(r['during'] as Map)['gelCarbsG']}';
      });
    } catch (e) {
      if (mounted) setState(() => _error = initial ? null : rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    return Scaffold(
      appBar: AppBar(title: const Text('Plan de carrera')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
            children: [
              RfCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (r?['raceName'] != null) Text('${r!['raceName']} · ${fmtDay(r['raceDate'])}', style: AppTheme.titleMedium),
                  Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: [
                    SizedBox(width: 100, child: TextField(controller: _km, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Distancia', suffixText: 'km'))),
                    SizedBox(width: 110, child: TextField(controller: _time, keyboardType: TextInputType.datetime, decoration: const InputDecoration(labelText: 'Tiempo', hintText: '3:45', suffixText: 'h'))),
                    SizedBox(width: 100, child: TextField(controller: _gel, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Gel', suffixText: 'g'))),
                    FilledButton(onPressed: _busy ? null : () => _load(), child: const Text('Calcular')),
                  ]),
                  if (r?['estimated'] == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Tiempo estimado con tu ritmo medio (${fmtPaceMin(r!['paceMin'] as num)}/km). Pon tu tiempo objetivo para afinarlo.',
                        style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                      ),
                    ),
                  if (r?['weightKg'] == null && r != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Registra tu peso (Perfil → Peso y medidas) para ver los gramos.', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
                    ),
                  if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: AppTheme.bodySmall.copyWith(color: AppTheme.error))),
                ]),
              ),
              if (r == null && !_busy)
                const RfEmpty(icon: Icons.flag_outlined, title: 'Arma tu plan de carrera', subtitle: 'Escribe la distancia y tu tiempo objetivo.'),
              if (r != null) ..._plan(r),
            ],
          ),
        ),
      ),
    );
  }

  Widget _block(String emoji, String title, List<String> lines, {String? tip}) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: RfCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$emoji $title', style: AppTheme.titleMedium),
          const SizedBox(height: 6),
          for (final l in lines) Text(l, style: AppTheme.bodyMedium),
          if (tip != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tip, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))),
        ]),
      ),
    );
  }

  List<Widget> _plan(Map r) {
    final load = r['carbLoad'] as Map?;
    final b = r['breakfast'] as Map;
    final during = r['during'] as Map;
    final gels = (during['gels'] as List).cast<Map>();
    final fluids = r['fluids'] as Map;
    final rec = r['recovery'] as Map;
    final gelName = r['gelName'] == null ? 'gel' : r['gelName'].toString();
    return [
      if (load != null)
        _block('🍝', 'Carga de carbohidratos · 2 días antes', [
          if ((load['dates'] as List).isNotEmpty) '${fmtDay((load['dates'] as List).first)} y ${fmtDay((load['dates'] as List).last)}',
          '${(load['gPerKg'] as List).join('–')} g de carbohidratos por kg al día${load['gramsPerDay'] != null ? ' (~${load['gramsPerDay']} g)' : ''}',
        ], tip: load['tip']?.toString())
      else
        _block('🍝', 'Carga de carbohidratos', ['No hace falta en menos de 90 min: come normal y algo más de carbohidratos la cena anterior.']),
      _block('🥣', 'Desayuno · ${b['hoursBefore']} h antes', [
        '${(b['gPerKg'] as List).join('–')} g/kg de carbohidratos${b['carbsG'] != null ? ' · unos ${b['carbsG']} g' : ''}',
      ], tip: b['tip']?.toString()),
      _block('⚡', 'Durante · ${during['range']}', [
        if (gels.isEmpty) 'Sin geles.',
        if (gels.isNotEmpty) '${gels.length} × $gelName de ${during['gelCarbsG']} g, cada ${during['everyMin']} min (${during['totalCarbsG']} g en total)',
      ], tip: during['tip']?.toString()),
      if (gels.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: RowGroup(margin: EdgeInsets.zero, children: [
            for (var i = 0; i < gels.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  SizedBox(width: 36, child: Text('${i + 1}', style: AppTheme.mono(color: AppTheme.primary))),
                  Expanded(child: Text(gels[i]['clock'].toString(), style: AppTheme.mono())),
                  Text('km ${fmtKg(gels[i]['km'] as num)}', style: AppTheme.mono(color: AppTheme.grey)),
                ]),
              ),
          ]),
        ),
      _block('💧', 'Líquidos · ${fluids['range']}', [
        'Unos ${fluids['totalMl']} ml en toda la carrera',
        if (fluids['sodium'] != null) fluids['sodium'].toString(),
      ], tip: fluids['tip']?.toString()),
      _block('🔁', 'Recuperación · primera hora', [
        if (rec['carbsG'] != null) '${rec['carbsG']} g de carbohidratos + ${rec['proteinG']} g de proteína',
      ], tip: rec['tip']?.toString()),
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          'Guía general para corredores sanos. Si tienes una condición médica o un nutricionista, sigue su indicación.',
          style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey),
        ),
      ),
    ];
  }
}
