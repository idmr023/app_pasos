import 'package:app_pasos/screens/coach_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('isCoachEntry: query, fragmento y ruta /coach', () {
    expect(isCoachEntry(Uri.parse('https://x.pe/app/?entrada=coach')), isTrue);
    expect(isCoachEntry(Uri.parse('https://x.pe/app/?entrada=coach#/')), isTrue);
    expect(isCoachEntry(Uri.parse('https://x.pe/app/#/coach/login')), isTrue);
    expect(isCoachEntry(Uri.parse('https://x.pe/app/#/?entrada=coach')), isTrue);
    expect(isCoachEntry(Uri.parse('https://x.pe/app/')), isFalse);
    expect(isCoachEntry(Uri.parse('https://x.pe/app/#/login')), isFalse);
    expect(isCoachEntry(Uri.parse('https://x.pe/app/?entrada=atleta')), isFalse);
  });
}
