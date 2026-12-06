import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Session-token storage (audit fix 2026-12-06, §5.1 #3): the login token
/// lives in the platform secure store (Android Keystore / iOS Keychain),
/// never as plaintext in SharedPreferences, where any rooted-device read
/// could steal the session.
///
/// Failures are logged and swallowed (never thrown): on a platform without
/// the secure-store plugin (tests, desktop) the session simply does not
/// persist across restarts — the app must never fall back to writing the
/// token in plaintext.
class SessionTokenStore {
  SessionTokenStore._();

  static const _storage = FlutterSecureStorage();
  static const String _key = 'tinnistar.session_token';

  static Future<String?> readToken() async {
    try {
      final value = await _storage.read(key: _key);
      final token = value?.trim() ?? '';
      return token.isEmpty ? null : token;
    } catch (error) {
      debugPrint('Tinni Star secure session read failed: $error');
      return null;
    }
  }

  static Future<bool> writeToken(String token) async {
    try {
      await _storage.write(key: _key, value: token.trim());
      return true;
    } catch (error) {
      debugPrint('Tinni Star secure session write failed: $error');
      return false;
    }
  }

  static Future<void> deleteToken() async {
    try {
      await _storage.delete(key: _key);
    } catch (error) {
      debugPrint('Tinni Star secure session delete failed: $error');
    }
  }
}
