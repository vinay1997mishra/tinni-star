// LiveKit voice build lock (Tinni, 2026-12-08).
//
// LiveKit is the only voice provider. It talks to the self-hosted
// server only (no LiveKit Cloud), and mints its token from the Tinni
// Worker (POST /livekit/token) — the API key/secret never reach the
// app. The previous provider was removed completely.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LiveKit SDK is a dependency and the adapter fetches Worker tokens', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('livekit_client: ^2.15.0'));
    expect(pubspec, isNot(contains('agora_rtc_engine')));

    final adapter = File('lib/infra/livekit_rtc.dart').readAsStringSync();
    expect(adapter, contains("'/api/livekit/token'"));
    expect(adapter, contains('server_url'));
    expect(adapter, contains('setMicrophoneEnabled('));
    expect(adapter, contains('publishData('));
    expect(adapter, contains("topic: 'gift'"));
    expect(adapter, contains('DataReceivedEvent'));
    expect(adapter, contains('ActiveSpeakersChangedEvent'));
    expect(adapter, contains('setSpeakerOutputPreferred('));
    expect(adapter, contains('implements RtcAdapter'));
    // Background noise pakka on (2026-12-19) + awaaz problem report.
    expect(adapter, contains('noiseSuppression: true'));
    expect(adapter, contains('echoCancellation: true'));
    expect(adapter, contains('voiceIsolation: true'));
    expect(adapter, contains('typingNoiseDetection: true'));
    expect(adapter, contains("'voice_break'"));
    expect(adapter, contains("'mic_fail'"));
    // No LiveKit Cloud anywhere: the token response's server_url comes
    // from the Worker, which points at the self-hosted server.
    expect(adapter, isNot(contains('livekit.cloud')));
    expect(adapter, isNot(contains('apiKey:')));

    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('LiveKitClient.initialize()'));
  });

  test(
    'LiveKit is the only voice provider, nothing of the old one remains',
    () {
      expect(File('lib/infra/agora_rtc.dart').existsSync(), isFalse);
      expect(File('lib/infra/voice_provider.dart').existsSync(), isFalse);
      final party = File('lib/screens/room_screen.dart').readAsStringSync();
      final direct = File(
        'lib/screens/direct_call_screen.dart',
      ).readAsStringSync();
      final game = File('lib/screens/game_room_screen.dart').readAsStringSync();
      expect(party, contains('LiveKitRtcAdapter('));
      expect(direct, contains('LiveKitRtcAdapter('));
      expect(game, contains('LiveKitRtcAdapter('));
      expect(party.toLowerCase(), isNot(contains('agora')));
      expect(direct.toLowerCase(), isNot(contains('agora')));
      expect(game.toLowerCase(), isNot(contains('agora')));
      final adapter = File('lib/infra/livekit_rtc.dart').readAsStringSync();
      expect(adapter.toLowerCase(), isNot(contains('agora')));
      final realtime = File('lib/infra/realtime.dart').readAsStringSync();
      expect(realtime.toLowerCase(), isNot(contains('agora')));
    },
  );

  test('LiveKit gift events flow through the same verified handler', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, contains('_bindRtcEvents('));
    expect(room, contains('Voice/video connected'));
    expect(room, contains('VideoTrackRenderer('));
  });
}
