import 'package:flutter/services.dart';

class RoomPermissionBridge {
  const RoomPermissionBridge();

  static const MethodChannel _channel =
      MethodChannel('tinnistar/permissions');

  Future<bool> hasVoiceRoomPermissions() async {
    try {
      return await _channel.invokeMethod<bool>('hasVoiceRoom') ?? false;
    } on MissingPluginException {
      // Audit fix 2026-12-06 (§5.2 #10): fail CLOSED. A missing plugin
      // must never be read as "permission granted" — the room would
      // join voice with no mic permission at all.
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> requestVoiceRoomPermissions() async {
    try {
      return await _channel.invokeMethod<bool>('requestVoiceRoom') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
