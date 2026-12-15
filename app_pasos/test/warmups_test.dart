import 'package:app_pasos/data/warmups.dart';
import 'package:app_pasos/screens/gym/warmup_player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('catálogo: zonas del cuerpo y deportes, cada uno con movimientos', () {
    final ids = warmups.map((w) => w.id).toSet();
    expect(ids, containsAll(['upper', 'lower', 'full', 'run', 'swim', 'ride']));
    expect(ids.length, warmups.length, reason: 'ids únicos');
    for (final w in warmups) {
      expect(w.moves.length, greaterThanOrEqualTo(5), reason: w.id);
      expect(w.minutes, inInclusiveRange(3, 15), reason: '${w.id}: ${w.minutes} min');
    }
  });

  test('cantidad de cada movimiento', () {
    expect(const WarmupMove('a', 'b', seconds: 30).amount, '30 s');
    expect(const WarmupMove('a', 'b', seconds: 180).amount, '3 min');
    expect(const WarmupMove('a', 'b', reps: 10, perSide: true).amount, '10 por lado');
    expect(const WarmupMove('a', 'b', reps: 12).amount, '12 repeticiones');
    expect(const WarmupMove('a', 'b', detail: '200 m suave').amount, '200 m suave');
  });

  test('sugerencia según los ejercicios de la rutina', () {
    expect(suggestWarmupFor(['Sentadilla', 'Prensa de pierna', 'Peso muerto rumano']).id, 'lower');
    expect(suggestWarmupFor(['Press banca', 'Remo con barra', 'Curl de bíceps']).id, 'upper');
    expect(suggestWarmupFor(['Sentadilla', 'Press banca', 'Remo']).id, 'full');
    expect(suggestWarmupFor(['Plancha']).id, 'full');
    expect(suggestWarmupFor(['Sentadilla', 'Zancada', 'Hip thrust', 'Press militar']).id, 'lower');
  });

  test('calentamiento por deporte (trail usa el de correr)', () {
    expect(warmupForSport('run').id, 'run');
    expect(warmupForSport('trail').id, 'run');
    expect(warmupForSport('swim').id, 'swim');
    expect(warmupForSport('ride').id, 'ride');
  });

  testWidgets('reproductor: lista, cuenta atrás que avanza sola y "Hecho"', (tester) async {
    const w = Warmup(
      id: 't',
      title: 'Prueba',
      subtitle: '',
      group: 'body',
      icon: Icons.accessibility_new,
      moves: [
        WarmupMove('Círculos', 'gira', seconds: 3),
        WarmupMove('Sentadillas', 'baja', reps: 5),
      ],
    );
    await tester.pumpWidget(const MaterialApp(home: WarmupPlayerScreen(warmup: w)));
    expect(find.text('2 movimientos · ~1 min'), findsOneWidget);
    await tester.tap(find.text('Empezar'));
    await tester.pump();
    expect(find.text('MOVIMIENTO 1 DE 2'), findsOneWidget);
    expect(find.text('0:03'), findsOneWidget);
    expect(find.text('LO QUE VIENE'), findsOneWidget);

    // Pausa: el tiempo no corre.
    await tester.tap(find.text('Pausa'));
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('En pausa'), findsOneWidget);
    await tester.tap(find.text('Seguir'));
    await tester.pump();

    // El reloj es real (DateTime.now), así que avanzar con runAsync.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3300)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('MOVIMIENTO 2 DE 2'), findsOneWidget);
    expect(find.text('5 repeticiones'), findsOneWidget);
    await tester.tap(find.text('Hecho'));
    await tester.pump();
    expect(find.text('Calentamiento listo'), findsOneWidget);
    expect(find.text('Terminar'), findsOneWidget);
  });

  testWidgets('lista de calentamientos por zona y por deporte', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WarmupsScreen()));
    expect(find.text('POR ZONA DEL CUERPO'), findsOneWidget);
    expect(find.text('Brazos y hombros'), findsOneWidget);
    expect(find.text('Piernas'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Antes de la bici'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Antes de nadar'), findsOneWidget);
  });
}
