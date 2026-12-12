// Phone display cache (2026-12-12): DP, naam aur settings phone par
// PERMANENT save rehte hain — app delete hone tak. No TTL, no expiry,
// no auto-clear, no eviction; logout par delete nahi, sirf access band.
// Coins/diamond/ID ka asal record server par hi hai — yahan kabhi nahi.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DisplayCache {
  DisplayCache([this.app = 'tinni']);

  /// Build constant hai — server/user se kabhi nahi aata.
  final String app;
  String? _scope;

  static const _forbidden = {
    'coins',
    'coin',
    'diamonds',
    'diamond',
    'balance',
    'wallet',
    'id',
    'uid',
    'userId',
    'user_id',
    'token',
    'accessToken',
    'refreshToken',
    'password',
    'seed',
    'secret',
    'session',
    'auth',
  };
  static const _profileFields = [
    'displayName',
    'dpUrl',
    'dpMediaKey',
    'frameRef',
    'bio',
  ];
  static const _accountSettings = [
    'theme',
    'language',
    'notifications',
    'display',
  ];
  static const _localPrefs = [
    'localVolume',
    'bannerSeen',
    'haptics',
    'reduceMotion',
  ];

  bool get isBound => _scope != null;

  /// Live session se scope banta hai; raw ID kabhi store nahi hota,
  /// key me sirf one-way hash hai.
  void bindSession(String liveUserKey) {
    final key = liveUserKey.trim();
    if (key.isEmpty) return;
    _scope = sha256
        .convert(utf8.encode('$app:$key'))
        .toString()
        .substring(0, 32);
  }

  /// Logout: data phone par rehta hai, access band ho jata hai.
  void unbindSession() => _scope = null;

  String get _s => _scope ?? (throw StateError('no live session bound'));
  String _key(String kind) => 'dc:v1:$app:$_s:$kind';

  Map<String, dynamic> _pick(Map? src, List<String> fields) => {
    for (final f in fields)
      if (src != null && src[f] != null && !_forbidden.contains(f))
        f: _strip(src[f]),
  };

  dynamic _strip(dynamic v) {
    if (v is Map) {
      return {
        for (final e in v.entries)
          if (!_forbidden.contains(e.key)) e.key: _strip(e.value),
      };
    }
    if (v is List) return v.map(_strip).toList();
    return v;
  }

  Future<Map<String, dynamic>?> read(String kind) async {
    if (!isBound) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(kind));
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null; // corrupt = miss; server fresh overwrite karega
    }
  }

  Future<void> _write(String kind, Map<String, dynamic> value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(kind), jsonEncode(_strip(value)));
  }

  /// Server fresh hamesha jeet-ta hai. updatedAt sirf jaankari hai —
  /// expiry kabhi nahi, purana cache bhi render hota hai.
  Future<Map<String, dynamic>> saveFromServer(
    Map<String, dynamic> payload, {
    String? etag,
    int? serverVersion,
  }) async {
    final settings = payload['settings'];
    final profile = <String, dynamic>{
      ..._pick(payload, _profileFields),
      'settings': _pick(
        settings is Map ? settings : null,
        _accountSettings,
      ),
      'etag': etag,
      'serverVersion': serverVersion,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };
    await _write('profile', profile);
    return profile;
  }

  Future<Map<String, dynamic>> saveLocalPrefs(
    Map<String, dynamic> prefs,
  ) async {
    final merged = <String, dynamic>{
      ...?await read('localPrefs'),
      ..._pick(prefs, _localPrefs),
    };
    await _write('localPrefs', merged);
    return merged;
  }

  /// App open: pehle cache turant render, peeche server fresh.
  /// Offline/304/fail par cache jaisa hai waisa — kabhi clear nahi.
  Future<void> openAndRevalidate({
    required void Function(Map<String, dynamic> profile, String source)
    render,
    required Future<({Map<String, dynamic>? payload, String? etag})>
    Function(String? etag)
    fetchFresh,
  }) async {
    final cached = await read('profile');
    if (cached != null) render(cached, 'cache');
    try {
      final fresh = await fetchFresh(cached?['etag'] as String?);
      if (fresh.payload == null) return; // 304: cache hi final
      final profile = await saveFromServer(fresh.payload!, etag: fresh.etag);
      render(profile, 'server');
    } catch (_) {
      // Offline: cached render hi final hai, kuch delete nahi hota.
    }
  }

  /// Media permanent + content-addressed dedupe. DP per-user scope me,
  /// gift media per-app. Ek baar download, phir kabhi dobara nahi.
  Future<File> ensureMedia({
    required String kind, // 'dp' | 'gift'
    required String contentHash,
    required String ext,
    required Future<List<int>> Function() download,
  }) async {
    final docs = await getApplicationDocumentsDirectory();
    final rel = kind == 'dp'
        ? 'display-cache/users/$_s/dp/$contentHash.$ext'
        : 'display-cache/gift-media/$app/$contentHash.$ext';
    final file = File('${docs.path}/$rel');
    if (await file.exists() && await file.length() > 0) return file;
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.part');
    await tmp.writeAsBytes(await download(), flush: true);
    return tmp.rename(file.path);
  }
  // NOTE: expire/evict/clearAll jaan-boojh kar NAHI hai.
}
