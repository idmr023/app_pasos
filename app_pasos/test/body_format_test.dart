import 'package:app_pasos/screens/body/body_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fmtDelta: signo, coma decimal y cero sin signo', () {
    expect(fmtDelta(-0.44), '−0,4');
    expect(fmtDelta(1.25, decimals: 2), '+1,25');
    expect(fmtDelta(0.01), '0,0');
    expect(fmtDelta(null), '—');
  });

  test('parseBodyNum acepta coma o punto', () {
    expect(parseBodyNum('72,4'), 72.4);
    expect(parseBodyNum(' 72.4 '), 72.4);
    expect(parseBodyNum(''), isNull);
    expect(parseBodyNum('abc'), isNull);
  });

  test('fmtKg', () {
    expect(fmtKg(72.44), '72,4');
    expect(fmtKg(null), '—');
  });
}
