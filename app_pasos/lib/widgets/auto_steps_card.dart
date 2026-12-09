import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/theme.dart';
import '../providers/challenge_provider.dart';
import '../providers/step_provider.dart';
import '../services/pedometer_service.dart';

/// Conteo automático de pasos (podómetro del celular) con un toque para
/// registrarlos en los retos activos.
class AutoStepsCard extends StatefulWidget {
  const AutoStepsCard({super.key});

  @override
  State<AutoStepsCard> createState() => _AutoStepsCardState();
}

class _AutoStepsCardState extends State<AutoStepsCard> {
  final _ped = PedometerService.instance;
  bool? _enabled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ped.isEnabled().then((v) {
      if (mounted) setState(() => _enabled = v);
    });
  }

  Future<void> _toggle(bool on) async {
    if (on) {
      final ok = await _ped.enable();
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_ped.error.value ?? 'No se pudo activar el podómetro')),
        );
      }
      if (mounted) setState(() => _enabled = ok);
    } else {
      await _ped.disable();
      if (mounted) setState(() => _enabled = false);
    }
  }

  Future<void> _register(int steps) async {
    final challenges = context.read<ChallengeProvider>().challenges.where((c) => c.status == 'active').toList();
    final stepProv = context.read<StepProvider>();
    final messenger = ScaffoldMessenger.of(context);
    if (challenges.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('No tienes retos activos')));
      return;
    }
    if (steps <= stepProv.todaySteps) {
      messenger.showSnackBar(SnackBar(content: Text('Ya registraste ${stepProv.todaySteps} pasos hoy')));
      return;
    }
    setState(() => _saving = true);
    final now = DateTime.now();
    var ok = 0;
    for (final c in challenges) {
      if (await stepProv.saveSteps(c.id, DateTime(now.year, now.month, now.day), steps)) ok++;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    messenger.showSnackBar(SnackBar(content: Text('$steps pasos registrados en $ok reto${ok == 1 ? '' : 's'} ✅')));
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || _enabled == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.border),
        ),
        child: ValueListenableBuilder<int?>(
          valueListenable: _ped.todaySteps,
          builder: (context, steps, _) {
            return Row(
              children: [
                const Icon(Icons.directions_walk, color: AppTheme.tertiary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _enabled! ? 'Podómetro: ${steps ?? 0} pasos hoy' : 'Contar pasos automáticamente',
                        style: AppTheme.titleMedium,
                      ),
                      Text(
                        _enabled! ? 'Cuenta desde que lo activaste hoy' : 'Usa el sensor del celular',
                        style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                      ),
                    ],
                  ),
                ),
                if (_enabled! && (steps ?? 0) > 0)
                  TextButton(
                    onPressed: _saving ? null : () => _register(steps!),
                    child: const Text('Registrar'),
                  ),
                Switch(value: _enabled!, onChanged: _toggle),
              ],
            );
          },
        ),
      ),
    );
  }
}
