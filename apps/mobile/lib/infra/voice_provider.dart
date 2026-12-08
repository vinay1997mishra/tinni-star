import 'agora_rtc.dart';
import 'livekit_rtc.dart';
import 'realtime.dart';

/// Voice provider selection for Tinni Star (2026-12-08).
///
/// Agora is the default provider and stays the default: every existing
/// voice path keeps working exactly as before. LiveKit is added
/// side-by-side and only runs when [current] is switched to
/// [VoiceProvider.livekit] — for example from a remote-config flag in
/// a later change. Nothing here removes Agora or changes its behaviour.
enum VoiceProvider {
  /// Agora RTC (default, unchanged since launch).
  agora,

  /// Self-hosted LiveKit server (see [LiveKitRtcAdapter]).
  livekit,
}

class VoiceProviderConfig {
  VoiceProviderConfig._();

  /// The active voice provider. Defaults to Agora.
  static VoiceProvider current = VoiceProvider.agora;

  static bool get useLiveKit => current == VoiceProvider.livekit;

  /// Builds the adapter for the active provider. Callers (Party Room,
  /// Direct Call, Game Room) all go through here so the switch is in
  /// exactly one place.
  static RtcAdapter createAdapter({
    required Uri apiBase,
    required String channelType,
    required String deviceKey,
  }) {
    if (useLiveKit) {
      return LiveKitRtcAdapter(
        apiBase: apiBase,
        channelType: channelType,
        deviceKey: deviceKey,
      );
    }
    return AgoraRtcAdapter(
      apiBase: apiBase,
      channelType: channelType,
      deviceKey: deviceKey,
    );
  }
}
