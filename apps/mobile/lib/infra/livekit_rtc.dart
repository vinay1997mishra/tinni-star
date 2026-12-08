import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';

import '../ui/tinni_style.dart';
import 'agora_rtc.dart';
import 'backend_http.dart';
import 'realtime.dart';

/// LiveKit RTC adapter — side-by-side with Agora, never a replacement.
///
/// Voice in Tinni Star defaults to Agora ([VoiceProviderConfig] keeps
/// [VoiceProvider.agora] as the default). This adapter only runs when
/// the flag is switched to LiveKit, and it talks to the self-hosted
/// LiveKit server only — no LiveKit Cloud. Tokens come from the Tinni
/// Worker (`POST /livekit/token`); the API key/secret never reach the
/// app, exactly like the Agora token flow.
///
/// Known v1 limits (documented, not hidden):
/// * Audio voice only in the UI: the room screen renders video through
///   the Agora engine, so camera publishing here has no LiveKit video
///   surface yet. [setCameraPublished] still publishes the track for
///   other LiveKit clients, and the room screen keeps the camera
///   button Agora-only.
/// * The LiveKit Flutter SDK (2.x) has no silent token refresh, so
///   [refreshToken] re-joins with a fresh token (a brief audio gap),
///   unlike Agora's silent renewal.
class LiveKitRtcAdapter implements RtcAdapter {
  LiveKitRtcAdapter({
    required this.apiBase,
    this.channelType = 'party',
    this.deviceKey = '',
    HttpClient? httpClient,
  }) : _httpClient = httpClient ?? HttpClient();

  final Uri apiBase;

  /// Kept for parity with [AgoraRtcAdapter]: the Tinni Worker LiveKit
  /// endpoint names the room by room id and does not need the channel
  /// type, but callers pass the same value either way.
  final String channelType;

  /// The device key the server's device-ban check needs (same rule as
  /// the Agora token fetch: the fetch must carry x-device-id).
  final String deviceKey;
  final HttpClient _httpClient;

  Room? _room;
  EventsListener<RoomEvent>? _listener;
  String _roomId = '';
  String _userId = '';
  String _authToken = '';
  String _serverUrl = '';
  bool _publishing = false;
  bool _publishingCamera = false;
  bool _speakerphoneOn = true;
  bool _remoteAudioEnabled = true;
  bool _leaving = false;
  bool _disposed = false;
  RtcConnectionState _state = RtcConnectionState.idle;
  Timer? _renewTimer;

  final ValueNotifier<Map<String, double>> _speakingLevels =
      ValueNotifier<Map<String, double>>(const <String, double>{});
  final ValueNotifier<int> _mediaRevision = ValueNotifier<int>(0);
  final StreamController<AgoraGiftEvent> _giftEvents =
      StreamController<AgoraGiftEvent>.broadcast();

  @override
  RtcConnectionState get state => _state;

  @override
  bool get publishingMic => _publishing;

  @override
  ValueListenable<Map<String, double>> get speakingLevelsListenable =>
      _speakingLevels;

  ValueListenable<int> get mediaRevisionListenable => _mediaRevision;

  Stream<AgoraGiftEvent> get giftEvents => _giftEvents.stream;

  bool get publishingCamera => _publishingCamera;
  bool get speakerphoneOn => _speakerphoneOn;

  @override
  Future<void> join(String roomId, String userId, {String? authToken}) async {
    if (roomId.trim().isEmpty || userId.trim().isEmpty) {
      _state = RtcConnectionState.failed;
      throw StateError('roomId and userId are required');
    }
    if (authToken == null || authToken.trim().isEmpty) {
      _state = RtcConnectionState.failed;
      throw StateError('Tinni Star session is required for voice');
    }
    await leave();
    _state = RtcConnectionState.joining;
    _roomId = roomId.trim();
    _userId = userId.trim();
    _authToken = authToken;

    try {
      final credentials = await _fetchCredentials(roomId: _roomId);
      final serverUrl = credentials['server_url']?.toString() ?? '';
      final token = credentials['token']?.toString() ?? '';
      if (serverUrl.isEmpty || token.isEmpty) {
        throw StateError('LiveKit voice credentials are incomplete');
      }
      _serverUrl = serverUrl;
      await _connectRoom(token);
      _scheduleRenewal(credentials['expires_in']);
    } catch (_) {
      _state = RtcConnectionState.failed;
      await _destroyRoom();
      rethrow;
    }
  }

  Future<void> _connectRoom(String token) async {
    final room = Room(
      roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
    );
    _room = room;
    _subscribeEvents(room);
    // The mic starts muted, like Agora (publishMicrophoneTrack: false):
    // the user unmutes from the seat/mic button after joining.
    await room.connect(_serverUrl, token).timeout(const Duration(seconds: 25));
    _leaving = false;
    _state = RtcConnectionState.joined;
    _notifyMediaChanged();
  }

  void _subscribeEvents(Room room) {
    final listener = room.createListener();
    _listener = listener;
    listener.on<RoomDisconnectedEvent>((_) {
      if (_leaving || _disposed) return;
      _state = RtcConnectionState.failed;
      _notifyMediaChanged();
    });
    listener.on<ParticipantConnectedEvent>((_) => _notifyMediaChanged());
    listener.on<TrackSubscribedEvent>((event) async {
      // A track that arrives while remote audio is muted stays muted.
      if (_remoteAudioEnabled) return;
      if (event.track.kind != TrackType.AUDIO) return;
      try {
        await event.publication.unsubscribe();
      } catch (_) {}
    });
    listener.on<ParticipantDisconnectedEvent>((event) {
      final identity = event.participant.identity;
      final next = Map<String, double>.from(_speakingLevels.value)
        ..remove(identity);
      _speakingLevels.value = Map<String, double>.unmodifiable(next);
      _notifyMediaChanged();
    });
    listener.on<ActiveSpeakersChangedEvent>((event) {
      final next = <String, double>{};
      for (final speaker in event.speakers) {
        if (speaker.identity == _userId) continue;
        final level = speaker.audioLevel.clamp(0.0, 1.0).toDouble();
        if (level > 0.01) next[speaker.identity] = level < 0.18 ? 0.18 : level;
      }
      _speakingLevels.value = Map<String, double>.unmodifiable(next);
    });
    listener.on<DataReceivedEvent>((event) {
      if (event.topic != 'gift') return;
      try {
        final decoded = jsonDecode(utf8.decode(event.data));
        if (decoded is Map) {
          _giftEvents.add(
            AgoraGiftEvent(
              packet: Map<String, dynamic>.from(decoded),
              senderAccount: event.participant?.identity ?? '',
            ),
          );
        }
      } catch (_) {
        // Ignore malformed or unrelated data packets.
      }
    });
  }

  Future<void> _scheduleRenewal(dynamic expiresIn) async {
    _renewTimer?.cancel();
    final seconds = int.tryParse(expiresIn?.toString() ?? '') ?? 3600;
    final delaySeconds = (seconds - 90).clamp(30, 3500).toInt();
    _renewTimer = Timer(Duration(seconds: delaySeconds), () {
      unawaited(refreshToken());
    });
  }

  /// Re-mint the voice token now (seat changes). The LiveKit Flutter
  /// SDK has no silent token refresh, so this re-joins with a fresh
  /// token and restores the mic/camera state afterwards. A failed
  /// re-join keeps the error local (like Agora's renewal, which logs
  /// and keeps the old token) instead of crashing the caller.
  @override
  Future<void> refreshToken() async {
    if (_state != RtcConnectionState.joined || _authToken.isEmpty) return;
    final wasMic = _publishing;
    final wasCamera = _publishingCamera;
    try {
      final credentials = await _fetchCredentials(roomId: _roomId);
      final token = credentials['token']?.toString() ?? '';
      final serverUrl = credentials['server_url']?.toString() ?? '';
      if (token.isEmpty || serverUrl.isEmpty) return;
      _serverUrl = serverUrl;
      _state = RtcConnectionState.reconnecting;
      await _destroyRoom();
      await _connectRoom(token);
      if (wasMic) await setMicPublished(true);
      if (wasCamera) await setCameraPublished(true);
      _scheduleRenewal(credentials['expires_in']);
    } catch (error) {
      debugPrint('Tinni Star LiveKit token renewal failed: $error');
      if (_state == RtcConnectionState.reconnecting) {
        _state = RtcConnectionState.failed;
      }
    }
  }

  Future<Map<String, dynamic>> _fetchCredentials({
    required String roomId,
  }) async {
    final request = await openBackendRequest(
      _httpClient,
      'POST',
      apiBase.replace(path: '/livekit/token'),
    );
    request.headers.contentType = ContentType.json;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_authToken');
    final device = deviceKey.trim();
    if (device.isNotEmpty) request.headers.set('x-device-id', device);
    request.write(jsonEncode(<String, dynamic>{'room_id': roomId}));
    final response = await closeBackendRequest(request);
    final raw = await readBackendResponse(response);
    final decoded = raw.trim().isEmpty ? <String, dynamic>{} : jsonDecode(raw);
    final data = decoded is Map
        ? decoded.map((key, value) => MapEntry(key.toString(), value))
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        cleanErrorMessage(
          data['error']?.toString(),
          fallback: 'Unable to connect voice',
        ),
      );
    }
    return data;
  }

  @override
  Future<void> setMicPublished(bool enabled) async {
    if (_state != RtcConnectionState.joined || _room == null) {
      throw StateError('LiveKit voice channel is not joined');
    }
    await _room!.localParticipant?.setMicrophoneEnabled(enabled);
    _publishing = enabled;
  }

  @override
  Future<void> setRemoteAudioEnabled(bool enabled) async {
    _remoteAudioEnabled = enabled;
    final room = _room;
    if (room == null) return;
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.audioTrackPublications) {
        try {
          if (enabled) {
            await publication.subscribe();
          } else {
            await publication.unsubscribe();
          }
        } catch (_) {
          // One track failing must not block the rest.
        }
      }
    }
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    await AudioManager.instance.setSpeakerOutputPreferred(enabled);
    _speakerphoneOn = enabled;
  }

  Future<void> setCameraPublished(bool enabled) async {
    final room = _room;
    if (_state != RtcConnectionState.joined || room == null) {
      throw StateError('LiveKit voice channel is not joined');
    }
    await room.localParticipant?.setCameraEnabled(enabled);
    _publishingCamera = enabled;
    _notifyMediaChanged();
  }

  Future<void> publishGiftEvent(Map<String, dynamic> event) async {
    final room = _room;
    if (_state != RtcConnectionState.joined || room == null) {
      throw StateError('LiveKit gift data channel is unavailable');
    }
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(event)));
    if (bytes.length > 1024) {
      throw StateError('Gift event exceeds data packet limit');
    }
    await room.localParticipant?.publishData(
      bytes,
      reliable: true,
      topic: 'gift',
    );
  }

  void _notifyMediaChanged() {
    if (_disposed) return;
    _mediaRevision.value = _mediaRevision.value + 1;
  }

  @override
  Future<void> leave() async {
    _renewTimer?.cancel();
    _renewTimer = null;
    _publishing = false;
    _publishingCamera = false;
    if (_speakingLevels.value.isNotEmpty) {
      _speakingLevels.value = const <String, double>{};
    }
    await _destroyRoom();
    _state = RtcConnectionState.idle;
    _notifyMediaChanged();
  }

  Future<void> _destroyRoom() async {
    final listener = _listener;
    _listener = null;
    if (listener != null) {
      try {
        await listener.dispose();
      } catch (_) {}
    }
    final room = _room;
    _room = null;
    if (room == null) return;
    _leaving = true;
    try {
      await room.disconnect();
    } catch (_) {}
    try {
      await room.dispose();
    } catch (error) {
      debugPrint('Tinni Star LiveKit room cleanup failed: $error');
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _renewTimer?.cancel();
    unawaited(leave());
    _speakingLevels.dispose();
    _mediaRevision.dispose();
    unawaited(_giftEvents.close());
    _httpClient.close(force: true);
  }
}
