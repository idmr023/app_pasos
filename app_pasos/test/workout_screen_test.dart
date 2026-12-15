import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:app_pasos/models/routine.dart';
import 'package:app_pasos/providers/gym_provider.dart';
import 'package:app_pasos/screens/gym/workout_screen.dart';
import 'package:app_pasos/screens/gym/routine_detail_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    // wakelock_plus no existe en el entorno de tests.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
  });

  testWidgets('El entrenamiento se dibuja en un celular sin errores de layout', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => GymProvider(),
      child: MaterialApp(
        home: WorkoutScreen(routineName: 'Pierna', exercises: [
          RoutineExercise(exerciseId: 'custom_sentadilla', exerciseName: 'Sentadilla', sets: 4, reps: '8-10', repsMin: 8, repsMax: 10),
        ]),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Sentadilla'), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);
  });

  test('Duración estimada y descanso legible', () {
    final ex = [
      RoutineExercise(exerciseId: 'a', sets: 4, reps: '8-10', restTime: 120),
      RoutineExercise(exerciseId: 'b', sets: 3, reps: '45s', restTime: 30),
    ];
    // 4×(40+120) + 3×(45+30) = 640 + 225 = 865 s ≈ 14 min
    expect(estimatedRoutineMinutes(ex), 14);
    expect(formatRest(45), '45 s');
    expect(formatRest(120), '2 min');
    expect(formatRest(90), '1:30 min');
  });

  testWidgets('El detalle de la rutina muestra los datos sin editar', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final routine = Routine(id: 'r1', name: 'Pierna', isWarmup: false, exercises: [
      RoutineExercise(exerciseId: 'custom_sentadilla', exerciseName: 'Sentadilla', sets: 4, reps: '8-10', repsMin: 8, repsMax: 10, restTime: 120),
    ]);
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => GymProvider(),
      child: MaterialApp(home: RoutineDetailScreen(routine: routine)),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Sentadilla'), findsOneWidget);
    expect(find.text('4 series × 8-10 reps · descanso 2 min'), findsOneWidget);
    expect(find.text('Sin peso: se calibra al entrenar'), findsOneWidget);
    expect(find.text('Empezar entrenamiento'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });
}
