import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/utils/rocket_progress.dart';

void main() {
  group('calculateRocketProgress', () {
    test('starts at zero and clamps negative totals', () {
      expect(calculateRocketProgress(0)['completed'], 0);
      expect(calculateRocketProgress(-100)['current_progress'], 0);
      expect(calculateRocketProgress(-100)['percent'], 0.0);
      expect(calculateRocketProgress(74999)['completed'], 0);
    });

    test('uses cumulative room-gift milestone totals', () {
      final levelOne = calculateRocketProgress(75000);
      expect(levelOne['completed'], 1);
      expect(levelOne['current_progress'], 75000);
      expect(levelOne['current_target'], 112500);

      final levelTwo = calculateRocketProgress(112500);
      expect(levelTwo['completed'], 2);
      expect(levelTwo['current_progress'], 112500);
      expect(levelTwo['current_target'], 156250);
    });

    test('keeps levels 11–18 progressing and marks all stages complete at level 18', () {
      final levelTen = calculateRocketProgress(637500);
      expect(levelTen['completed'], 10);
      expect(levelTen['current_progress'], 637500);
      expect(levelTen['current_target'], 731250);
      expect(levelTen['percent'], closeTo(637500 / 731250, 1e-9));

      final levelEleven = calculateRocketProgress(731250);
      expect(levelEleven['completed'], 11);
      expect(levelEleven['current_progress'], 731250);
      expect(levelEleven['current_target'], 831250);

      final levelTwelve = calculateRocketProgress(831250);
      expect(levelTwelve['completed'], 12);
      expect(levelTwelve['current_progress'], 831250);
      expect(levelTwelve['current_target'], 937500);

      final levelSeventeen = calculateRocketProgress(1425000);
      expect(levelSeventeen['completed'], 17);
      expect(levelSeventeen['current_progress'], 1425000);
      expect(levelSeventeen['current_target'], 1562500);

      final completed = calculateRocketProgress(1562500);
      expect(completed['completed'], 18);
      expect(completed['current_progress'], 1562500);
      expect(completed['current_target'], 1562500);
      expect(completed['percent'], 1.0);
      expect(calculateRocketProgress(1875000)['completed'], 18);
    });
  });
}
