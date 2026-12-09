import 'package:app_pasos/screens/coach/marathon_coach_screen.dart';
import 'package:app_pasos/widgets/coach_avatar.dart';
import 'package:app_pasos/widgets/coach_companion_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget w) => MaterialApp(home: Scaffold(body: Center(child: w)));

void main() {
  test('coachMoodFrom: nombres del backend y valor por defecto', () {
    expect(coachMoodFrom('proud'), CoachMood.proud);
    expect(coachMoodFrom('sleepy'), CoachMood.sleepy);
    expect(coachMoodFrom('???'), CoachMood.happy);
    expect(coachMoodFrom(null), CoachMood.happy);
  });

  testWidgets('el avatar se dibuja con cada ánimo y accesorio', (tester) async {
    for (final acc in CoachAccessory.values) {
      for (final m in CoachMood.values) {
        await tester.pumpWidget(_wrap(CoachAvatar(mood: m, animate: false, style: CoachAvatarStyle(accessory: acc))));
        expect(tester.takeException(), isNull);
      }
    }
    expect(find.bySemanticsLabel('Coach, tu coach'), findsOneWidget);
  });

  testWidgets('el avatar animado no deja timers colgando', (tester) async {
    await tester.pumpWidget(_wrap(const CoachAvatar(mood: CoachMood.cheer)));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox());
  });

  test('el estilo del avatar se guarda y se recupera', () async {
    SharedPreferences.setMockInitialValues({});
    await const CoachAvatarStyle(name: 'Kusi', color: Color(0xFF10B981), accessory: CoachAccessory.cap).save();
    final s = await CoachAvatarStyle.load();
    expect(s.name, 'Kusi');
    expect(s.accessory, CoachAccessory.cap);
    expect(s.color.toARGB32(), const Color(0xFF10B981).toARGB32());
  });

  testWidgets('el globo escribe el texto completo', (tester) async {
    await tester.pumpWidget(_wrap(const SizedBox(width: 300, child: SpeechBubble(text: '¿Ya entrenaste hoy?', color: Colors.black))));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('¿Ya entrenaste hoy?'), findsNWidgets(2)); // reserva + visible
  });

  test('DiaryStrip.faceOf', () {
    expect(DiaryStrip.faceOf({'status': 'done', 'feeling': 5}), '🤩');
    expect(DiaryStrip.faceOf({'status': 'done'}), '✅');
    expect(DiaryStrip.faceOf({'status': 'skipped', 'reason': 'sick'}), '🤒');
    expect(DiaryStrip.faceOf({'status': 'rest'}), '😴');
  });

  testWidgets('DiaryStrip muestra los días', (tester) async {
    await tester.pumpWidget(_wrap(const DiaryStrip(days: [
      {'date': '2027-03-09', 'status': 'done', 'feeling': 4, 'actual': {'km': 8.2}, 'reply': '¡Bien ahí!'},
      {'date': '2027-03-10', 'status': 'skipped', 'reason': 'pain', 'pain': {'level': 4}, 'reply': 'Fisio.'},
    ])));
    expect(find.text('🙂'), findsOneWidget);
    expect(find.text('🤕'), findsOneWidget);
    expect(find.text('8,2 km'), findsOneWidget);
    await tester.tap(find.text('🙂'));
    await tester.pumpAndSettle();
    expect(find.text('¡Bien ahí!'), findsOneWidget);
  });
}
