import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cold start: saved session opens app first, verify in background', () {
    final state = File('lib/app/app_state.dart').readAsStringSync();
    expect(state, contains('_verifyRestoredSession(token, provider, savedUserId)'));
    expect(state, contains('unawaited(_verifyRestoredSession'));
    // Splash must not wait on the refresh network call any more.
    final restore = state.substring(
      state.indexOf('Future<bool> _restorePersistedSession'),
      state.indexOf('Future<void> _verifyRestoredSession'),
    );
    expect(restore, isNot(contains('await backend.refreshSession')));
    expect(restore, contains('isAuthenticated = true;'));
  });

  test('party list phone cache: saved on refresh, loaded at cold start', () {
    final state = File('lib/app/app_state.dart').readAsStringSync();
    expect(state, contains('_loadCachedRooms()'));
    expect(state, contains('unawaited(_saveCachedRooms())'));
    expect(state, contains("'tinnistar.rooms_cache'"));
  });

  test('room voice: mic permission runs parallel with join', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, contains('final voicePermissionFuture ='));
    expect(room, contains('await voicePermissionFuture'));
  });

  test('party tab refresh is parallel, not serial', () {
    final home = File('lib/screens/home_shell.dart').readAsStringSync();
    final tab0 = home.substring(home.indexOf('Future<void> _refreshPartyTab'));
    expect(tab0.substring(0, 600), contains('Future.wait'));
  });

  test('session refresh timeout is 8s, not the shared 15s', () {
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    final refresh = api.substring(api.indexOf('refreshSession'));
    expect(refresh.substring(0, 400), contains('Duration(seconds: 8)'));
  });
}
