import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// 2026-12-14: asal APK Worker origin par ja raha tha (CI dart-define
// override), isliye game purane config par atke the. Origin ab
// GCloud front-door hai; bridge bet cap Tinni ke sabse bade chip
// (100000) tak hai.
void main() {
  test('build origin GCloud front-door hai, Worker nahi', () {
    final workflow =
        File('../../.github/workflows/tinni-star-build.yml').readAsStringSync();
    expect(workflow, contains('tinni-api-iooovy5e7q-uc.a.run.app'));
    expect(workflow, isNot(contains('workers.dev')));
  });

  test('game bridge bet cap 100000 hai', () {
    final h5 = File('lib/h5/h5_page.dart').readAsStringSync();
    expect(h5, contains('final int maxBet = 100000;'));
  });

  test('greedy fallback chips 200 se start hain', () {
    final screen =
        File('lib/screens/greedy_girl_screen.dart').readAsStringSync();
    expect(
      screen,
      contains('[200, 500, 1000, 5000, 10000, 50000, 100000]'),
    );
  });
}
