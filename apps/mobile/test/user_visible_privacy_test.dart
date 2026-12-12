import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('user-facing Google errors do not reveal package or signing details', () {
    final state = File('lib/app/app_state.dart').readAsStringSync();

    expect(state, isNot(contains('release SHA-1')));
    expect(state, isNot(contains('15:43:D7:77')));
    expect(
      state,
      contains('Google Login is temporarily unavailable'),
    );
    // Kaccha technical description user ke message me kabhi nahi jayega.
    expect(state, isNot(contains(r'($description)')));
    expect(state, isNot(contains(r'$detail')));
    expect(state, isNot(contains('not configured on the server')));
  });
}
