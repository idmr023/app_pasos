import 'package:app_pasos/utils/live_speed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bici en km/h, correr en min/km', () {
    expect(liveSpeedOrPace(2.4, 'ride'), (label: 'Velocidad', value: '25,0 km/h'));
    expect(liveSpeedOrPace(5.5, 'run'), (label: 'Ritmo', value: '5:30 /km'));
    expect(liveSpeedOrPace(6.25, 'trail'), (label: 'Ritmo', value: '6:15 /km'));
    expect(liveSpeedOrPace(0, 'ride').value, '--');
    expect(liveSpeedOrPace(double.infinity, 'run').value, '--');
  });
}
