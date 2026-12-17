import 'dart:async';

import 'package:app_pasos/screens/main_shell.dart';
import 'package:app_pasos/screens/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pick(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('bienvenida: tres respuestas, se guardan y abre la pestaña elegida', (tester) async {
    WelcomeAnswers? saved;
    int? tab;
    await tester.pumpWidget(MaterialApp(
      home: WelcomeScreen(
        save: (a) async {
          saved = a;
          return true;
        },
        onDone: (t) => tab = t,
      ),
    ));
    await pick(tester, 'Gimnasio');
    await pick(tester, 'Ganar músculo');
    await tester.tap(find.text('3 días'));
    await tester.pump();
    expect(saved, (focus: 'gym', goal: 'gain_muscle', days: 3));
    expect(tab, MainShell.tabGym);
  });

  testWidgets('bienvenida: se puede volver y saltar sin guardar', (tester) async {
    var saves = 0;
    int? tab;
    await tester.pumpWidget(MaterialApp(
      home: WelcomeScreen(save: (_) async => ++saves > 0, onDone: (t) => tab = t),
    ));
    await pick(tester, 'Trail');
    await tester.tap(find.byTooltip('Pregunta anterior'));
    await tester.pumpAndSettle();
    expect(find.text('¿Qué quieres hacer primero?'), findsOneWidget);
    await tester.tap(find.text('Saltar'));
    expect(tab, MainShell.tabHome);
    expect(saves, 0);
  });

  testWidgets('bienvenida: si falla el guardado, igual entra y avisa', (tester) async {
    int? tab;
    final gate = Completer<bool>();
    await tester.pumpWidget(MaterialApp(home: WelcomeScreen(save: (_) => gate.future, onDone: (t) => tab = t)));
    await pick(tester, 'Correr');
    await pick(tester, 'Bajar de peso');
    await tester.tap(find.text('2 días'));
    await tester.pump();
    expect(tab, isNull);
    gate.completeError(Exception('sin red'));
    await tester.pump();
    await tester.pump();
    expect(tab, MainShell.tabRun);
    expect(find.textContaining('No se guardaron'), findsOneWidget);
  });
}
