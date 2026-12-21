import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// One ID, one room (Mr. Wrong, 2026-12-21): minimize karke dusre room
// me entry safal hote hi pehle room se pura exit (seat/presence/voice
// + floating circle band). Sirf minimize/background par ID room me
// rahe. Entry fail (password galat/block/kick) par pehla room safe.
void main() {
  test('successful entry into another room exits the minimized room', () {
    final app = File('lib/app/app_state.dart').readAsStringSync();
    final room = File('lib/screens/room_screen.dart').readAsStringSync();

    // Navigation-free cleanup is registered with the minimized room.
    expect(app, contains('minimizedRoomCleanup'));
    expect(room, contains('onCleanup: ({required bool sendServerLeave})'));
    expect(room, contains('navigator.removeRoute(roomRoute)'));

    // Cleanup stops the poll first (no silent re-join resurrection),
    // clears the circle at once, then server leave + voice disconnect.
    final cleanupStart = room.indexOf('Future<void> _cleanupMinimizedRoom');
    final cleanupEnd = room.indexOf(
      'Future<void> _minimizeRoom()',
      cleanupStart,
    );
    expect(cleanupStart, greaterThanOrEqualTo(0));
    expect(cleanupEnd, greaterThan(cleanupStart));
    final cleanup = room.substring(cleanupStart, cleanupEnd);
    expect(cleanup, contains('_leavingRoom = true;'));
    expect(cleanup, contains('roomPollTimer?.cancel();'));
    expect(cleanup, contains('clearMinimizedRoom(roomId: widget.room.id)'));
    expect(cleanup, contains('_leaveServerMembership()'));
    expect(cleanup, contains('_disconnectRoomRuntime()'));
    expect(
      cleanup.indexOf('roomPollTimer?.cancel();'),
      lessThan(cleanup.indexOf('_leaveServerMembership()')),
    );
  });

  test('cleanup runs only after the new room join succeeds', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();

    final connectStart = room.indexOf('Future<void> _connectVoice()');
    final joinedAt = room.indexOf('_roomJoined = true;', connectStart);
    final cleanupAt = room.indexOf('_exitMinimizedOtherRoom()', connectStart);
    expect(connectStart, greaterThanOrEqualTo(0));
    expect(joinedAt, greaterThan(connectStart));
    // After the successful join, never before it: a failed entry
    // (wrong password / blocked / kicked) returns earlier and the
    // minimized room is never touched.
    expect(cleanupAt, greaterThan(joinedAt));
    final beforeJoin = room.substring(connectStart, joinedAt);
    expect(beforeJoin, isNot(contains('_exitMinimizedOtherRoom')));
    expect(beforeJoin, isNot(contains('minimizedRoomClose')));
    // Offline/local entry also exits the minimized other room: the
    // screen is open, so circle/poll/voice must not stay alive.
    expect(room, contains('Offline/local entry'));
  });

  test('same minimized room resumes instead of opening a second copy', () {
    final app = File('lib/app/app_state.dart').readAsStringSync();
    final home = File('lib/screens/home_shell.dart').readAsStringSync();
    final profile = File('lib/screens/profile_screen.dart').readAsStringSync();
    final search = File(
      'lib/screens/global_search_screen.dart',
    ).readAsStringSync();
    final family = File(
      'lib/screens/family_detail_screen.dart',
    ).readAsStringSync();

    expect(app, contains('bool resumeMinimizedRoomIfSame(String roomId)'));
    // Home list + both Discover lists.
    expect(
      'resumeMinimizedRoomIfSame(room.id)'.allMatches(home).length,
      greaterThanOrEqualTo(3),
    );
    expect(profile, contains('resumeMinimizedRoomIfSame(room.id)'));
    expect(search, contains('resumeMinimizedRoomIfSame(room.id)'));
    expect(family, contains('resumeMinimizedRoomIfSame(roomId)'));
  });

  test('same-room duplicate teardown sends no server leave', () {
    final app = File('lib/app/app_state.dart').readAsStringSync();
    // The server membership belongs to the new screen when the room
    // is the same; only a different room gets the server leave.
    expect(app, contains('sendServerLeave: room.id != enteringRoomId'));
  });
}
