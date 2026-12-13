import 'package:app_pasos/screens/run_features/events/event_common.dart';
import 'package:app_pasos/screens/run_features/events/event_form_screen.dart';
import 'package:app_pasos/services/run_features_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('check-in: dorsal, código o enlace del QR', () {
    expect(eventCheckinBody('1001'), {'bib': 1001});
    expect(eventCheckinBody(' e5376987 '), {'code': 'e5376987'});
    expect(eventCheckinBody('https://x.pe/e/abc/r/E5376987', undo: true), {
      'code': 'https://x.pe/e/abc/r/E5376987',
      'undo': true,
    });
  });

  test('montos y estados', () {
    expect(fmtSoles(0), 'Gratis');
    expect(fmtSoles(null), 'Gratis');
    expect(fmtSoles(40), 'S/ 40.00');
    expect(kRegStatusLabels.keys, containsAll(['pending_payment', 'payment_review', 'confirmed', 'rejected', 'cancelled']));
  });

  testWidgets('EventTile: organizador ve inscritos y pagos por revisar; corredor su estado', (tester) async {
    final e = {
      '_id': 'e1',
      'title': 'Corre por Lima 10K',
      'date': DateTime.now().add(const Duration(days: 10)).toUtc().toIso8601String(),
      'place': 'Parque Kennedy',
      'status': 'published',
      'categories': [
        {'name': '5K'},
        {'name': '10K'},
      ],
      'registrations': 42,
      'toReview': 3,
      'mine': null,
    };
    Future<void> pump(Map m, bool manage) => tester.pumpWidget(
      MaterialApp(home: Scaffold(body: EventTile(e: m, canManage: manage, onTap: () {}))),
    );
    await pump(e, true);
    expect(find.text('42 inscritos'), findsOneWidget);
    expect(find.text('3 pagos por revisar'), findsOneWidget);
    expect(find.text('Inscripciones abiertas'), findsOneWidget);

    await pump({
      ...e,
      'toReview': null,
      'mine': {'code': 'ABCDEFGH', 'status': 'confirmed', 'bib': 1001},
    }, false);
    expect(find.textContaining('inscritos'), findsNothing);
    expect(find.text('Inscrita · #1001'), findsOneWidget);
  });

  testWidgets('Formulario nuevo: 5K y 10K por defecto; sin precio no pide Yape', (tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: EventFormScreen(clubId: 'c1')));
    expect(find.widgetWithText(TextField, 'Nombre (ej. 10K)'), findsNWidgets(2));
    expect(find.textContaining('las inscripciones se confirman solas'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Precio S/').first, '25');
    await tester.pump();
    expect(find.widgetWithText(TextField, 'Celular Yape/Plin'), findsOneWidget);
    expect(find.text('Publicar y copiar enlace'), findsOneWidget);
  });
}
