import 'package:flutter/foundation.dart';

enum RtcConnectionState { idle, joining, joined, reconnecting, failed }

abstract interface class RtcAdapter {
  RtcConnectionState get state;
  bool get publishingMic;
  ValueListenable<Map<String, double>> get speakingLevelsListenable;

  Future<void> join(String roomId, String userId, {String? authToken});

  Future<void> leave();
  Future<void> setMicPublished(bool enabled);
  Future<void> setRemoteAudioEnabled(bool enabled);

  /// Switch the earpiece/speakerphone output. The local fallback is
  /// a no-op.
  Future<void> setSpeakerphoneOn(bool enabled);

  /// Publish or stop the camera track. Adapters without video throw
  /// [StateError].
  Future<void> setCameraPublished(bool enabled);

  /// Publish a gift event to the room over the RTC data channel
  /// (LiveKit data packet). The Worker feed stays
  /// the recovery path when delivery fails. Adapters without a data
  /// channel throw [StateError].
  Future<void> publishGiftEvent(Map<String, dynamic> event);

  /// Re-mint the voice token now (e.g. the user's seat changed, and
  /// the server mints different privileges per seat).
  Future<void> refreshToken();

  /// Release the adapter.
  void dispose();
}

/// A gift event delivered live over the room's RTC data channel.
/// The packet is always verified against the Worker feed before it
/// plays, so an untrusted client cannot fake a gift.
class RtcGiftEvent {
  const RtcGiftEvent({required this.packet, required this.senderAccount});

  final Map<String, dynamic> packet;
  final String senderAccount;
}

class LocalRtcAdapter implements RtcAdapter {
  RtcConnectionState _state = RtcConnectionState.idle;
  bool _publishing = false;
  final ValueNotifier<Map<String, double>> _speakingLevels =
      ValueNotifier<Map<String, double>>(const <String, double>{});

  @override
  RtcConnectionState get state => _state;

  @override
  bool get publishingMic => _publishing;

  @override
  ValueListenable<Map<String, double>> get speakingLevelsListenable =>
      _speakingLevels;

  /// Local fallback adapter. Audit fix 2026-12-06 (§5.2 #14): this
  /// adapter has NO real voice behind it, so [join] must never report
  /// `joined` — callers (room screen) treat a throw here as "voice
  /// unavailable" instead of showing a connected mic that cannot hear
  /// or speak. [setMicPublished] still refuses while not joined, and
  /// [setRemoteAudioEnabled]/[refreshToken] stay no-ops because there
  /// is no remote audio or token to manage.
  @override
  Future<void> join(String roomId, String userId, {String? authToken}) async {
    if (roomId.isEmpty || userId.isEmpty) {
      _state = RtcConnectionState.failed;
      throw StateError('roomId and userId are required');
    }
    _state = RtcConnectionState.failed;
    throw StateError(
      'Local voice mode has no real voice connection — '
      'voice is unavailable.',
    );
  }

  @override
  Future<void> leave() async {
    _publishing = false;
    _state = RtcConnectionState.idle;
  }

  @override
  Future<void> setMicPublished(bool enabled) async {
    if (_state != RtcConnectionState.joined) {
      throw StateError('RTC room is not joined');
    }
    _publishing = enabled;
  }

  @override
  Future<void> setRemoteAudioEnabled(bool enabled) async {}

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {}

  @override
  Future<void> setCameraPublished(bool enabled) async {
    throw StateError('Local voice mode has no camera');
  }

  @override
  Future<void> publishGiftEvent(Map<String, dynamic> event) async {
    throw StateError('Local voice mode has no data channel');
  }

  @override
  Future<void> refreshToken() async {}

  @override
  void dispose() => _speakingLevels.dispose();
}
