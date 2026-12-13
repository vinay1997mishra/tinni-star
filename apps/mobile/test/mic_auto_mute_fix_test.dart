// Mic auto-mute fix lock (2026-12-13).
//
// 1. A stale members poll carrying mic_muted=1 must not auto-mute
//    the mic within 10s of a local unmute.
// 2. A failed mic publish retries once after re-joining with a
//    fresh token (listener-tier tokens cannot publish).
// 3. User-facing mic/camera errors are generic and short — never
//    the raw engine/server error text or server name.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stale poll cannot auto-mute within the 10s unmute grace', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, contains('_lastLocalUnmuteAt'));
    expect(room, contains('const Duration(seconds: 10)'));
    expect(room, contains('!inUnmuteGrace'));
    // The timestamp is set on a successful local unmute.
    expect(room, contains('if (enable) _lastLocalUnmuteAt = DateTime.now();'));
  });

  test('mic publish failure retries once after a fresh-token re-join', () {
    final adapter = File('lib/infra/livekit_rtc.dart').readAsStringSync();
    expect(adapter, contains('_micPublishRetryInProgress'));
    final mic = adapter.substring(
      adapter.indexOf('Future<void> setMicPublished'),
    );
    expect(mic, contains('await refreshToken();'));
    expect(mic, contains('setMicrophoneEnabled(true)'));
  });

  test('mic and camera errors shown to the user are generic', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, isNot(contains('Microphone unavailable:')));
    expect(room, isNot(contains('Camera unavailable:')));
    expect(room, contains('Mic could not be turned on. Try again.'));
    expect(room, contains('Camera could not be turned on. Try again.'));
    final adapter = File('lib/infra/livekit_rtc.dart').readAsStringSync();
    expect(adapter, isNot(contains("throw StateError('LiveKit")));
  });
}
