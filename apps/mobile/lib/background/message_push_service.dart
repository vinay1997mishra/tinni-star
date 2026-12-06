import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/app_state.dart';

class MessagePushService {
  MessagePushService();

  static const MethodChannel _channel = MethodChannel('tinnistar/push');

  bool _syncing = false;
  String? _registeredUserId;
  String? _registeredToken;
  bool? _registeredEnabled;
  String? _lastError;

  /// Last push-registration failure (audit fix 2026-12-06, §5.3 #25):
  /// registration is attempted by default now, and a failure is
  /// surfaced here (and in the debug log) instead of failing silently.
  String? get lastError => _lastError;

  Future<void> sync(AppState state) async {
    if (_syncing) return;
    // Audit fix 2026-12-06 (§5.3 #25): push registration is attempted
    // by default — the old TINNISTAR_PUSH_CONFIGURED dart-define gate
    // (default off) is removed, so push no longer stays silently dead
    // in a normal build. A missing native bridge still fails soft
    // (see the catches below) and the error is surfaced via lastError.
    if (!state.isAuthenticated ||
        !state.backendConnected ||
        state.userId.trim().isEmpty) {
      if (!state.isAuthenticated) {
        _registeredUserId = null;
        _registeredToken = null;
        _registeredEnabled = null;
      }
      return;
    }

    _syncing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled =
          prefs.getBool('dvx.notifications.messages') ?? true;

      if (!enabled) {
        if (_registeredUserId != state.userId ||
            _registeredEnabled != false) {
          await state.backend.setMessagePushEnabled(
            userId: state.userId,
            enabled: false,
          );
          _registeredUserId = state.userId;
          _registeredEnabled = false;
        }
        return;
      }

      final granted =
          await _channel.invokeMethod<bool>('requestPermission') ?? false;
      if (!granted) {
        await state.backend.setMessagePushEnabled(
          userId: state.userId,
          enabled: false,
        );
        _registeredUserId = state.userId;
        _registeredEnabled = false;
        return;
      }

      final token =
          (await _channel.invokeMethod<String>('getToken'))?.trim() ?? '';
      if (token.isEmpty) {
        _lastError = 'push_token_empty';
        debugPrint('Tinni Star push registration failed: empty token');
        return;
      }

      if (_registeredUserId != state.userId ||
          _registeredToken != token ||
          _registeredEnabled != true) {
        final registered = await state.backend.registerPushDevice(
          userId: state.userId,
          token: token,
          enabled: true,
        );
        if (!registered) {
          _lastError = 'push_register_failed';
          debugPrint(
            'Tinni Star push registration failed: server rejected the device',
          );
          return;
        }
        await state.backend.setMessagePushEnabled(
          userId: state.userId,
          enabled: true,
        );
        _registeredUserId = state.userId;
        _registeredToken = token;
        _registeredEnabled = true;
      }
      _lastError = null;
    } on MissingPluginException catch (error) {
      // Non-Android/test environments intentionally have no native push
      // bridge — still surfaced (audit fix 2026-12-06, §5.3 #25) so a
      // silently dead push on a real device is diagnosable.
      _lastError = 'push_bridge_missing';
      debugPrint('Tinni Star push registration failed: $error');
    } on PlatformException catch (error) {
      _lastError = 'push_${error.code}';
      debugPrint('Tinni Star push registration failed: ${error.code}');
    } catch (error) {
      _lastError = 'push_failed';
      debugPrint('Tinni Star push registration failed: $error');
    } finally {
      _syncing = false;
    }
  }
}
