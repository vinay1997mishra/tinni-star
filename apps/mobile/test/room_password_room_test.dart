import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Password Room tool shows Password plus 4 digits, no space', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, contains("label: 'Password Room'"));
    expect(room, contains("'Password\$roomLockCode'"));
    expect(room, isNot(contains("'Password \$roomLockCode'")));
    expect(room, isNot(contains('5-digit')));
  });

  test('room password prompt takes exactly 4 digits', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, contains('LengthLimitingTextInputFormatter(4)'));
    expect(room, contains(r"RegExp(r'^\d{4}$')"));
    expect(room, contains("'4-digit room password'"));
  });

  test('lock and unlock popup is owner-only and hides after 2 seconds', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, contains('Has been set as a password room'));
    expect(room, contains('Entering the room requires a'));
    expect(room, contains('No password required to enter the'));
    expect(room, contains('All unbanned users have access to'));
    expect(room, contains('if (!isRoomHost || !mounted) return;'));
    expect(room, contains('Duration(seconds: 2)'));
    expect(room, contains('Icons.lock_open_rounded'));
  });
}
