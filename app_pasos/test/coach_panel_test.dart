import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/screens/panel/coach_panel_screen.dart';
import 'package:app_pasos/screens/run_features/plan_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('riesgo: etiqueta y color', () {
    expect(riskLabel('high'), 'Alto');
    expect(riskLabel('moderate'), 'Moderado');
    expect(riskLabel('low'), 'Bajo');
    expect(riskLabel('unknown'), '—');
    expect(riskLabel(null), '—');
    expect(riskColor('high'), AppTheme.error);
    expect(riskColor('unknown'), AppTheme.grey);
  });

  test('cumplimiento: color por umbral', () {
    expect(adherenceColor(null), AppTheme.grey);
    expect(adherenceColor(85), AppTheme.tertiary);
    expect(adherenceColor(80), AppTheme.tertiary);
    expect(adherenceColor(60), AppTheme.gold);
    expect(adherenceColor(59), AppTheme.error);
    expect(pctLabel(null), '—');
    expect(pctLabel(72), '72 %');
  });

  test('días desde la última carrera', () {
    expect(daysAgoLabel(null), 'Sin carreras');
    expect(daysAgoLabel(0), 'Hoy');
    expect(daysAgoLabel(1), 'Ayer');
    expect(daysAgoLabel(9), 'Hace 9 días');
  });

  test('plan: día combinado correr + gimnasio', () {
    expect(withGym({'gymRoutine': 'Pierna'}, 'Z2'), 'Z2 · + Gym: Pierna');
    expect(withGym({'gymRoutine': 'Pierna'}, ''), '+ Gym: Pierna');
    expect(withGym({}, 'Z2'), 'Z2');
    expect(withGym({'gymRoutine': ''}, 'Z2'), 'Z2');
  });
}
