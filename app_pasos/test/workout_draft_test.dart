import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app_pasos/models/routine.dart';
import 'package:app_pasos/providers/gym_provider.dart';
import 'package:app_pasos/screens/gym/workout_screen.dart';
import 'package:app_pasos/services/workout_draft.dart';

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

Finder get _vertical => find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Wakelock no existe en tests: con runAsync su error sí llegaría al test.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
  });

  group('WorkoutDraftStore', () {
    test('guarda y recupera el borrador', () async {
      await WorkoutDraftStore.save({'routineName': 'Pierna', 'items': []});
      final d = await WorkoutDraftStore.load();
      expect(d?['routineName'], 'Pierna');
    });

    test('un borrador de más de 12 h se descarta y se borra', () async {
      final t0 = DateTime(2026, 12, 18, 8);
      await WorkoutDraftStore.save({'routineName': 'Pierna'}, now: t0);
      expect(await WorkoutDraftStore.load(now: t0.add(const Duration(hours: 11))), isNotNull);
      expect(await WorkoutDraftStore.load(now: t0.add(const Duration(hours: 13))), isNull);
      expect(await WorkoutDraftStore.load(now: t0), isNull); // ya se borró
    });

    test('un borrador dañado no rompe: null', () async {
      SharedPreferences.setMockInitialValues({'workout_draft_v1': '{no es json'});
      expect(await WorkoutDraftStore.load(), isNull);
    });

    test('clear lo elimina', () async {
      await WorkoutDraftStore.save({'routineName': 'Pierna'});
      await WorkoutDraftStore.clear();
      expect(await WorkoutDraftStore.load(), isNull);
    });
  });

  testWidgets('la app se cierra a mitad del entrenamiento: se retoma con series, peso y reloj', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(WorkoutScreen(routineName: 'Pierna', routineId: 'r1', exercises: _exercises())));
    await tester.pump();

    await tester.tap(find.byTooltip('más peso'));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Hecho'), 200, scrollable: _vertical);
    await tester.tap(find.text('Hecho'));
    await tester.pumpAndSettle();
    if (find.text('2 o 3').evaluate().isNotEmpty) {
      await tester.tap(find.text('2 o 3'));
      await tester.pumpAndSettle(const Duration(milliseconds: 600));
    }
    // El reloj de 500 ms guarda el borrador.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    final draft = await tester.runAsync(WorkoutDraftStore.load);
    expect(draft, isNotNull);
    expect(draft!['routineId'], 'r1');

    // "Android cerró la app": pantalla nueva a partir del borrador, 10 min después.
    draft['startedAt'] = DateTime.now().subtract(const Duration(minutes: 10)).millisecondsSinceEpoch;
    draft.remove('rest');
    await tester.pumpWidget(const SizedBox());
    final screen = WorkoutScreen.fromDraft(draft);
    expect(screen, isNotNull);
    await tester.pumpWidget(_app(screen!));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('1/3 series'), findsOneWidget);
    expect(find.textContaining('10:0'), findsOneWidget); // el reloj siguió
    expect(find.text('SERIE 2 DE 2'), findsOneWidget);
    expect(find.text('2.5 kg', findRichText: true), findsOneWidget); // la serie 2 heredó el peso
  });

  testWidgets('salir sin series marcadas borra el borrador', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => WorkoutScreen(routineName: 'Pierna', exercises: _exercises())),
        ),
        child: const Text('abrir'),
      ),
    )));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(await tester.runAsync(WorkoutDraftStore.load), isNotNull);

    await tester.tap(find.byTooltip('Salir'));
    await tester.pumpAndSettle();
    expect(find.text('abrir'), findsOneWidget);
    expect(await tester.runAsync(WorkoutDraftStore.load), isNull);
  });

  testWidgets('ejercicio por tiempo: cuenta atrás con preparación que marca la serie sola', (tester) async {
    _phone(tester);
    final plank = [RoutineExercise(exerciseId: 'x2', exerciseName: 'Plancha', sets: 2, reps: '10s', restTime: 30, order: 0)];
    await tester.pumpWidget(_app(WorkoutScreen(routineName: 'Core', exercises: plank)));
    await tester.pump();

    await tester.scrollUntilVisible(find.text('Iniciar 10 s'), 200, scrollable: _vertical);
    await tester.tap(find.text('Iniciar 10 s'));
    await tester.pump();
    expect(find.text('PREPÁRATE'), findsOneWidget);
    expect(find.text('Solté antes'), findsNothing);

    // El reloj de la pantalla usa la hora real: se espera de verdad en runAsync.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5200)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('AGUANTA'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Aguanta ~1 s y suelta antes: se anota lo aguantado y la serie queda hecha.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1300)));
    await tester.tap(find.text('Solté antes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('AGUANTA'), findsNothing);
    expect(find.text('DESCANSO'), findsOneWidget); // la serie quedó marcada
    expect(find.textContaining('1/2 series'), findsOneWidget);
  });

  testWidgets('cancelar la cuenta atrás no marca la serie', (tester) async {
    _phone(tester);
    final plank = [RoutineExercise(exerciseId: 'x2', exerciseName: 'Plancha', sets: 1, reps: '30s', restTime: 30, order: 0)];
    await tester.pumpWidget(_app(WorkoutScreen(routineName: 'Core', exercises: plank)));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Iniciar 30 s'), 200, scrollable: _vertical);
    await tester.tap(find.text('Iniciar 30 s'));
    await tester.pump();
    await tester.tap(find.text('Cancelar'));
    await tester.pump();
    expect(find.text('PREPÁRATE'), findsNothing);
    expect(find.textContaining('0/1 series'), findsOneWidget);
  });
}
