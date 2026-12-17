import 'package:app_pasos/screens/run_features/social_runs_screen.dart';
import 'package:app_pasos/utils/social_runs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json([Map<String, dynamic> over = const {}]) => {
      'name': 'Jueves en el malecón',
      'url': 'https://x1platano.com/events/10/demo',
      'kind': 'social',
      'startAt': '2026-12-18T01:30:00.000Z',
      'organizer': 'Club Demo',
      'place': 'Parque Kennedy',
      'locality': 'Miraflores',
      'region': 'Lima',
      'lat': -12.1211,
      'lng': -77.0297,
      'approx': true,
      'distancesKm': [6, 21.1],
      'price': 0,
      'distanceKm': 3.2,
      ...over,
    };

void main() {
  test('etiquetas: hora de Perú, lugar, distancia y precio', () {
    final r = SocialRun.fromJson(_json());
    expect(r.whenLabel, 'Jue 17 dic, 20:30');
    expect(r.whereLabel, 'Parque Kennedy, Miraflores, Lima');
    expect(r.awayLabel, 'a ~3 km');
    expect(r.distancesLabel, '6K · 21.1K');
    expect(r.priceLabel, 'Gratis');
    expect(r.mapsUri.queryParameters['query'], 'Parque Kennedy, Miraflores, Lima, Perú');
  });

  test('punto exacto, sin hora y sin datos opcionales', () {
    final r = SocialRun.fromJson(_json({'approx': false, 'allDay': true, 'startAt': '2026-12-19T05:00:00.000Z', 'price': null}));
    expect(r.whenLabel, 'Sáb 19 dic, hora por confirmar');
    expect(r.awayLabel, 'a 3,2 km');
    expect(r.priceLabel, isNull);
    expect(r.mapsUri.queryParameters['query'], '-12.1211,-77.0297');
    expect(SocialRun.fromJson(_json({'distanceKm': null})).awayLabel, isNull);
  });

  testWidgets('la tarjeta enlaza a la fuente y cabe en pantallas angostas', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: SocialRunCard(run: SocialRun.fromJson(_json()), sourceName: 'x1Plátano'))),
    ));
    expect(find.text('Ver en x1Plátano'), findsOneWidget);
    expect(find.text('6K · 21.1K · Gratis'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
