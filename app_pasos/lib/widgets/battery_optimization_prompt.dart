import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/services/battery_optimization_service.dart';

const _dontAskKey = 'battery_prompt_dont_ask';

/// Antes de una carrera: si Android puede "dormir" la app (ahorro de
/// batería), explica el problema y ofrece la excepción. Nunca bloquea el
/// inicio: siempre se puede seguir sin ella.
Future<void> ensureBatteryOptimizationExemption(BuildContext context) async {
  if (!BatteryOptimizationService.isSupported) return;
  if (await BatteryOptimizationService.isIgnoringOptimizations()) return;

  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_dontAskKey) == true) return;
  } catch (_) {}
  if (!context.mounted) return;

  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Row(
        children: [
          Icon(Icons.battery_alert, color: AppTheme.gold),
          SizedBox(width: 10),
          Expanded(child: Text('Que no se corte tu carrera')),
        ],
      ),
      content: const SingleChildScrollView(
        child: Text(
          'Con el celular desconectado del cargador, el ahorro de batería de '
          'Android puede pausar el GPS o los datos de HybridPace y tus '
          'espectadores dejarían de verte.\n\n'
          'Pulsa "Permitir" y acepta en el aviso del sistema.\n\n'
          'En Xiaomi, Redmi o POCO activa además "Inicio automático" y en '
          'Ahorro de batería elige "Sin restricciones". En Samsung, ve a '
          'Batería y quita HybridPace de las apps en suspensión. En Huawei, '
          'Honor u Oppo, en Batería elige "Administrar manualmente" o '
          '"Permitir actividad en segundo plano".',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, 'never'),
          child: const Text('No volver a preguntar'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, 'settings'),
          child: const Text('Ajustes de la app'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, 'allow'),
          child: const Text('Permitir'),
        ),
      ],
    ),
  );

  switch (choice) {
    case 'allow':
      await BatteryOptimizationService.requestIgnoreOptimizations();
      break;
    case 'settings':
      await BatteryOptimizationService.openAppSettings();
      break;
    case 'never':
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_dontAskKey, true);
      } catch (_) {}
      break;
  }
}
