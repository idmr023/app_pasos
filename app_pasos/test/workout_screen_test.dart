import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:app_pasos/models/routine.dart';
import 'package:app_pasos/providers/gym_provider.dart';
import 'package:app_pasos/screens/gym/routine_detail_screen.dart';
import 'package:app_pasos/screens/gym/workout_screen.dart';
import 'package:app_pasos/screens/gym/workout_summary_screen.dart';

List<RoutineExercise> _exercises() => [
      RoutineExercise(exerciseId: 'x1', exerciseName: 'Sentadilla', sets: 2, reps: '8-12', restTime: 90, order: 0, repsMin: 8, repsMax: 12),
      RoutineExercise(exerciseId: 'x2', exerciseName: 'Plancha', sets: 1, reps: '45s', restTime: 30, order: 1),
    ];

Widget _app(Widget home) => ChangeNotifierProvider(
      create: (_) => GymProvider(),
      child: MaterialApp(home: home),
    );

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<void> _open(WidgetTester tester) async {
  _phone(tester);
  await tester.pumpWidget(_app(WorkoutScreen(routineName: 'Pierna', exercises: _exercises())));
  await tester.pump();
}

/// Toca "Hecho" y responde la calibración si aparece.
Future<void> _done(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('Hecho'),
    200,
    scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first,
  );
  await tester.tap(find.text('Hecho'));
  await tester.pumpAndSettle();
  if (find.text('2 o 3').evaluate().isNotEmpty) {
    await tester.tap(find.text('2 o 3'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
  }
}

void main() {
  testWidgets('modo guiado: un ejercicio a la vez con la serie en grande', (tester) async {
    await _open(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('EJERCICIO 1 DE 2'), findsOneWidget);
    expect(find.text('Sentadilla'), findsOneWidget);
    expect(find.text('SERIE 1 DE 2'), findsOneWidget);
    expect(find.text('Hecho'), findsOneWidget);
    expect(find.textContaining('toca Hecho al terminar'), findsOneWidget);
  });

  testWidgets('+ sube el peso y Hecho abre el descanso con lo que viene', (tester) async {
    await _open(tester);

    await tester.tap(find.byTooltip('más peso'));
    await tester.tap(find.byTooltip('más peso'));
    await tester.pump();
    expect(find.text('5 kg', findRichText: true), findsOneWidget); // 2 × 2,5 kg

    await _done(tester);
    expect(find.text('DESCANSO'), findsOneWidget);
    expect(find.text('LO QUE VIENE'), findsOneWidget);
    expect(find.textContaining('1/3 series'), findsOneWidget);

    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();
    expect(find.text('DESCANSO'), findsNothing);
    expect(find.text('SERIE 2 DE 2'), findsOneWidget);
  });

  testWidgets('al terminar las series pasa solo al siguiente ejercicio', (tester) async {
    await _open(tester);

    await _done(tester);
    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();
    await _done(tester);
    await tester.tap(find.text('Saltar'));
    await tester.pumpAndSettle();

    expect(find.text('EJERCICIO 2 DE 2'), findsOneWidget);
    expect(find.text('SEGUNDOS'), findsOneWidget); // plancha por tiempo
  });

  testWidgets('"Ver todo" muestra la tabla y el número cambia el tipo de serie', (tester) async {
    await _open(tester);

    await tester.tap(find.byTooltip('Ver todo'));
    await tester.pumpAndSettle();
    expect(find.text('ANTERIOR'), findsNWidgets(2));

    await tester.tap(find.text('1').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calentamiento'));
    await tester.pumpAndSettle();
    expect(find.text('C'), findsOneWidget);

    await tester.tap(find.byTooltip('Modo guiado'));
    await tester.pumpAndSettle();
    expect(find.text('Hecho'), findsOneWidget);
  });

  testWidgets('pantalla angosta (360 px): guiado y descanso sin desbordes', (tester) async {
    tester.view.physicalSize = const Size(720, 1520);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(WorkoutScreen(routineName: 'Pierna con un nombre largo', exercises: _exercises())));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await _done(tester);
    expect(find.text('DESCANSO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('el detalle de la rutina tiene editar, eliminar e iniciar', (tester) async {
    _phone(tester);
    final routine = Routine(id: 'r1', name: 'Pierna', exercises: _exercises());
    await tester.pumpWidget(_app(RoutineDetailScreen(routine: routine)));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Editar rutina'), findsOneWidget);
    expect(find.byTooltip('Eliminar rutina'), findsOneWidget);
    expect(find.text('Plancha'), findsOneWidget);

    await tester.tap(find.text('Iniciar entrenamiento'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutScreen), findsOneWidget);
  });

  test('comparación con la sesión anterior', () {
    expect(WorkoutSummaryScreen.deltaPct(1100, 1000), '+10 %');
    expect(WorkoutSummaryScreen.deltaPct(900, 1000), '−10 %');
    expect(WorkoutSummaryScreen.deltaPct(1000, 1000), 'igual');
    expect(WorkoutSummaryScreen.deltaPct(1000, 0), isNull);
    expect(WorkoutSummaryScreen.fmtDuration(3900), '1 h 05 min');
  });
}
