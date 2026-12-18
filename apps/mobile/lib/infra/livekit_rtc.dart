import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';

import '../ui/tinni_style.dart';
import 'backend_api.dart';
import 'backend_http.dart';
import 'crash_reporter.dart';
import 'realtime.dart';

/// LiveKit RTC adapter — the only voice provider in Tinni Star
/// (2026-12-08: the previous provider was removed completely).
///
/// It talks to the self-hosted LiveKit server only — no LiveKit Cloud.
/// Tokens come from the backend (`POST /api/livekit/token`); the API
/// key/secret never reach the app.
///
/// Known v1 limit (documented, not hidden): the LiveKit Flutter SDK
/// (2.x) has no silent token refresh, so [refreshToken] re-joins with
/// a fresh token (a brief audio gap).
/// One live video track in the room, for the video stage.
class LiveKitVideoEntry {
  const LiveKitVideoEntry({
    required this.identity,
    required this.track,
    required this.isLocal,
  });

  /// The Tinni Star user id of the publisher ('You' for local).
  final String identity;
  final VideoTrack track;
  final bool isLocal;
}

class LiveKitRtcAdapter implements RtcAdapter {
  LiveKitRtcAdapter({
    required this.apiBase,
    this.channelType = 'party',
    this.deviceKey = '',
    HttpClient? httpClient,
  }) : _httpClient = httpClient ?? HttpClient();

  final Uri apiBase;

  /// The Tinni Worker LiveKit endpoint names the room by room id and
  /// does not need the channel type, but callers pass the same value
  /// either way ('party', 'call' or 'game').
  final String channelType;

  /// The device key the server's device-ban check needs: the token
  /// fetch must carry x-device-id.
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
  final StreamController<RtcGiftEvent> _giftEvents =
      StreamController<RtcGiftEvent>.broadcast();

  @override
  RtcConnectionState get state => _state;

  @override
  bool get publishingMic => _publishing;

  @override
  ValueListenable<Map<String, double>> get speakingLevelsListenable =>
      _speakingLevels;

  ValueListenable<int> get mediaRevisionListenable => _mediaRevision;

  Stream<RtcGiftEvent> get giftEvents => _giftEvents.stream;

  /// Live video tracks in the room (local camera first, then remote
  /// cameras), rebuilt whenever a track is published, subscribed or
  /// removed. The room screen renders these with VideoTrackRenderer.
  final ValueNotifier<List<LiveKitVideoEntry>> _videoEntries =
      ValueNotifier<List<LiveKitVideoEntry>>(const <LiveKitVideoEntry>[]);

  ValueListenable<List<LiveKitVideoEntry>> get videoEntriesListenable =>
      _videoEntries;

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
      throw StateError('Voice session is required');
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
        throw StateError('Voice connection failed');
      }
      _serverUrl = serverUrl;
      await _connectRoom(token);
      _scheduleRenewal(credentials['expires_in']);
    } catch (_) {
      _state = RtcConnectionState.failed;
      unawaited(CrashReporter.reportProblem(
        type: 'voice_join_fail',
        route: '/room',
        roomId: _roomId,
      ));
      await _destroyRoom();
      rethrow;
    }
  }

  Future<void> _connectRoom(String token) async {
    final room = Room(
      roomOptions: const RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        // Background noise (Mr. Wrong, 2026-12-19): shor hatana,
        // goonj band, awaaz barabar aur typing ka shor — sab pakka
        // on, SDK ke bharose chhoda nahi. Phone par jo hissa chale
        // wahi lagega, baki chup chaap chhod diya jata hai.
        defaultAudioCaptureOptions: AudioCaptureOptions(
          noiseSuppression: true,
          echoCancellation: true,
          autoGainControl: true,
          voiceIsolation: true,
          typingNoiseDetection: true,
        ),
      ),
    );
    _room = room;
    _subscribeEvents(room);
    // The mic starts muted: the user unmutes from the seat/mic
    // button after joining.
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
      unawaited(CrashReporter.reportProblem(
        type: 'voice_break',
        route: '/room',
        roomId: _roomId,
      ));
      _notifyMediaChanged();
    });
    listener.on<ParticipantConnectedEvent>((_) {
      _refreshVideoEntries();
      _notifyMediaChanged();
    });
    listener.on<ParticipantDisconnectedEvent>((event) {
      final identity = event.participant.identity;
      final next = Map<String, double>.from(_speakingLevels.value)
        ..remove(identity);
      _speakingLevels.value = Map<String, double>.unmodifiable(next);
      _refreshVideoEntries();
      _notifyMediaChanged();
    });
    listener.on<TrackPublishedEvent>((_) => _refreshVideoEntries());
    listener.on<TrackUnpublishedEvent>((_) => _refreshVideoEntries());
    listener.on<TrackSubscribedEvent>((event) async {
      _refreshVideoEntries();
      // A track that arrives while remote audio is muted stays muted.
      if (_remoteAudioEnabled) return;
      if (event.track.kind != TrackType.AUDIO) return;
      try {
        await event.publication.unsubscribe();
      } catch (_) {}
    });
    listener.on<TrackUnsubscribedEvent>((_) => _refreshVideoEntries());
    listener.on<ActiveSpeakersChangedEvent>((event) {
      final next = <String, double>{};
      for (final speaker in event.speakers) {
        // apni DP par bhi sound rings — self skip nahi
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
            RtcGiftEvent(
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
  /// re-join keeps the error local instead of crashing the caller.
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
      apiBase.replace(path: '/api/livekit/token'),
    );
    request.headers.contentType = ContentType.json;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_authToken');
    final device = deviceKey.trim();
    if (device.isNotEmpty) request.headers.set('x-device-id', device);
    request.headers.set('x-app-id', BackendApi.appId);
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

  bool _micPublishRetryInProgress = false;

  @override
  Future<void> setMicPublished(bool enabled) async {
    if (_state != RtcConnectionState.joined || _room == null) {
      throw StateError('Voice is not connected');
    }
    try {
      await _room!.localParticipant?.setMicrophoneEnabled(enabled);
    } catch (_) {
      // Publish can fail when the joined token predates taking the
      // seat (listener-tier token cannot publish). Re-join once with
      // a fresh token and retry the publish before giving up
      // (2026-12-13 auto-mute fix). The guard stops retry loops:
      // refreshToken() itself may call back into setMicPublished.
      if (!enabled || _micPublishRetryInProgress) {
        if (enabled) {
          unawaited(CrashReporter.reportProblem(
            type: 'mic_fail',
            route: '/room',
            roomId: _roomId,
          ));
        }
        rethrow;
      }
      _micPublishRetryInProgress = true;
      try {
        await refreshToken();
        if (_state != RtcConnectionState.joined || _room == null) {
          throw StateError('Voice is not connected');
        }
        await _room!.localParticipant?.setMicrophoneEnabled(true);
      } catch (_) {
        unawaited(CrashReporter.reportProblem(
          type: 'mic_fail',
          route: '/room',
          roomId: _roomId,
        ));
        rethrow;
      } finally {
        _micPublishRetryInProgress = false;
      }
    }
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

  @override
  Future<void> setCameraPublished(bool enabled) async {
    final room = _room;
    if (_state != RtcConnectionState.joined || room == null) {
      throw StateError('Voice is not connected');
    }
    await room.localParticipant?.setCameraEnabled(enabled);
    _publishingCamera = enabled;
    _refreshVideoEntries();
    _notifyMediaChanged();
  }

  void _refreshVideoEntries() {
    if (_disposed) return;
    final room = _room;
    if (room == null) return;
    final entries = <LiveKitVideoEntry>[];
    final local = room.localParticipant;
    if (local != null) {
      for (final publication in local.videoTrackPublications) {
        final track = publication.track;
        if (track != null) {
          entries.add(
            LiveKitVideoEntry(identity: _userId, track: track, isLocal: true),
          );
        }
      }
    }
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (track != null) {
          entries.add(
            LiveKitVideoEntry(
              identity: participant.identity,
              track: track,
              isLocal: false,
            ),
          );
        }
      }
    }
    _videoEntries.value = List<LiveKitVideoEntry>.unmodifiable(entries);
  }

  Future<void> publishGiftEvent(Map<String, dynamic> event) async {
    final room = _room;
    if (_state != RtcConnectionState.joined || room == null) {
      throw StateError('Voice is not connected');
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
    if (_videoEntries.value.isNotEmpty) {
      _videoEntries.value = const <LiveKitVideoEntry>[];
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
    _videoEntries.dispose();
    _mediaRevision.dispose();
    unawaited(_giftEvents.close());
    _httpClient.close(force: true);
  }
}
