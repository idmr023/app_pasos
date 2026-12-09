import 'package:app_pasos/providers/auth_provider.dart';
import 'package:app_pasos/screens/login_screen.dart';
import 'package:app_pasos/screens/register_screen.dart';
import 'package:app_pasos/services/coach_reminders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Martes 9 de marzo de 2027, 10:00.
final now = DateTime(2027, 3, 9, 10);
final days = <Map>[
  {'date': '2027-03-09', 'kind': 'run', 'type': 'easy', 'title': 'Rodaje suave', 'km': 8, 'hint': 'suave 7:00–7:30/km, < 150 ppm', 'answered': false},
  {'date': '2027-03-10', 'kind': 'run', 'type': 'quality', 'title': 'Calidad 6x800', 'km': 9.5},
  {'date': '2027-03-11', 'kind': 'gym', 'type': 'gym', 'title': 'Gym piernas', 'km': 0},
  {'date': '2027-03-12', 'kind': 'rest', 'title': 'Descanso'},
  {'date': '2027-03-14', 'kind': 'run', 'type': 'long', 'title': 'Fondo', 'km': 18, 'weeklyCheckin': true},
];

void main() {
  test('apagado: no programa nada', () {
    expect(buildReminders(days, const CoachReminderSettings(), now), isEmpty);
  });

  test('días de entreno: mañana + tarde; descanso: nada; domingo: check-in', () {
    final r = buildReminders(days, const CoachReminderSettings(enabled: true), now, coachName: 'Kusi');
    // Hoy la mañana (7:00) ya pasó: solo la tarde.
    final today = r.where((x) => x.when.day == 9).toList();
    expect(today.length, 1);
    expect(today.first.title, '¿Ya entrenaste? 👟');
    expect(today.first.body, 'Tocaba rodaje suave 8 km. Cuéntale a Kusi cómo te fue.');
    expect(today.first.when, DateTime(2027, 3, 9, 19, 30));
    // Mañana: "Hoy toca" con km decimales.
    expect(r.any((x) => x.title == '🏃 Hoy toca: Calidad 6x800 9,5 km'), isTrue);
    // Gym.
    expect(r.any((x) => x.title == '💪 Hoy toca: Gym piernas'), isTrue);
    // Descanso: nada el 12.
    expect(r.where((x) => x.when.day == 12), isEmpty);
    // Domingo: fondo + check-in a las 18:00 con payload weekly.
    final weekly = r.firstWhere((x) => x.payload == 'weekly');
    expect(weekly.when, DateTime(2027, 3, 14, 18));
    // Ids únicos.
    expect(r.map((x) => x.id).toSet().length, r.length);
  });

  test('ya respondiste hoy o la sesión está hecha: hoy no molesta', () {
    final d = [
      {...days[0], 'answered': true},
      {...days[1], 'done': true},
    ];
    expect(buildReminders(d, const CoachReminderSettings(enabled: true), now), isEmpty);
  });

  test('sin "Hoy toca" de la mañana y horas propias', () {
    const s = CoachReminderSettings(enabled: true, morning: false, eveningTime: TimeOfDay(hour: 21, minute: 15), sunday: false);
    final r = buildReminders(days, s, now);
    expect(r.every((x) => x.title.startsWith('¿Ya entrenaste?')), isTrue);
    expect(r.first.when, DateTime(2027, 3, 9, 21, 15));
  });

  test('los ajustes se guardan y se recuperan', () async {
    SharedPreferences.setMockInitialValues({});
    expect((await CoachReminderSettings.load()).enabled, isFalse);
    await const CoachReminderSettings(enabled: true, morning: false, eveningTime: TimeOfDay(hour: 20, minute: 45)).save();
    final s = await CoachReminderSettings.load();
    expect(s.enabled, isTrue);
    expect(s.morning, isFalse);
    expect(s.eveningTime, const TimeOfDay(hour: 20, minute: 45));
    expect(s.sundayTime, const TimeOfDay(hour: 18, minute: 0));
  });

  group('Google Contraseñas (autocompletar)', () {
    Widget wrap(Widget w) => ChangeNotifierProvider(create: (_) => AuthProvider(), child: MaterialApp(home: w));

    List<Iterable<String>?> hints(WidgetTester t) =>
        t.widgetList<TextField>(find.byType(TextField)).map((f) => f.autofillHints).toList();

    testWidgets('inicio de sesión: usuario y contraseña en un AutofillGroup', (tester) async {
      await tester.pumpWidget(wrap(const LoginScreen()));
      expect(find.byType(AutofillGroup), findsOneWidget);
      final h = hints(tester);
      expect(h, contains(contains(AutofillHints.username)));
      expect(h, contains(contains(AutofillHints.password)));
    });

    testWidgets('registro: usuario y contraseña nuevos', (tester) async {
      await tester.pumpWidget(wrap(const RegisterScreen()));
      expect(find.byType(AutofillGroup), findsOneWidget);
      final h = hints(tester);
      expect(h, contains(contains(AutofillHints.newUsername)));
      expect(h.where((x) => x?.contains(AutofillHints.newPassword) ?? false).length, 2);
    });
  });
}
