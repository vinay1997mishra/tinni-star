// LiveKit voice side-by-side build lock (Tinni, 2026-12-08).
//
// Agora stays the default voice provider. LiveKit runs only when
// VoiceProviderConfig is switched, talks to the self-hosted server
// only (no LiveKit Cloud), and mints its token from the Tinni Worker
// (POST /livekit/token) — the API key/secret never reach the app.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LiveKit SDK is a dependency and the adapter fetches Worker tokens', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('livekit_client: ^2.15.0'));
    expect(pubspec, contains('agora_rtc_engine: ^6.6.4'));

    final adapter = File('lib/infra/livekit_rtc.dart').readAsStringSync();
    expect(adapter, contains("'/livekit/token'"));
    expect(adapter, contains('server_url'));
    expect(adapter, contains('setMicrophoneEnabled('));
    expect(adapter, contains('publishData('));
    expect(adapter, contains("topic: 'gift'"));
    expect(adapter, contains('DataReceivedEvent'));
    expect(adapter, contains('ActiveSpeakersChangedEvent'));
    expect(adapter, contains('setSpeakerOutputPreferred('));
    expect(adapter, contains('implements RtcAdapter'));
    // No LiveKit Cloud anywhere: the token response's server_url comes
    // from the Worker, which points at the self-hosted server.
    expect(adapter, isNot(contains('livekit.cloud')));
    expect(adapter, isNot(contains('apiKey:')));

    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('LiveKitClient.initialize()'));
  });

  test('voice provider defaults to Agora and switches only via the flag', () {
    final provider = File('lib/infra/voice_provider.dart').readAsStringSync();
    expect(
      provider,
      contains('static VoiceProvider current = VoiceProvider.agora;'),
    );
    expect(provider, contains('LiveKitRtcAdapter('));
    expect(provider, contains('AgoraRtcAdapter('));
    expect(provider, contains('createAdapter('));
  });

  test('LiveKit gift events flow through the same verified handler', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, contains('_bindLiveKitEvents('));
    expect(room, contains('LiveKit voice connected'));
    expect(room, contains('Video is not available on LiveKit yet'));
  });
}
