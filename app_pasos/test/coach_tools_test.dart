import 'dart:convert';

import 'package:app_pasos/screens/panel/group_report.dart';
import 'package:app_pasos/screens/panel/session_comments.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(String name, {Map? paces, bool following = true}) => {
      'user': {'_id': name, 'name': name},
      'following': following,
      'planName': following ? 'Maratón' : null,
      'compliance': following ? {'adherence': 80, 'adherence14': 75, 'weekDoneKm': 22, 'weekPlannedKm': 30} : null,
      'load': {
        'weekly': [{'km': 20}, {'km': 24.5}],
        'km28': 90,
        'avgPace': 5.75,
        'daysSinceRun': 1,
        'risk': {'level': 'moderate', 'acwr': 1.4},
      },
      'alerts': [{'level': 'moderate', 'text': 'Carga en zona de riesgo'}],
      'paces': paces,
    };

void main() {
  test('reporte PDF: se genera con tildes, emojis y atletas sin plan', () async {
    final bytes = await buildGroupReportPdf('Maratón 2027 🏃', {
      'today': '2026-12-10',
      'summary': {'athletes': 2, 'following': 1, 'avgAdherence14': 75, 'weekKm': 40, 'atRisk': 1},
      'athletes': [
        _row('María Huamán 💪', paces: {'labels': {'easy': '6:00–6:30', 'threshold': '5:05', 'interval': null}}),
        _row('Ñato Pérez', following: false),
      ],
    });
    expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
    expect(bytes.length, greaterThan(1500));
  });

  test('reporte PDF: grupo sin atletas', () async {
    final bytes = await buildGroupReportPdf('Vacío', {'today': '2026-12-10', 'summary': {}, 'athletes': []});
    expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
  });

  testWidgets('comentario: autor, coach y texto', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: CommentBubble(comment: {
          'text': 'Buen ritmo, mañana más suave',
          'fromCoach': true,
          'mine': false,
          'author': {'name': 'Jessica'},
          'createdAt': null,
        }),
      ),
    ));
    expect(find.text('Buen ritmo, mañana más suave'), findsOneWidget);
    expect(find.textContaining('🧢 Jessica'), findsOneWidget);
  });
}
