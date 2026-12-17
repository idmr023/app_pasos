import 'package:app_pasos/screens/delete_account_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget home) =>
    MaterialApp(home: home, routes: {'/login': (_) => const Scaffold(body: Text('LOGIN'))});

void main() {
  const button = 'Eliminar mi cuenta para siempre';

  Future<void> tapDelete(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text(button), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
  }

  testWidgets('sin contraseña no llama al servidor; con error deja reintentar', (tester) async {
    final sent = <String>[];
    var cleaned = 0;
    await tester.pumpWidget(_app(DeleteAccountScreen(
      delete: (p) async {
        sent.add(p);
        return p == 'buena123' ? null : 'La contraseña es incorrecta';
      },
      cleanDevice: () async => cleaned++,
    )));

    await tapDelete(tester);
    expect(sent, isEmpty);
    expect(find.text('Escribe tu contraseña para confirmar'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'mala');
    await tapDelete(tester);
    expect(find.text('La contraseña es incorrecta'), findsOneWidget);
    expect(cleaned, 0);

    await tester.enterText(find.byType(TextField), 'buena123');
    await tapDelete(tester);
    expect(sent, ['mala', 'buena123']);
    expect(cleaned, 1);
    expect(find.text('LOGIN'), findsOneWidget);
  });

  testWidgets('cabe en 320 px con letra al 200 %', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)), child: child!),
      home: DeleteAccountScreen(delete: (_) async => null),
    ));
    await tester.scrollUntilVisible(find.text('Conservar mi cuenta'), 200, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
  });
}
