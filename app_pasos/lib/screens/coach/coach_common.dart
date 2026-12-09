import 'package:flutter/material.dart';

import '../../config/theme.dart';

/// Piezas comunes del Coach de maratón (perfil, check-in, bitácora).

const dayKinds = ['rest', 'easy', 'quality', 'long', 'gym', 'technique', 'cross'];

String dayKindLabel(String? k) => switch (k) {
      'easy' => 'Rodaje suave',
      'quality' => 'Calidad',
      'long' => 'Fondo largo',
      'gym' => 'Gym',
      'technique' => 'Técnica + suave',
      'cross' => 'Cruzado',
      _ => 'Descanso',
    };

const weekdayNames = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];

/// Etiqueta, color y emoji de cada veredicto del coach.
(String, Color, String) verdictStyle(String? v) => switch (v) {
      'seguir' => ('SEGUIR', AppTheme.tertiary, '✅'),
      'mantener' => ('MANTENER', AppTheme.gold, '⏸️'),
      'bajar' => ('BAJAR', AppTheme.secondary, '⬇️'),
      'parar' => ('PARAR', AppTheme.error, '🛑'),
      'no-entrenar' => ('NO ENTRENAR', AppTheme.error, '🤒'),
      _ => ('SIN CHECK-IN', AppTheme.grey, '📝'),
    };

String riskLabelEs(String? level) => switch (level) {
      'low' => 'bajo',
      'moderate' => 'moderado',
      'high' => 'alto',
      _ => 'sin datos',
    };

String sessionTypeEs(String? t) => switch (t) {
      'easy' => 'suave',
      'recovery' => 'regenerativo',
      'long' => 'fondo',
      'tempo' => 'tempo',
      'intervals' => 'series',
      'quality' => 'calidad',
      'technique' => 'técnica',
      'race' => 'carrera',
      _ => t ?? '—',
    };

/// "7:30" válido (min:seg por km).
bool isPace(String s) => RegExp(r'^\d{1,2}:[0-5]\d$').hasMatch(s.trim());

/// "2:23:02", "5:00", "25:30" o "5:50/km".
bool isTimeMark(String s) => RegExp(r'^(\d{1,2}:)?\d{1,2}:[0-5]\d(/km)?$').hasMatch(s.trim());

/// Lunes (YYYY-MM-DD) de la semana de [d].
String mondayKey(DateTime d) {
  final m = DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
  return '${m.year}-${m.month.toString().padLeft(2, '0')}-${m.day.toString().padLeft(2, '0')}';
}

String dateKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Color del dolor 0–10 (verde → ámbar → rojo; ≥ 4 es "parar").
Color painColor(num level) {
  if (level >= 4) return AppTheme.error;
  if (level >= 2) return AppTheme.gold;
  return AppTheme.tertiary;
}

class SectionTitle extends StatelessWidget {
  final String text;
  final String? hint;
  const SectionTitle(this.text, {super.key, this.hint});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: AppTheme.titleMedium),
            if (hint != null) Text(hint!, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          ],
        ),
      );
}
