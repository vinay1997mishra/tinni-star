import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/hidden_url.dart';
import 'backend_http.dart';
import 'bundled_lucky_gifts.dart';

class BackendApi {
  const BackendApi();

  /// This build is one app only; every request carries it so a backend
  /// can never route this client's data into another app.
  static const String appId = 'tinni';

  static final RegExp _moneyPath = RegExp(
    r'(gifts/send|/bet|purchase|claim|red-envelope|lucky-pouch|'
    r'weekly-signin|daily-reward|withdraw|exchange|convert|transfer|'
    r'family/wallet/send|play/verify|lucky-game/[^/]+/join|cashout|'
    r'lucky777/spin|megawheel/spin|dragontiger/deal)',
  );

  static bool isMoneyPath(String path) => _moneyPath.hasMatch(path);

  /// Money POSTs always carry an idempotency key: an existing caller
  /// key is kept (same action retry = same key), otherwise one is
  /// generated for this attempt. Non-money requests are untouched.
  static Map<String, dynamic>? withIdempotency(
    String method,
    String path,
    Map<String, dynamic>? body, {
    String? idempotencyKey,
  }) {
    if (method != 'POST' || !isMoneyPath(path)) return body;
    if (body != null && body['idempotency_key'] != null) return body;
    return <String, dynamic>{
      ...?body,
      'idempotency_key': idempotencyKey ?? _idempotencyKey(),
    };
  }

  /// Idempotency key (Wallet audit H1, 2026-11-22): one key per money
  /// attempt, so a retried transfer / gift send returns the original
  /// result instead of moving the money twice. Generated per call;
  /// callers that add their own retry must pass the SAME key again.
  static String _idempotencyKey() =>
      '${DateTime.now().millisecondsSinceEpoch}-'
      '${math.Random().nextInt(1 << 32)}-${math.Random().nextInt(1 << 32)}';

  static String? sessionToken;
  static String? deviceKey;

  /// Signed-in user id (AppState set karta hai). Games wale legacy
  /// route X-User-Id mangte hain; bina iske Aviator/Greedy round
  /// 401 par atka rehta tha (Connecting...). Bearer token saath
  /// jaata hi hai, server valid token par id token se hi leta hai.
  static String? userId;

  /// Fired whenever the transport proves the server reachable (true) or
  /// unreachable (false). AppState subscribes so `backendConnected`
  /// flips the moment the network drops mid-session, instead of only
  /// at login/sign-out. Only called when the value actually changes is
  /// the subscriber's job; this just reports what _json observed.
  static void Function(bool connected)? onConnectivityChanged;

  /// Fired when the server rejects the saved session as an old
  /// session (401 session_relogin_required): the user must sign
  /// in again with Google. AppState clears the session and
  /// routes to the Google login screen with a clear message.
  static void Function()? onReloginRequired;

  /// Ghost2 app-problem hook (2026-12-19): slow request / gift rukna
  /// yahan se CrashReporter ko jata hai. Report wale route khud isme
  /// nahi aate, warna report ki report banti rahegi.
  static void Function({
    required String type,
    required String route,
    int? durationMs,
    String? errorCode,
    String? giftId,
    String? roomId,
  })? onProblem;

  static String problemRoute(String path) {
    final clean = path.split('?').first;
    return clean.split('/').map((part) {
      return part.length > 24 ? ':id' : part;
    }).join('/');
  }

  static bool isReloginBody(Map<String, dynamic> body) =>
      body['error']?.toString() == 'session_relogin_required' ||
      body['relogin_required'] == true;

  /// Last transport/API failure seen by [_json] (audit fix 2026-12-06,
  /// §5.1 #6): `_json` still returns null on failure so the 208 call
  /// sites keep working, but the reason is no longer silent — callers
  /// that need to tell the user can read this (or check the debug log).
  /// Null after a successful call. Values: 'timeout', 'offline',
  /// 'bad_response', 'http_<status>', 'error:<server error code>'.
  static String? lastError;

  /// One shared client for every request (full-app audit 2026-11-20):
  /// a fresh HttpClient + TLS handshake per call churned a connection
  /// on every 4s/5s/8s poll. Created lazily so tests that never hit
  /// the network never open one.
  static HttpClient? _sharedClient;
  static HttpClient get _client {
    final existing = _sharedClient;
    if (existing != null) return existing;
    final shared = HttpClient();
    try {
      // 100 gift / 30 sec (2026-12-18): default 6 connection par
      // lagatar combo queue me atak jata tha; 32 parallel rakho.
      shared.maxConnectionsPerHost = 32;
      shared.idleTimeout = const Duration(seconds: 30);
    } catch (_) {
      // Test fakes may not implement the setters.
    }
    return _sharedClient = shared;
  }

  // The backend address is stored in fragments (see hidden_url.dart)
  // so it never appears as a readable URL anywhere in the app. It is
  // assembled and decoded only at runtime. A build-time
  // --dart-define TINNISTAR_API_ORIGIN overrides it.
  static const String _envOrigin = String.fromEnvironment(
    'TINNISTAR_API_ORIGIN',
    defaultValue: '',
  );

  static String get origin => _envOrigin.isNotEmpty
      ? _envOrigin
      : decodeHidden(kHiddenApiOriginFragments);

  bool get configured => origin.trim().isNotEmpty;

  Map<String, String> get fileHeaders {
    final bearer = sessionToken;
    final headers = <String, String>{};
    if (bearer != null && bearer.trim().isNotEmpty) {
      headers[HttpHeaders.authorizationHeader] = 'Bearer ${bearer.trim()}';
    }
    final device = deviceKey?.trim() ?? '';
    if (device.isNotEmpty) headers['x-device-id'] = device;
    final uid = userId?.trim() ?? '';
    if (uid.isNotEmpty) headers['x-user-id'] = uid;
    headers['x-app-id'] = appId;
    return headers;
  }

  Future<Map<String, dynamic>?> _json(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? authToken,
    bool returnErrorBody = false,
    String? idempotencyKey,
    Duration? timeout,
  }) async {
    final startedAt = DateTime.now();
    final result = await _jsonOnce(
      method,
      path,
      body: body,
      authToken: authToken,
      returnErrorBody: returnErrorBody,
      idempotencyKey: idempotencyKey,
      timeout: timeout,
    );
    final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
    if (elapsed >= 3000 &&
        !path.startsWith('/api/ghost2/') &&
        !path.startsWith('/api/crash-report')) {
      onProblem?.call(
        type: 'slow_request',
        route: problemRoute(path),
        durationMs: elapsed,
        errorCode: result == null ? (lastError ?? '') : '',
      );
    }
    return result;
  }

  Future<Map<String, dynamic>?> _jsonOnce(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? authToken,
    bool returnErrorBody = false,
    String? idempotencyKey,
    Duration? timeout,
  }) async {
    // Callers on the room-entry path pass a tighter bound so a
    // stalled request fails fast instead of holding the room open
    // wait for the full shared timeout (2026-12-14).
    final effectiveTimeout = timeout ?? backendRequestTimeout;
    body = withIdempotency(method, path, body, idempotencyKey: idempotencyKey);
    if (!configured) return null;
    // Transport failures return null instead of throwing (full-app
    // audit 2026-11-20): every poller and action handler calls _json,
    // and a SocketException mid-session used to escape as an unhandled
    // async error every tick. Callers already treat null as "no data /
    // not ok", so this is the single-point fix. A received HTTP
    // response (any status) proves the server is reachable.
    //
    // Audit fix 2026-12-06 (§5.1 #4, #6): every network wait now has
    // the shared 15s timeout (a hung server can no longer hang a
    // request forever), and every failure records [lastError] and a
    // debugPrint instead of failing silently.
    final client = _client;
    try {
      final uri = Uri.parse('$origin$path');
      final request = switch (method) {
        'GET' => await client.getUrl(uri).timeout(effectiveTimeout),
        'POST' => await client.postUrl(uri).timeout(effectiveTimeout),
        'PUT' => await client.putUrl(uri).timeout(effectiveTimeout),
        _ => await client.openUrl(method, uri).timeout(effectiveTimeout),
      };
      // Never follow redirects (2026-12-10): an unmatched /api/* used to
      // 302 to the /login HTML page, and HttpClient followed it, so _json
      // threw `FormatException: Unexpected character <!doctype html>` on
      // a JSON decode. With redirects off, a 302 surfaces as http_302
      // and callers treat it as "no data" instead of crashing. Guarded:
      // test fakes of HttpClientRequest may not implement the setter.
      try {
        request.followRedirects = false;
      } catch (_) {
        // Real HttpClient always supports this; fakes may not.
      }
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set('x-app-id', appId);
      final device = deviceKey?.trim() ?? '';
      if (device.isNotEmpty) request.headers.set('x-device-id', device);
      final uid = userId?.trim() ?? '';
      if (uid.isNotEmpty) request.headers.set('x-user-id', uid);
      final bearer = authToken ?? sessionToken;
      if (bearer != null && bearer.trim().isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${bearer.trim()}',
        );
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(effectiveTimeout);
      onConnectivityChanged?.call(true);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(effectiveTimeout);
      if (text.trim().isEmpty) {
        if (response.statusCode >= 200 && response.statusCode < 300) {
          lastError = null;
          return <String, dynamic>{'ok': true};
        }
        lastError = 'http_${response.statusCode}';
        debugPrint('Tinni Star API $method $path failed: $lastError');
        return null;
      }
      final value = jsonDecode(text);
      if (value is! Map<String, dynamic>) {
        lastError = 'bad_response';
        debugPrint(
          'Tinni Star API $method $path failed: non-JSON-object response',
        );
        return null;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final serverError = value['error']?.toString().trim() ?? '';
        lastError = serverError.isNotEmpty
            ? 'error:$serverError'
            : 'http_${response.statusCode}';
        debugPrint('Tinni Star API $method $path failed: $lastError');
        if (isReloginBody(value)) onReloginRequired?.call();
        return returnErrorBody ? value : null;
      }
      lastError = null;
      return value;
    } on TimeoutException {
      onConnectivityChanged?.call(false);
      lastError = 'timeout';
      debugPrint(
        'Tinni Star API $method $path timed out after '
        '${effectiveTimeout.inSeconds}s',
      );
      return null;
    } on SocketException catch (error) {
      onConnectivityChanged?.call(false);
      lastError = 'offline';
      debugPrint('Tinni Star API $method $path failed: $error');
      return null;
    } on HttpException catch (error) {
      onConnectivityChanged?.call(false);
      lastError = 'offline';
      debugPrint('Tinni Star API $method $path failed: $error');
      return null;
    } on HandshakeException catch (error) {
      onConnectivityChanged?.call(false);
      lastError = 'offline';
      debugPrint('Tinni Star API $method $path failed: $error');
      return null;
    } on FormatException catch (error) {
      lastError = 'bad_response';
      debugPrint('Tinni Star API $method $path failed: $error');
      return null;
    }
  }

  /// True when [key] is a private user-info file key
  /// (users/<userId>/<id-number|dp|sms|misc>/<file>) — it lives in the
  /// private bucket and must never be fetched from /api/files.
  static bool isPrivateUserFileKey(String key) => RegExp(
    r'^users/[^/]+/(id-number|dp|sms|misc)/[^/]+$',
  ).hasMatch(key.trim());

  /// URL for any file key. Private user-info keys (a DP in the private
  /// bucket, an ID document, ...) go through the authenticated
  /// /api/user-files route; everything else keeps using /api/files.
  /// All avatar displays call this one method, so a DP that moved to
  /// the private bucket keeps showing everywhere without touching the
  /// 29 display sites.
  String fileUrl(String key) => isPrivateUserFileKey(key)
      ? userFileUrl(key)
      : '$origin/api/files?key=${Uri.encodeQueryComponent(key)}';

  /// Public asset bucket base for THIS app (GCloud, 2026-12-13):
  /// catalog art lives here under this app's own prefix, never
  /// another app's.
  static String get assetBase => decodeHidden(kHiddenAssetBaseFragments);

  /// Small tile thumbnail for a gift image (2026-12-14): the catalog
  /// art is a ~2MB PNG served through the backend file route, so a
  /// first gift-box open stayed blank for about a minute. Tiles load
  /// the 256px WebP thumb (~30KB) from this app's own prefix in the
  /// public media bucket instead (the first thumb build pointed at
  /// the bucket root, where this app's thumbs do not live, and sent
  /// the session header the bucket rejects with 401 — both made
  /// every tile blank); callers fall back to the full-size fileUrl
  /// when no thumb exists (new uploads).
  String giftThumbUrl(String assetKey) {
    final key = assetKey.trim();
    final lower = key.toLowerCase();
    final isImage = lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp');
    if (!key.startsWith('gifts/') || key.startsWith('gifts/thumb/') || !isImage) {
      return fileUrl(key);
    }
    final dot = key.lastIndexOf('.');
    return '$assetBase/gifts/thumb/${key.substring(6, dot)}.webp';
  }

  /// URL of a private user-ID file (bucket "tinnistar-id-info"). The
  /// file is served ONLY through the Worker with the user's session —
  /// there is no public R2 URL for it. [key] must be the user's own
  /// user-info key (users/<userId>/<id-number|dp|sms|misc>/<file>).
  String userFileUrl(String key) =>
      '$origin/api/user-files?key=${Uri.encodeQueryComponent(key)}';

  /// Uploads one user-info file (ID number document, ID DP, SMS file,
  /// or anything else) to the PRIVATE bucket. Mirrors [uploadImage]
  /// but targets /api/user-files; the Worker only accepts the caller's
  /// own users/<userId>/<category>/<file> keys. Returns the stored key
  /// or null on failure.
  Future<String?> uploadUserFile({
    required String key,
    required Uint8List bytes,
    required String contentType,
  }) async {
    final maxBytes = contentType == 'video/mp4'
        ? 20 * 1024 * 1024
        : 5 * 1024 * 1024;
    if (!configured ||
        sessionToken == null ||
        bytes.isEmpty ||
        bytes.length > maxBytes)
      return null;
    final client = _client;
    try {
      final request = await client.putUrl(Uri.parse('$origin/api/user-files'));
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${sessionToken!.trim()}',
      );
      final device = deviceKey?.trim() ?? '';
      if (device.isNotEmpty) request.headers.set('x-device-id', device);
      request.headers.set('x-app-id', appId);
      request.headers.set('x-file-key', key);
      request.headers.contentType = ContentType.parse(contentType);
      request.add(bytes);
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final value = jsonDecode(text);
      return value is Map<String, dynamic> ? value['key']?.toString() : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> uploadImage({
    required String key,
    required Uint8List bytes,
    required String contentType,
  }) async {
    final maxBytes = contentType == 'video/mp4'
        ? 20 * 1024 * 1024
        : 5 * 1024 * 1024;
    if (!configured ||
        sessionToken == null ||
        bytes.isEmpty ||
        bytes.length > maxBytes)
      return null;
    final client = _client;
    try {
      final request = await client.putUrl(Uri.parse('$origin/api/files'));
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${sessionToken!.trim()}',
      );
      final device = deviceKey?.trim() ?? '';
      if (device.isNotEmpty) request.headers.set('x-device-id', device);
      request.headers.set('x-app-id', appId);
      request.headers.set('x-file-key', key);
      request.headers.contentType = ContentType.parse(contentType);
      request.add(bytes);
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final value = jsonDecode(text);
      return value is Map<String, dynamic> ? value['key']?.toString() : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> saveUserProfile({
    required String userId,
    required String displayName,
    required String dateOfBirth,
    String countryCode = '',
    String countryName = '',
    String flagEmoji = '',
    String gender = '',
    String bio = '',
    String language = '',
  }) => _json(
    'POST',
    '/api/users/profile',
    body: <String, dynamic>{
      'user_id': userId,
      'display_name': displayName,
      'date_of_birth': dateOfBirth,
      if (countryCode.trim().isNotEmpty) 'country_code': countryCode.trim(),
      if (countryName.trim().isNotEmpty) 'country_name': countryName.trim(),
      if (flagEmoji.trim().isNotEmpty) 'flag_emoji': flagEmoji.trim(),
      if (gender.trim().isNotEmpty) 'gender': gender.trim(),
      'bio': bio.trim(),
      if (language.trim().isNotEmpty) 'language': language.trim(),
    },
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> setUserLanguage({
    required String userId,
    required String language,
  }) => _json(
    'POST',
    '/api/users/language',
    body: <String, dynamic>{'user_id': userId, 'language': language},
    returnErrorBody: true,
  );

  Future<bool> setUserAvatar({
    required String userId,
    required String avatarKey,
  }) async {
    final value = await _json(
      'POST',
      '/api/users/avatar',
      body: {'user_id': userId, 'avatar_key': avatarKey},
    );
    return value?['ok'] == true;
  }

  Future<bool> setRoomAvatar({
    required String roomId,
    required String userId,
    required String avatarKey,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/avatar',
      body: {'user_id': userId, 'avatar_key': avatarKey},
    );
    return value?['ok'] == true;
  }

  Future<Map<String, dynamic>?> health() => _json('GET', '/healthz/');

  /// Mints a signed H5 page URL (random one-time path, 30s expiry, tied
  /// to the logged-in user). The app calls this right before loading an
  /// H5 page in the WebView — the page link is never hardcoded and only
  /// the app knows it. Returns the signed URL, or null on failure.
  Future<String?> signH5Page({required String key}) async {
    final value = await _json(
      'GET',
      '/api/h5-sign?key=${Uri.encodeQueryComponent(key)}',
    );
    final url = value?['url']?.toString().trim() ?? '';
    return url.isEmpty ? null : url;
  }

  /// Deletes the signed-in account (audit fix 2026-12-06): DELETE
  /// /api/account/delete with the session Bearer token. The decoded body
  /// is returned on any HTTP status (returnErrorBody), so the caller can
  /// tell a 404 / unknown-account apart from a network failure (null).
  /// NOTE: the Worker must implement POST/DELETE /api/account/delete;
  /// until it does, the Legal Policy screen shows the contact-support
  /// fallback instead of claiming the account was deleted.
  Future<Map<String, dynamic>?> deleteAccount() =>
      _json('DELETE', '/api/account/delete', returnErrorBody: true);

  Future<Map<String, dynamic>?> googleAuthConfig() =>
      _json('GET', '/api/auth/config');

  Future<Map<String, dynamic>?> userProfile({
    required String userId,
    bool recordVisit = true,
  }) => _json(
    'GET',
    '/api/users/${Uri.encodeComponent(userId)}${recordVisit ? '' : '?record_visit=0'}',
    returnErrorBody: true,
  );

  Future<List<Map<String, dynamic>>> profileVisitors({
    required String userId,
  }) async {
    final summary = await profileVisitorsSummary(userId: userId);
    return summary['visitors'] as List<Map<String, dynamic>>;
  }

  /// Visitors list (last 50) plus the ever-increasing total visits counter
  /// (Mr. Wrong, 2026-12-05): the tile count keeps growing forever.
  Future<Map<String, dynamic>> profileVisitorsSummary({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/users/${Uri.encodeComponent(userId)}/visitors',
    );
    final rows = value?['visitors'];
    final visitors = rows is List
        ? rows
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList()
        : const <Map<String, dynamic>>[];
    final total = value?['total'] is num ? (value!['total'] as num).toInt() : 0;
    return <String, dynamic>{'visitors': visitors, 'total': total};
  }

  Future<List<Map<String, dynamic>>> vipSupportTickets({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/vip/${Uri.encodeComponent(userId)}/support-tickets',
    );
    final rows = value?['tickets'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<String?> createVipSupportTicket({
    required String userId,
    required String subject,
    required String message,
  }) async {
    final value = await _json(
      'POST',
      '/api/vip/${Uri.encodeComponent(userId)}/support-tickets',
      body: {'subject': subject, 'message': message},
    );
    return value?['ticket_id']?.toString();
  }

  Future<Map<String, dynamic>?> vipSupportTicket({
    required String userId,
    required String ticketId,
  }) => _json(
    'GET',
    '/api/vip/${Uri.encodeComponent(userId)}/support-tickets/${Uri.encodeComponent(ticketId)}',
  );

  Future<bool> replyVipSupportTicket({
    required String userId,
    required String ticketId,
    required String message,
  }) async {
    final value = await _json(
      'POST',
      '/api/vip/${Uri.encodeComponent(userId)}/support-tickets/${Uri.encodeComponent(ticketId)}/reply',
      body: {'message': message},
    );
    return value?['ok'] == true;
  }

  Future<Map<String, dynamic>?> refreshSession({required String token}) =>
      _json(
        'POST',
        '/api/session/refresh',
        authToken: token,
        body: const <String, dynamic>{},
        returnErrorBody: true,
        timeout: const Duration(seconds: 8),
      );

  // Permanent Google login fix (2026-12-07): a Google account with no
  // Tinni Star account yet is answered by the server with
  // profile_required (HTTP 428). The profile collected on the login
  // screen is posted together with the token so the server can create
  // the account and return a session in one call.
  Future<Map<String, dynamic>?> startGoogleSession({
    required String idToken,
    Map<String, dynamic>? profile,
  }) =>
      _json(
        'POST',
        '/api/session/google',
        body: <String, dynamic>{
          'id_token': idToken,
          if (profile != null) 'profile': profile,
        },
        returnErrorBody: true,
      );

  Future<Map<String, dynamic>?> bindGoogleIdentity({required String idToken}) =>
      _json(
        'POST',
        '/api/account/bind-google',
        body: <String, dynamic>{'id_token': idToken},
        returnErrorBody: true,
      );

  Future<Map<String, dynamic>?> roomLuckyPouch({required String roomId}) =>
      _json('GET', '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-pouch');

  Future<Map<String, dynamic>?> createRoomLuckyPouch({
    required String roomId,
    required String userId,
    required int totalCoins,
    required int slots,
    required String requestId,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-pouch',
    body: {
      'user_id': userId,
      'total_coins': totalCoins,
      'slots': slots,
      'request_id': requestId,
    },
  );

  Future<Map<String, dynamic>?> claimRoomLuckyPouch({
    required String roomId,
    required String userId,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-pouch/claim',
    body: {'user_id': userId},
  );

  // Room BGM broadcast (Tinni Star, 2026-12-04). The Worker only shares the
  // "now playing" metadata; songs stay LOCAL on each phone (never
  // uploaded, never in R2). Broadcast a song (seat users only), get
  // the room's now-playing state, stop the broadcast.
  Future<Map<String, dynamic>?> getRoomBgm({required String roomId}) =>
      _json('GET', '/api/rooms/${Uri.encodeComponent(roomId)}/bgm');

  Future<Map<String, dynamic>?> broadcastRoomBgm({
    required String roomId,
    required String songTitle,
    required String singer,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/bgm',
    body: <String, dynamic>{'song_title': songTitle, 'singer': singer},
  );

  Future<Map<String, dynamic>?> stopRoomBgm({required String roomId}) =>
      _json('POST', '/api/rooms/${Uri.encodeComponent(roomId)}/bgm/stop');

  // Lucky Number MULTIPLAYER game (Tinni Star design, 2026-12-04).
  // Create (owner/admin), get current game, join a seat, cancel,
  // start (wallet re-check + cut coins), draw your number.
  Future<Map<String, dynamic>?> createLuckyGame({
    required String roomId,
    required int price,
    required String range,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-game',
    body: <String, dynamic>{'price': price, 'range': range},
  );

  Future<Map<String, dynamic>?> getLuckyGame({required String roomId}) =>
      _json('GET', '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-game');

  Future<Map<String, dynamic>?> joinLuckyGame({
    required String roomId,
    required String gameId,
    required int seatIndex,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-game/${Uri.encodeComponent(gameId)}/join',
    body: <String, dynamic>{'seat_index': seatIndex},
  );

  Future<Map<String, dynamic>?> cancelLuckyGame({
    required String roomId,
    required String gameId,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-game/${Uri.encodeComponent(gameId)}/cancel',
  );

  Future<Map<String, dynamic>?> startLuckyGame({
    required String roomId,
    required String gameId,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-game/${Uri.encodeComponent(gameId)}/start',
  );

  Future<Map<String, dynamic>?> drawLuckyGame({
    required String roomId,
    required String gameId,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-game/${Uri.encodeComponent(gameId)}/draw',
  );

  Future<Map<String, dynamic>?> drawRoomLuckyNumber({
    required String roomId,
    int price = 0,
    String range = '10-99',
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/lucky-number',
    body: <String, dynamic>{'price': price, 'range': range},
  );

  Future<List<Map<String, dynamic>>> activeBanners() async {
    final value = await _json('GET', '/api/banners');
    final rows = value?['banners'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>?> roomThemes({required String roomId}) =>
      _json('GET', '/api/rooms/${Uri.encodeComponent(roomId)}/themes');

  Future<Map<String, dynamic>?> createRoomTheme({
    required String roomId,
    required String name,
    required String assetKey,
    bool policyConfirmed = true,
    int durationDays = 7,
    bool permanent = false,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/themes',
    returnErrorBody: true,
    body: <String, dynamic>{
      'name': name,
      'asset_key': assetKey,
      'policy_confirmed': policyConfirmed,
      'duration_days': durationDays,
      'permanent': permanent,
    },
  );

  Future<Map<String, dynamic>?> roomSettings({required String roomId}) =>
      _json('GET', '/api/rooms/${Uri.encodeComponent(roomId)}/settings');

  Future<Map<String, dynamic>?> roomControls({required String roomId}) =>
      _json('GET', '/api/rooms/${Uri.encodeComponent(roomId)}/controls');

  Future<Map<String, dynamic>?> setRoomControl({
    required String roomId,
    required String userId,
    required String action,
    int? seatIndex,
    String? targetUserId,
    bool? enabled,
    bool? locked,
    bool? muted,
    bool? banned,
    bool? accepted,
    String? micMode,
    int? vipOnly,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/controls',
    returnErrorBody: true,
    body: <String, dynamic>{
      'user_id': userId,
      'action': action,
      if (seatIndex != null) 'seat_index': seatIndex,
      if (targetUserId != null) 'target_user_id': targetUserId,
      if (enabled != null) 'enabled': enabled,
      if (locked != null) 'locked': locked,
      if (muted != null) 'muted': muted,
      if (banned != null) 'banned': banned,
      if (accepted != null) 'accepted': accepted,
      if (micMode != null) 'mic_mode': micMode,
      if (vipOnly != null) 'vip_only': vipOnly,
    },
  );

  Future<Map<String, dynamic>?> requestRoomSeat({
    required String roomId,
    required String userId,
    required int seatIndex,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/seat-request',
    returnErrorBody: true,
    body: <String, dynamic>{'user_id': userId, 'seat_index': seatIndex},
  );

  Future<Map<String, dynamic>?> resolveRoomSeatRequest({
    required String roomId,
    required String userId,
    required String targetUserId,
    required bool approved,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/seat-request/resolve',
    returnErrorBody: true,
    body: <String, dynamic>{
      'user_id': userId,
      'target_user_id': targetUserId,
      'approved': approved,
    },
  );

  Future<Map<String, dynamic>?> saveRoomSettingsResult({
    required String roomId,
    required String userId,
    required String name,
    required int seatCount,
    required bool locked,
    required String announcement,
    String themeId = 'dark',
    bool groupPkEnabled = false,
    String welcomeImageKey = '',
    String partyMode = 'Friends-making Party',
    String roomMode = 'voice',
    String seatThemeId = 'royal-gold',
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/settings',
    returnErrorBody: true,
    body: <String, dynamic>{
      'user_id': userId,
      'name': name,
      'seat_count': seatCount,
      'locked': locked,
      'announcement': announcement,
      'theme_id': themeId,
      'group_pk_enabled': groupPkEnabled,
      'welcome_image_key': welcomeImageKey,
      'party_mode': partyMode,
      'room_mode': roomMode,
      'seat_theme_id': seatThemeId,
    },
  );

  Future<bool> saveRoomSettings({
    required String roomId,
    required String userId,
    required String name,
    required int seatCount,
    required bool locked,
    required String announcement,
    String themeId = 'dark',
    bool groupPkEnabled = false,
    String welcomeImageKey = '',
    String partyMode = 'Friends-making Party',
    String roomMode = 'voice',
    String seatThemeId = 'royal-gold',
  }) async {
    final value = await saveRoomSettingsResult(
      roomId: roomId,
      userId: userId,
      name: name,
      seatCount: seatCount,
      locked: locked,
      announcement: announcement,
      themeId: themeId,
      groupPkEnabled: groupPkEnabled,
      welcomeImageKey: welcomeImageKey,
      partyMode: partyMode,
      roomMode: roomMode,
      seatThemeId: seatThemeId,
    );
    return value?['ok'] == true;
  }

  Future<bool> legalConsentAccepted({required String version}) async {
    final value = await _json(
      'GET',
      '/api/legal/consent?version=${Uri.encodeQueryComponent(version)}',
      // Room entry waits on this: bound it tight (2026-12-14).
      timeout: const Duration(seconds: 4),
    );
    return value?['accepted'] == true;
  }

  Future<bool> acceptLegalConsent({required String version}) async {
    final value = await _json(
      'POST',
      '/api/legal/consent',
      body: {'version': version},
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>?> listRooms() async {
    // Bounded (2026-12-14): a stalled list must fail fast and keep
    // the cached rooms, never hold room entry for the full 15s.
    final value = await _json(
      'GET',
      '/api/rooms',
      timeout: const Duration(seconds: 8),
    );
    // A failed request or malformed response is not an empty room list.
    // Return null so AppState can retain the last known rooms instead of
    // clearing Mine while the API is temporarily unavailable.
    if (value?['ok'] != true) return null;
    final rows = value?['rooms'];
    if (rows is! List) return null;
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Map<String, dynamic>?> createRoomResult({
    required String ownerUserId,
    required String ownerName,
    required String name,
    required int seatCount,
    String partyMode = 'Friends-making Party',
    String roomMode = 'voice',
    int vipOnly = 0,
  }) => _json(
    'POST',
    '/api/rooms',
    returnErrorBody: true,
    body: <String, dynamic>{
      'owner_user_id': ownerUserId,
      'owner_name': ownerName,
      'name': name,
      'seat_count': seatCount,
      'party_mode': partyMode,
      'room_mode': roomMode,
      'vip_only': vipOnly,
    },
  );

  Future<String?> createRoom({
    required String ownerUserId,
    required String ownerName,
    required String name,
    required int seatCount,
    String partyMode = 'Friends-making Party',
    String roomMode = 'voice',
  }) async {
    final value = await createRoomResult(
      ownerUserId: ownerUserId,
      ownerName: ownerName,
      name: name,
      seatCount: seatCount,
      partyMode: partyMode,
      roomMode: roomMode,
    );
    return value?['room_id']?.toString();
  }

  Future<Map<String, dynamic>?> joinRoomResult({
    required String roomId,
    required String userId,
    required String displayName,
    String? password,
  }) => _json(
    'POST',
    '/api/rooms/$roomId/join',
    returnErrorBody: true,
    // Room entry waits on the join: bound it (2026-12-14) so a
    // stalled join retries instead of hanging the room shell.
    timeout: const Duration(seconds: 6),
    body: <String, dynamic>{
      'user_id': userId,
      'display_name': displayName,
      if (password != null) 'password': password,
    },
  );

  Future<bool> joinRoom({
    required String roomId,
    required String userId,
    required String displayName,
    String? password,
  }) async {
    final value = await joinRoomResult(
      roomId: roomId,
      userId: userId,
      displayName: displayName,
      password: password,
    );
    return value?['ok'] == true;
  }

  Future<Map<String, dynamic>?> setSeatResult({
    required String roomId,
    required String userId,
    required int? seatIndex,
    required bool micMuted,
  }) => _json(
    'POST',
    '/api/rooms/$roomId/seat',
    returnErrorBody: true,
    body: <String, dynamic>{
      'user_id': userId,
      'seat_index': seatIndex,
      'mic_muted': micMuted,
    },
  );

  Future<bool> setSeat({
    required String roomId,
    required String userId,
    required int? seatIndex,
    required bool micMuted,
  }) async {
    final value = await setSeatResult(
      roomId: roomId,
      userId: userId,
      seatIndex: seatIndex,
      micMuted: micMuted,
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> globalRanking({
    required String kind,
    required String period,
  }) async {
    final value = await _json(
      'GET',
      '/api/rankings?kind=${Uri.encodeQueryComponent(kind)}'
          '&period=${Uri.encodeQueryComponent(period)}',
    );
    final rows = value?['ranking'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>?> roomGiftRanking({
    required String roomId,
    String? period,
  }) => _json(
    'GET',
    '/api/rooms/${Uri.encodeComponent(roomId)}/gift-ranking'
        '${period == null ? '' : '?period=${Uri.encodeQueryComponent(period)}'}',
  );

  Future<Map<String, dynamic>?> roomRocketRewardStatus({
    required String roomId,
    required int rocketLevel,
  }) => _json(
    'GET',
    '/api/rooms/${Uri.encodeComponent(roomId)}/rocket-reward?level=$rocketLevel',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> claimRoomRocketReward({
    required String roomId,
    required int rocketLevel,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/rocket-reward/claim',
    body: <String, dynamic>{'rocket_level': rocketLevel},
    returnErrorBody: true,
  );

  /// Room messages + the clear timestamps, so the room can notice a
  /// fresh owner/admin clear and wipe its local cache too (Mr. Wrong,
  /// 2026-12-05). Returns {messages, owner_cleared_at, admin_cleared_at}.
  Future<Map<String, dynamic>> roomMessagesState({
    required String roomId,
  }) async {
    final value = await _json(
      'GET',
      '/api/rooms/${Uri.encodeComponent(roomId)}/messages',
    );
    final rows = value?['messages'];
    return <String, dynamic>{
      'messages': rows is List
          ? rows
                .whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList()
          : const <Map<String, dynamic>>[],
      'owner_cleared_at':
          int.tryParse(value?['owner_cleared_at']?.toString() ?? '') ?? 0,
      'admin_cleared_at':
          int.tryParse(value?['admin_cleared_at']?.toString() ?? '') ?? 0,
    };
  }

  Future<List<Map<String, dynamic>>> roomMessages({
    required String roomId,
  }) async {
    final state = await roomMessagesState(roomId: roomId);
    final rows = state['messages'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<bool> clearRoomChat({
    required String roomId,
    required String userId,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/messages/clear',
      body: <String, dynamic>{'user_id': userId},
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> roomGiftEvents({
    required String roomId,
    required int after,
    String afterId = '',
    String eventId = '',
  }) async {
    final eventQuery = eventId.isEmpty
        ? ''
        : '&event_id=${Uri.encodeQueryComponent(eventId)}';
    final value = await _json(
      'GET',
      '/api/rooms/${Uri.encodeComponent(roomId)}/gift-events?after=$after&after_id=${Uri.encodeQueryComponent(afterId)}$eventQuery',
      returnErrorBody: true,
    );
    final rows = value?['events'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<bool> leaveRoom({
    required String roomId,
    required String userId,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/leave',
      body: {'user_id': userId},
    );
    return value?['ok'] == true;
  }

  Future<bool> setRoomAdmin({
    required String roomId,
    required String actorUserId,
    required String targetUserId,
    required bool admin,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/members',
      body: {
        'user_id': actorUserId,
        'target_user_id': targetUserId,
        'action': admin ? 'set_admin' : 'remove_admin',
      },
    );
    return value?['ok'] == true;
  }

  Future<bool> removeRoomMember({
    required String roomId,
    required String actorUserId,
    required String targetUserId,
    bool ban = false,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/members',
      body: {
        'user_id': actorUserId,
        'target_user_id': targetUserId,
        'ban': ban,
      },
    );
    return value?['ok'] == true;
  }

  /// Kick a room member for a chosen duration (Mr. Wrong, 2026-12-08):
  /// POST /room-presence/kick with [durationMs] in milliseconds, or
  /// null for a Permanent kick. The server records the kick in the
  /// room's own kick list: a timed kick expires on its own, a
  /// permanent kick stays until the room Block list unblocks it, and
  /// neither touches any other room. Returns false when the server
  /// refuses (not a moderator, owner target, unknown duration).
  Future<bool> kickRoomMember({
    required String roomId,
    required String targetUserId,
    required int? durationMs,
  }) async {
    final value = await _json(
      'POST',
      '/room-presence/kick',
      body: <String, dynamic>{
        'room_id': roomId,
        'target_user_id': targetUserId,
        'duration_ms': durationMs,
      },
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> roomBlacklist({
    required String roomId,
  }) async {
    final value = await _json(
      'GET',
      '/api/rooms/${Uri.encodeComponent(roomId)}/blacklist',
    );
    final rows = value?['blacklist'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<bool> unblockRoomMember({
    required String roomId,
    required String targetUserId,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/blacklist',
      body: <String, dynamic>{'target_user_id': targetUserId},
    );
    return value?['ok'] == true;
  }

  /// Room join mode (Membership Center): 'direct' (users join
  /// directly), 'approval' (join needs owner/admin approval) or
  /// 'prohibit' (nobody new can join).
  Future<String> roomJoinMode({required String roomId}) async {
    final value = await _json(
      'GET',
      '/api/rooms/${Uri.encodeComponent(roomId)}/join-mode',
    );
    return value?['join_mode']?.toString() ?? 'direct';
  }

  Future<bool> setRoomJoinMode({
    required String roomId,
    required String joinMode,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/join-mode',
      body: <String, dynamic>{'join_mode': joinMode},
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> roomJoinRequests({
    required String roomId,
  }) async {
    final value = await _json(
      'GET',
      '/api/rooms/${Uri.encodeComponent(roomId)}/join-requests',
    );
    final rows = value?['requests'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<bool> resolveJoinRequest({
    required String roomId,
    required String targetUserId,
    required String action,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/join-requests/${Uri.encodeComponent(targetUserId)}/resolve',
      body: <String, dynamic>{'action': action},
    );
    return value?['ok'] == true;
  }

  /// Room onboarding reward claim (): 'room_name' (+68
  /// coins, once) or 'announcement' (+101 coins, once, announcement
  /// must be >= 20 words). Owner only.
  Future<Map<String, dynamic>?> claimRoomReward({
    required String roomId,
    required String type,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/claim-reward',
    body: <String, dynamic>{'type': type},
  );

  Future<bool> reportRoom({
    required String roomId,
    required String userId,
    required String reason,
    required String details,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/report',
      body: {'user_id': userId, 'reason': reason, 'details': details},
    );
    return value?['ok'] == true;
  }

  /// Sends a room message and returns the raw server map, INCLUDING the
  /// error body when the send is rejected (e.g. `error:
  /// 'content_blocked' when the text trips the content filter). Null
  /// only means no response reached the app (offline / transport).
  /// Callers must check `result['ok'] == true` before reading
  /// `result['message']`.
  Future<Map<String, dynamic>?> sendRoomMessageResult({
    required String roomId,
    required String userId,
    String text = '',
    String? imageKey,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/$roomId/messages',
      body: <String, dynamic>{
        'user_id': userId,
        'text': text,
        if (imageKey != null) 'image_key': imageKey,
      },
      returnErrorBody: true,
    );
    if (value == null) return null;
    return Map<String, dynamic>.from(value);
  }

  Future<bool> sendRoomMessage({
    required String roomId,
    required String userId,
    String text = '',
    String? imageKey,
  }) async {
    final value = await sendRoomMessageResult(
      roomId: roomId,
      userId: userId,
      text: text,
      imageKey: imageKey,
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> rechargeProviders() async {
    final value = await _json(
      'GET',
      '/api/recharge-providers',
      returnErrorBody: true,
    );
    final rows = value?['providers'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  /// Google Play Billing packs + the first-recharge flag for this
  /// user (worker: GET /api/play/packs). Null when the server cannot
  /// be reached; the Recharge screen then falls back to the static
  /// pack list and hides the first-recharge badge.
  Future<Map<String, dynamic>?> playPacks() => _json('GET', '/api/play/packs');

  /// Verifies a Google Play purchase server-side and credits the
  /// coins (worker: POST /api/play/verify). The server verifies the
  /// purchase token with Google before crediting anything, so the
  /// caller must only complete (consume) the purchase when this
  /// returns ok. Null on transport failure.
  Future<Map<String, dynamic>?> verifyPlayPurchase({
    required String productId,
    required String purchaseToken,
  }) => _json(
    'POST',
    '/api/play/verify',
    body: {'productId': productId, 'purchaseToken': purchaseToken},
  );

  Future<List<Map<String, dynamic>>> inbox({required String userId}) async {
    final value = await _json(
      'GET',
      '/api/messages/inbox?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['inbox'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<List<Map<String, dynamic>>> messageThread({
    required String userId,
    required String otherUserId,
  }) async {
    final value = await _json(
      'GET',
      '/api/messages/thread?user_id=${Uri.encodeQueryComponent(userId)}&other_user_id=${Uri.encodeQueryComponent(otherUserId)}',
    );
    final rows = value?['messages'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  /// Sends a direct message and returns the raw server map, INCLUDING
  /// the error body when the send is rejected (e.g. `error:
  /// 'content_blocked' when the text trips the content filter). Null
  /// only means no response reached the app (offline / transport).
  /// Callers must check `result['ok'] == true`.
  Future<Map<String, dynamic>?> sendDirectMessageResult({
    required String senderUserId,
    required String receiverUserId,
    required String text,
    String? imageKey,
  }) async {
    final value = await _json(
      'POST',
      '/api/messages/send',
      body: <String, dynamic>{
        'sender_user_id': senderUserId,
        'receiver_user_id': receiverUserId,
        'text': text,
        if (imageKey != null) 'image_key': imageKey,
      },
      returnErrorBody: true,
    );
    if (value == null) return null;
    return Map<String, dynamic>.from(value);
  }

  Future<bool> sendDirectMessage({
    required String senderUserId,
    required String receiverUserId,
    required String text,
    String? imageKey,
  }) async {
    final value = await sendDirectMessageResult(
      senderUserId: senderUserId,
      receiverUserId: receiverUserId,
      text: text,
      imageKey: imageKey,
    );
    return value?['ok'] == true;
  }

  Future<bool> registerPushDevice({
    required String userId,
    required String token,
    required bool enabled,
  }) async {
    final value = await _json(
      'POST',
      '/api/push/device',
      body: <String, dynamic>{
        'user_id': userId,
        'token': token,
        'platform': 'android',
        if ((deviceKey?.trim() ?? '').isNotEmpty)
          'device_key': deviceKey!.trim(),
        'enabled': enabled,
      },
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<bool> setMessagePushEnabled({
    required String userId,
    required bool enabled,
  }) async {
    final value = await _json(
      'POST',
      '/api/push/preferences',
      body: <String, dynamic>{'user_id': userId, 'message_enabled': enabled},
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> inboxRedEnvelopes({
    required String userId,
    required String otherUserId,
  }) async {
    final value = await _json(
      'GET',
      '/api/messages/red-envelopes?user_id=${Uri.encodeQueryComponent(userId)}&other_user_id=${Uri.encodeQueryComponent(otherUserId)}',
    );
    final rows = value?['envelopes'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Map<String, dynamic>?> sendInboxRedEnvelope({
    required String senderUserId,
    required String receiverUserId,
    required int amount,
  }) => _json(
    'POST',
    '/api/messages/red-envelope',
    body: {
      'sender_user_id': senderUserId,
      'receiver_user_id': receiverUserId,
      'amount': amount,
    },
  );

  Future<Map<String, dynamic>?> claimInboxRedEnvelope({
    required String userId,
    required String envelopeId,
  }) => _json(
    'POST',
    '/api/messages/red-envelope/${Uri.encodeComponent(envelopeId)}/claim',
    body: {'user_id': userId},
  );

  Future<Map<String, dynamic>?> coinsHistory({required String userId}) => _json(
    'GET',
    '/api/wallet/coins/history?user_id=${Uri.encodeQueryComponent(userId)}',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> diamondsHistory({
    required String userId,
  }) => _json(
    'GET',
    '/api/wallet/diamonds/history?user_id=${Uri.encodeQueryComponent(userId)}',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> convertDiamonds({
    required String userId,
    required int diamonds,
  }) => _json(
    'POST',
    '/api/wallet/diamonds/convert',
    body: <String, dynamic>{'user_id': userId, 'diamonds': diamonds},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> roleWalletDetail({
    required String userId,
    required String walletType,
  }) => _json(
    'GET',
    '/api/wallet/role-detail?user_id=${Uri.encodeQueryComponent(userId)}'
        '&wallet_type=${Uri.encodeQueryComponent(walletType)}',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> setRoleWalletCredential({
    required String userId,
    required String walletType,
    required String credential,
    String? oldCredential,
  }) => _json(
    'POST',
    '/api/wallet/role-credential',
    body: <String, dynamic>{
      'user_id': userId,
      'wallet_type': walletType,
      'credential': credential,
      if (oldCredential != null) 'old_credential': oldCredential,
    },
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> roleWalletCoinTransfer({
    required String userId,
    required String walletType,
    required String receiverUserId,
    String? receiverWalletType,
    required int coins,
    required String credential,
  }) => _json(
    'POST',
    '/api/wallet/role-coins/transfer',
    body: <String, dynamic>{
      'user_id': userId,
      'wallet_type': walletType,
      'receiver_user_id': receiverUserId,
      if (receiverWalletType != null)
        'receiver_wallet_type': receiverWalletType,
      'coins': coins,
      'credential': credential,
      'idempotency_key': _idempotencyKey(),
    },
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> weeklySignInStatus({
    required String userId,
  }) => _json(
    'GET',
    '/api/rewards/weekly-signin?user_id=${Uri.encodeQueryComponent(userId)}',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> claimWeeklySignIn({required String userId}) =>
      _json(
        'POST',
        '/api/rewards/weekly-signin/claim',
        body: <String, dynamic>{'user_id': userId},
        returnErrorBody: true,
      );

  Future<Map<String, dynamic>?> wallet({required String userId}) =>
      _json('GET', '/api/wallet/$userId');

  /// Owner Panel Tag/Position list for one user (Coin Seller /
  /// Merchant / none). The server deletes the conflicting tag on
  /// switch, so this list is the source of truth for the role-gated
  /// wallet tab in refreshWallet.
  Future<Map<String, dynamic>?> userTags({required String userId}) =>
      _json(
        'GET',
        '/app-user/tags?user_id=${Uri.encodeQueryComponent(userId)}',
        returnErrorBody: true,
      );

  Future<List<Map<String, dynamic>>> gameRooms({required String userId}) async {
    final value = await _json(
      'GET',
      '/api/game-rooms?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['rooms'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Map<String, dynamic>?> createGameRoom({
    required String userId,
    required String name,
  }) => _json(
    'POST',
    '/api/game-rooms',
    body: {'user_id': userId, 'name': name},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> gameRoom({
    required String roomId,
    required String userId,
  }) => _json(
    'GET',
    '/api/game-rooms/${Uri.encodeComponent(roomId)}?user_id=${Uri.encodeQueryComponent(userId)}',
  );

  Future<Map<String, dynamic>?> joinGameRoom({
    required String roomId,
    required String userId,
  }) => _json(
    'POST',
    '/api/game-rooms/${Uri.encodeComponent(roomId)}/join',
    body: {'user_id': userId},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> tapGameRoom({
    required String roomId,
    required String userId,
  }) => _json(
    'POST',
    '/api/game-rooms/${Uri.encodeComponent(roomId)}/tap',
    body: {'user_id': userId},
    returnErrorBody: true,
  );

  Future<bool> leaveGameRoom({
    required String roomId,
    required String userId,
  }) async {
    final value = await _json(
      'POST',
      '/api/game-rooms/${Uri.encodeComponent(roomId)}/leave',
      body: <String, dynamic>{'user_id': userId},
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> gameRoomMessages({
    required String roomId,
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/game-rooms/${Uri.encodeComponent(roomId)}/messages?user_id=${Uri.encodeQueryComponent(userId)}',
      returnErrorBody: true,
    );
    final rows = value?['messages'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  /// Sends a game-room message and returns the raw server map,
  /// INCLUDING the error body when the send is rejected (e.g. `error:
  /// 'content_blocked' when the text trips the content filter). Null
  /// only means no response reached the app (offline / transport).
  /// Callers must check `result['ok'] == true`.
  Future<Map<String, dynamic>?> sendGameRoomMessageResult({
    required String roomId,
    required String userId,
    required String text,
  }) async {
    final value = await _json(
      'POST',
      '/api/game-rooms/${Uri.encodeComponent(roomId)}/messages',
      body: <String, dynamic>{'user_id': userId, 'text': text},
      returnErrorBody: true,
    );
    if (value == null) return null;
    return Map<String, dynamic>.from(value);
  }

  Future<bool> sendGameRoomMessage({
    required String roomId,
    required String userId,
    required String text,
  }) async {
    final value = await sendGameRoomMessageResult(
      roomId: roomId,
      userId: userId,
      text: text,
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> friends({required String userId}) async {
    final value = await _json(
      'GET',
      '/api/friends?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['friends'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Map<String, dynamic>?> addFriend({
    required String userId,
    required String friendUserId,
  }) => _json(
    'POST',
    '/api/friends/add',
    body: {'user_id': userId, 'friend_user_id': friendUserId},
    returnErrorBody: true,
  );

  Future<bool> removeFriend({
    required String userId,
    required String friendUserId,
  }) async {
    final value = await _json(
      'POST',
      '/api/friends/remove',
      body: {'user_id': userId, 'friend_user_id': friendUserId},
    );
    return value?['ok'] == true;
  }

  // Gift catalog (Tinni): bundled Lucky gifts first, turant, bina
  // server wait (Mr. Wrong, 2026-12-18 — Lucky app ke andar, bade
  // Normal server se). Disk cache (2026-12-07) uske upar merge
  // hota hai; server sirf peeche consult hota hai (catalog-meta
  // version badle ya cache khali ho to full fetch), taaki naye
  // server gift aur bade Normal gift judte rahein. Server fail
  // ho tab bhi bundled Lucky hamesha dikhega.
  static const String _giftCatalogJsonKey = 'gift_catalog_json';
  static const String _giftCatalogHashKey = 'gift_catalog_hash';
  static const String _giftCatalogUserKey = 'gift_catalog_user';

  Future<List<Map<String, dynamic>>> giftCatalog({
    required String userId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cached = _readDiskCatalog(prefs, userId);
    // Bundled Lucky pehle turant (first open par bhi server ka
    // wait nahi); disk/server rows merge me baad me judte hain.
    // Refresh peeche chalta hai — naye server gift agle open par
    // dikhenge, Lucky kabhi atakta nahi.
    unawaited(_refreshCatalogInBackground(userId));
    return mergeGiftCatalog(cached ?? const <Map<String, dynamic>>[]);
  }

  /// Lightweight version check (GET /api/gifts/catalog-meta). Null on any
  /// failure — the caller keeps the disk cache in that case.
  Future<String?> giftCatalogVersion({required String userId}) async {
    try {
      final value = await _json(
        'GET',
        '/api/gifts/catalog-meta?user_id=${Uri.encodeQueryComponent(userId)}',
      );
      final version = value?['catalog_version']?.toString() ?? '';
      return version.isEmpty ? null : version;
    } catch (_) {
      return null;
    }
  }

  Future<(List<Map<String, dynamic>>, String)?> _fetchCatalog(
    String userId,
  ) async {
    try {
      final value = await _json(
        'GET',
        '/api/gifts/catalog?user_id=${Uri.encodeQueryComponent(userId)}',
        returnErrorBody: true,
      );
      final rows = value?['gifts'];
      if (rows is! List) return null;
      final gifts = rows
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
      final version = value?['catalog_version']?.toString() ?? '';
      return (gifts, version);
    } catch (_) {
      // A network drop or a bad (non-JSON) response must not kill the
      // Gift Box — the caller falls back to the disk cache.
      return null;
    }
  }

  Future<void> _refreshCatalogInBackground(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedHash = prefs.getString(_giftCatalogHashKey) ?? '';
      final version = await giftCatalogVersion(userId: userId);
      if (version == null || version.isEmpty || version == savedHash) return;
      final fresh = await _fetchCatalog(userId);
      if (fresh == null) return;
      await _saveDiskCatalog(prefs, userId, fresh.$1, fresh.$2);
    } catch (_) {
      // Background refresh must never break the Gift Box.
    }
  }

  List<Map<String, dynamic>>? _readDiskCatalog(
    SharedPreferences prefs,
    String userId,
  ) {
    if (prefs.getString(_giftCatalogUserKey) != userId) return null;
    final raw = prefs.getString(_giftCatalogJsonKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveDiskCatalog(
    SharedPreferences prefs,
    String userId,
    List<Map<String, dynamic>> gifts,
    String version,
  ) async {
    await prefs.setString(_giftCatalogUserKey, userId);
    await prefs.setString(_giftCatalogJsonKey, jsonEncode(gifts));
    await prefs.setString(_giftCatalogHashKey, version);
  }

  Future<List<Map<String, dynamic>>> customGifts({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/custom-gifts?user_id=${Uri.encodeQueryComponent(userId)}',
      returnErrorBody: true,
    );
    final rows = value?['gifts'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  // DM gift (Vinay, 2026-11-21): roomId is optional — a gift sent from
  // the 1-to-1 DM chat has no room, so the key is left out entirely and
  // the server records it as a DM gift (room_id null).
  Future<Map<String, dynamic>?> sendGift({
    String? roomId,
    required String senderUserId,
    required String receiverUserId,
    required String giftId,
    required int coinCost,
    int count = 1,
  }) async {
    // One idempotency key for this attempt (2026-12-14): a transport
    // failure after the server committed used to read as "Gift was
    // not sent" while the coins were already cut. Retrying once with
    // the SAME key returns the original result, never a second debit.
    final attemptKey = _idempotencyKey();
    Future<Map<String, dynamic>?> attempt() => _json(
          'POST',
          '/api/gifts/send',
          // Return server rejection codes so the room can show the actual reason.
          returnErrorBody: true,
          timeout: const Duration(seconds: 30),
          body: <String, dynamic>{
            if (roomId != null && roomId.isNotEmpty) 'room_id': roomId,
            'sender_user_id': senderUserId,
            'receiver_user_id': receiverUserId,
            'receiver_id': receiverUserId,
            'gift_id': giftId,
            'coin_cost': coinCost,
            'count': count,
            'idempotency_key': attemptKey,
          },
        );
    final startedAt = DateTime.now();
    var result = await attempt();
    if (result == null) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      result = await attempt();
    }
    final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
    // Ghost2: gift sach me ruka ho tabhi report — coins kam jaisi
    // aam server manaahi problem nahi hai.
    if (result == null || elapsed >= 10000) {
      onProblem?.call(
        type: 'gift_stuck',
        route: '/api/gifts/send',
        durationMs: elapsed,
        errorCode: result == null ? (lastError ?? '') : 'slow',
        giftId: giftId,
        roomId: roomId ?? '',
      );
    }
    return normalizeGiftSendResult(result, receiverUserId);
  }

  /// The GCloud gift-send route answers {ok, events, sender:{coins},
  /// receivers:[{diamonds}], total_cost, sender_win}; the room code
  /// was written for the Worker shape {sender_coin_balance,
  /// receiver_diamond_balance, gift_total_cost, lucky_win_coins,
  /// event_id}. Map the GCloud shape onto the Worker fields here, in
  /// one place, so a committed send is never read as a failure
  /// (2026-12-14: coins cut, room said "Gift was not sent").
  static Map<String, dynamic>? normalizeGiftSendResult(
    Map<String, dynamic>? result,
    String receiverUserId,
  ) {
    if (result == null || result['ok'] != true) return result;
    final out = Map<String, dynamic>.from(result);
    final sender = out['sender'];
    if (out['sender_coin_balance'] == null && sender is Map) {
      out['sender_coin_balance'] = sender['coins'];
    }
    out['gift_total_cost'] ??= out['total_cost'];
    out['lucky_win_coins'] ??= out['sender_win'];
    final events = out['events'];
    if (events is List && events.isNotEmpty && events.first is Map) {
      final event = events.first as Map;
      out['event_id'] ??= event['id'];
      out['gift_count'] ??= event['count'];
      out['lucky_multiplier'] ??= event['lucky_multiplier'];
    }
    if (out['receiver_diamond_balance'] == null) {
      final receivers = out['receivers'];
      if (receivers is List) {
        for (final row in receivers) {
          if (row is Map && row['user_id']?.toString() == receiverUserId) {
            out['receiver_diamond_balance'] = row['diamonds'];
            break;
          }
        }
      }
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> uniqueIdCatalog({
    required String userId,
  }) async {
    final value = await _json('GET', '/api/unique-ids/catalog');
    final rows = value?['unique_ids'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>?> purchaseUniqueId({
    required String userId,
    required String publicId,
  }) => _json(
    'POST',
    '/api/unique-ids/purchase',
    returnErrorBody: true,
    body: <String, dynamic>{'user_id': userId, 'public_id': publicId},
  );

  Future<Map<String, dynamic>?> cosmetics({required String userId}) => _json(
    'GET',
    '/api/cosmetics/${Uri.encodeComponent(userId)}',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> purchaseCosmetic({
    required String userId,
    required String itemId,
    String? recipientUserId,
  }) => _json(
    'POST',
    '/api/cosmetics/purchase',
    returnErrorBody: true,
    body: {
      'user_id': userId,
      'item_id': itemId,
      if (recipientUserId != null) 'recipient_user_id': recipientUserId,
    },
  );

  Future<Map<String, dynamic>?> equipCosmetic({
    required String userId,
    required String itemId,
  }) => _json(
    'POST',
    '/api/cosmetics/equip',
    returnErrorBody: true,
    body: {'user_id': userId, 'item_id': itemId},
  );

  Future<Map<String, dynamic>?> unequipCosmetic({
    required String userId,
    required String itemId,
  }) => _json(
    'POST',
    '/api/cosmetics/unequip',
    returnErrorBody: true,
    body: {'user_id': userId, 'item_id': itemId},
  );

  Future<Map<String, dynamic>?> idLevelStatus({required String userId}) =>
      _json('GET', '/api/id-level?user_id=${Uri.encodeQueryComponent(userId)}');

  Future<Map<String, dynamic>?> shareRoomForIdLevel({
    required String userId,
    required String roomId,
  }) => _json(
    'POST',
    '/api/id-level/room-share',
    body: {'user_id': userId, 'room_id': roomId},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> claimIdLevelReward({
    required String userId,
    required int level,
  }) => _json(
    'POST',
    '/api/id-level/rewards/claim',
    body: {'user_id': userId, 'level': level},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> vipStatus({required String userId}) =>
      _json('GET', '/api/vip/${Uri.encodeComponent(userId)}');

  Future<Map<String, dynamic>?> vipDailyRewardStatus({
    required String userId,
  }) => _json('GET', '/api/vip/${Uri.encodeComponent(userId)}/daily-reward');

  Future<Map<String, dynamic>?> claimVipDailyReward({required String userId}) =>
      _json(
        'POST',
        '/api/vip/${Uri.encodeComponent(userId)}/daily-reward',
        body: <String, dynamic>{},
        returnErrorBody: true,
      );

  Future<Map<String, dynamic>?> updateVipPreference({
    required String userId,
    required String key,
    required bool enabled,
  }) => _json(
    'POST',
    '/api/vip/${Uri.encodeComponent(userId)}/preferences',
    body: <String, dynamic>{'key': key, 'enabled': enabled},
  );

  Future<Map<String, dynamic>?> changeVipUniqueId({
    required String userId,
    required String customId,
  }) => _json(
    'POST',
    '/api/vip/${Uri.encodeComponent(userId)}/unique-id',
    body: <String, dynamic>{'custom_id': customId},
  );

  Future<Map<String, dynamic>?> sendVipSayHi({
    required String userId,
    required String receiverUserId,
    required String message,
  }) => _json(
    'POST',
    '/api/vip/${Uri.encodeComponent(userId)}/say-hi',
    body: <String, dynamic>{
      'receiver_user_id': receiverUserId,
      'message': message,
    },
  );

  Future<Map<String, dynamic>?> coinSellerTransfer({
    required String sellerUserId,
    required String receiverUserId,
    required int coins,
    required String pin,
  }) => _json(
    'POST',
    '/api/wallet/coin-seller-transfer',
    returnErrorBody: true,
    body: <String, dynamic>{
      'seller_user_id': sellerUserId,
      'receiver_user_id': receiverUserId,
      'coins': coins,
      'pin': pin,
      'idempotency_key': _idempotencyKey(),
    },
  );

  Future<Map<String, dynamic>?> ludoState({
    required String roomId,
    int? playerCount,
    String? colorPair,
  }) {
    // First joiner sets the table mode: ?player_count=2&color_pair=
    // red-yellow (or blue-green). 4-player sends no color_pair.
    final query = <String, String>{};
    if (playerCount != null) query['player_count'] = '$playerCount';
    if (colorPair != null && colorPair.isNotEmpty) {
      query['color_pair'] = colorPair;
    }
    final queryString = query.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return _json(
      'GET',
      '/api/rooms/${Uri.encodeComponent(roomId)}/ludo'
          '${queryString.isEmpty ? '' : '?$queryString'}',
      returnErrorBody: true,
    );
  }

  Future<Map<String, dynamic>?> ludoRoll({required String roomId}) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/ludo/roll',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> ludoMove({
    required String roomId,
    required int tokenIndex,
  }) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/ludo/move',
    returnErrorBody: true,
    body: <String, dynamic>{'token_index': tokenIndex},
  );

  Future<Map<String, dynamic>?> ludoLeave({required String roomId}) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/ludo/leave',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> ludoReset({required String roomId}) => _json(
    'POST',
    '/api/rooms/${Uri.encodeComponent(roomId)}/ludo/reset',
    returnErrorBody: true,
  );

  /// Girls Party, separate calls (no combined game-state any more): the
  /// screen polls [fruitPartyRound] every 3s for the live round + timer +
  /// config; [fruitPartyMyBets] for its own bets + today's winnings and
  /// [fruitPartyHistory] for the last 7 results. The 250ms local clock
  /// keeps the countdown ticking between syncs and a poll only corrects
  /// it to server time. The wallet balance comes from refreshWallet.
  Future<Map<String, dynamic>?> fruitPartyRound() =>
      _json('GET', '/api/games/fruit-party/round', returnErrorBody: true);

  Future<Map<String, dynamic>?> fruitPartyMyBets() =>
      _json('GET', '/api/games/fruit-party/my-bets', returnErrorBody: true);

  Future<Map<String, dynamic>?> fruitPartyHistory() =>
      _json('GET', '/api/games/fruit-party/history', returnErrorBody: true);

  Future<Map<String, dynamic>?> fruitPartyBet({
    required String userId,
    required String fruitKey,
    required int amount,
    required String requestId,
  }) => _json(
    'POST',
    '/api/games/fruit-party/bet',
    returnErrorBody: true,
    body: <String, dynamic>{
      'user_id': userId,
      'fruit_key': fruitKey,
      'amount': amount,
      'request_id': requestId,
    },
  );

  /// Greedy Girl, separate calls (no combined game-state any more): the
  /// screen polls [greedyGirlRound] every 3s for the live round + timer +
  /// config; [greedyGirlMyBets] for its own bets + today's winnings and
  /// [greedyGirlHistory] for the last 7 results. The 250ms local clock
  /// keeps the countdown ticking between syncs and a poll only corrects
  /// it to server time. The wallet balance comes from refreshWallet.
  Future<Map<String, dynamic>?> greedyGirlRound() =>
      _json('GET', '/api/games/greedy-girl/round', returnErrorBody: true);

  Future<Map<String, dynamic>?> greedyGirlMyBets() =>
      _json('GET', '/api/games/greedy-girl/my-bets', returnErrorBody: true);

  Future<Map<String, dynamic>?> greedyGirlHistory() =>
      _json('GET', '/api/games/greedy-girl/history', returnErrorBody: true);

  Future<Map<String, dynamic>?> greedyGirlBet({
    required String userId,
    required String foodKey,
    required int amount,
    required String requestId,
  }) => _json(
    'POST',
    '/api/games/greedy-girl/bet',
    returnErrorBody: true,
    body: <String, dynamic>{
      'user_id': userId,
      'food_key': foodKey,
      'amount': amount,
      'request_id': requestId,
      'compact_response': true,
    },
  );

  /// Aviator (2026-12-13): crash game, bet coins se (starting 5,000,
  /// amounts server config se round response me aate hain). H5 page
  /// bridge se ye calls karta hai; cashout bhi request_id se hota hai
  /// taaki retry par double payout na ho.
  Future<Map<String, dynamic>?> aviatorRound() =>
      _json('GET', '/api/games/aviator/round', returnErrorBody: true);

  Future<Map<String, dynamic>?> aviatorMyBets() =>
      _json('GET', '/api/games/aviator/my-bets', returnErrorBody: true);

  Future<Map<String, dynamic>?> aviatorHistory() =>
      _json('GET', '/api/games/aviator/history', returnErrorBody: true);

  Future<Map<String, dynamic>?> aviatorBet({
    required int amount,
    required String requestId,
    num? autoCashout,
  }) => _json(
    'POST',
    '/api/games/aviator/bet',
    returnErrorBody: true,
    body: <String, dynamic>{
      'amount': amount,
      'request_id': requestId,
      'auto_cashout': autoCashout,
    },
  );

  Future<Map<String, dynamic>?> aviatorCashout({
    required String requestId,
  }) => _json(
    'POST',
    '/api/games/aviator/cashout',
    returnErrorBody: true,
    body: <String, dynamic>{'request_id': requestId},
  );

  /// Lucky 777 (2026-12-14): slot spin, bet coins se. H5 page
  /// bridge se ye calls karta hai; spin request_id se hota hai
  /// taaki retry par double spin/charge na ho. Backend reply
  /// as-is H5 ko jata hai.
  Future<Map<String, dynamic>?> lucky777State() =>
      _json('GET', '/api/games/lucky777/state', returnErrorBody: true);

  Future<Map<String, dynamic>?> lucky777MySpins() =>
      _json('GET', '/api/games/lucky777/my-spins', returnErrorBody: true);

  Future<Map<String, dynamic>?> lucky777Spin({
    required int amount,
    required String requestId,
  }) => _json(
    'POST',
    '/api/games/lucky777/spin',
    returnErrorBody: true,
    body: <String, dynamic>{'amount': amount, 'request_id': requestId},
  );

  /// Mega Wheel (2026-12-14): wheel spin, bet coins se (Tinni
  /// 200 se start, amounts backend config se). H5 page bridge se
  /// ye calls karta hai; spin request_id se hota hai taaki retry
  /// par double spin/charge na ho. Backend reply as-is H5 ko
  /// jata hai.
  Future<Map<String, dynamic>?> megaWheelState() =>
      _json('GET', '/api/games/megawheel/state', returnErrorBody: true);

  Future<Map<String, dynamic>?> megaWheelMySpins() =>
      _json('GET', '/api/games/megawheel/my-spins', returnErrorBody: true);

  Future<Map<String, dynamic>?> megaWheelSpin({
    required int amount,
    required String requestId,
  }) => _json(
    'POST',
    '/api/games/megawheel/spin',
    returnErrorBody: true,
    body: <String, dynamic>{'amount': amount, 'request_id': requestId},
  );

  /// Dragon Tiger (2026-12-14): Dragon vs Tiger card deal, bet
  /// coins se (Tinni 200 se start, amounts backend config se).
  /// H5 page bridge se ye calls karta hai; deal request_id se
  /// hota hai taaki retry par double deal/charge na ho. Backend
  /// reply as-is H5 ko jata hai.
  Future<Map<String, dynamic>?> dragonTigerState() =>
      _json('GET', '/api/games/dragontiger/state', returnErrorBody: true);

  Future<Map<String, dynamic>?> dragonTigerMyDeals() =>
      _json('GET', '/api/games/dragontiger/my-deals', returnErrorBody: true);

  Future<Map<String, dynamic>?> dragonTigerDeal({
    required int amount,
    required String choice,
    required String requestId,
  }) => _json(
    'POST',
    '/api/games/dragontiger/deal',
    returnErrorBody: true,
    body: <String, dynamic>{
      'amount': amount,
      'choice': choice,
      'request_id': requestId,
    },
  );

  Future<List<Map<String, dynamic>>> roomMembers({
    required String roomId,
  }) async {
    final value = await _json(
      'GET',
      '/api/rooms/${Uri.encodeComponent(roomId)}/members',
    );
    final rows = value?['members'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  /// Members list, or null when the request failed. The worker answers
  /// 403 `room_membership_required` when the caller's own membership row
  /// is gone (kicked), so null here is the kick signal — unlike an empty
  /// list, which also happens when a 200-member room cuts the caller off
  /// (the worker caps the list at 200 rows). Used only by the room
  /// screen's self-kick detection; other callers keep [roomMembers].
  Future<List<Map<String, dynamic>>?> roomMembersOrNull({
    required String roomId,
  }) async {
    final value = await _json(
      'GET',
      '/api/rooms/${Uri.encodeComponent(roomId)}/members',
    );
    if (value == null) return null;
    final rows = value['members'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  /// Top-of-room banner feed (Vinay, 2026-11-22): the cross-room
  /// banners every room's 2-line top banner shows — recent Rocket
  /// launches, big gifts and Lucky wins from any room. Returns null
  /// when the check itself fails (network/server error); the caller
  /// keeps the current banner queue.
  /// Lucky banner design config (Mr. Wrong, 2026-12-18): rang,
  /// chamak, pankh, likhai, tier look, duration — sab server se,
  /// bina APK badle. Endpoint na ho / galat jawab aaye to null,
  /// app bundled fallback design chalata rahega.
  /// Halka version check pehle (gift catalog-meta jaisa tareeka):
  /// version wahi ho to pura design dobara download nahi hoga.
  Future<int?> bannerDesignVersion() async {
    try {
      final value = await _json('GET', '/api/banners/design-meta');
      final version = value?['design_version'] ?? value?['version'];
      return version is num
          ? version.round()
          : int.tryParse(version?.toString() ?? '');
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> bannerDesign() async {
    try {
      return await _json('GET', '/api/banners/design');
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>?> globalBanners() async {
    try {
      final value = await _json('GET', '/api/banners/global');
      if (value == null) return null;
      final items = value['items'];
      if (items is! List) return <Map<String, dynamic>>[];
      return items
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (_) {
      return null;
    }
  }

  /// Whether the server recorded a kick marker for this user in this room.
  /// Returns null when the check itself fails (network/server error).
  /// (Room audit 2026-11-20 — distinguishes a real kick from a
  /// presence-timeout prune after the app was backgrounded >30s.)
  Future<bool?> roomKickStatus({
    required String roomId,
    required String userId,
  }) async {
    try {
      final value = await _json(
        'GET',
        '/api/rooms/${Uri.encodeComponent(roomId)}/kick-status'
            '?user_id=${Uri.encodeQueryComponent(userId)}',
      );
      if (value == null) return null;
      final kicked = value['kicked'];
      if (kicked is bool) return kicked;
      return kicked?.toString() == '1';
    } catch (_) {
      // A network drop is not a kick — the caller keeps the existing
      // poll behaviour instead of acting on an unknown state.
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> followedRooms({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/rooms/following?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['rooms'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  /// Server-side recents (retest 3, 2026-12-10, F15): the Worker
  /// records every room visit in `app_recent_rooms` (`markRecentRoom`
  /// on join paths). The app only kept an in-memory list, so Recents
  /// went empty on every restart — seed from here instead.
  Future<List<Map<String, dynamic>>> recentRooms() async {
    final value = await _json('GET', '/api/rooms/recent');
    final rows = value?['rooms'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<bool> roomFollowStatus({
    required String roomId,
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/rooms/${Uri.encodeComponent(roomId)}/follow?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    return value?['following'] == true;
  }

  Future<bool> setRoomFollow({
    required String roomId,
    required String userId,
    required bool follow,
  }) async {
    final value = await _json(
      'POST',
      '/api/rooms/${Uri.encodeComponent(roomId)}/follow',
      body: <String, dynamic>{'user_id': userId, 'follow': follow},
    );
    return value?['following'] == follow;
  }

  Future<Map<String, dynamic>?> startDirectCall({
    required String userId,
    required String receiverUserId,
  }) => _json(
    'POST',
    '/api/calls/start',
    body: <String, dynamic>{
      'user_id': userId,
      'receiver_user_id': receiverUserId,
    },
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> incomingDirectCall({required String userId}) =>
      _json(
        'GET',
        '/api/calls/incoming?user_id=${Uri.encodeQueryComponent(userId)}',
        returnErrorBody: true,
      );

  Future<Map<String, dynamic>?> respondDirectCall({
    required String userId,
    required String callId,
    required bool accept,
  }) => _json(
    'POST',
    '/api/calls/respond',
    body: <String, dynamic>{
      'user_id': userId,
      'call_id': callId,
      'accept': accept,
    },
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> directCallStatus({
    required String userId,
    required String callId,
  }) => _json(
    'GET',
    '/api/calls/status?user_id=${Uri.encodeQueryComponent(userId)}'
        '&call_id=${Uri.encodeQueryComponent(callId)}',
    returnErrorBody: true,
  );

  Future<bool> endDirectCall({
    required String userId,
    required String callId,
  }) async {
    final value = await _json(
      'POST',
      '/api/calls/end',
      body: <String, dynamic>{'user_id': userId, 'call_id': callId},
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  /// Call mute + ringtone (Vinay, 2026-11-21): mute all incoming
  /// calls, mute calls from selected persons, pick the caller tune.
  /// Stored server-side so the setting survives reinstall.
  Future<Map<String, dynamic>?> callMuteSettings({required String userId}) =>
      _json(
        'GET',
        '/api/calls/mute-settings?user_id=${Uri.encodeQueryComponent(userId)}',
        returnErrorBody: true,
      );

  Future<Map<String, dynamic>?> setCallMuteSettings({
    required String userId,
    bool? muteAll,
    String? ringtone,
  }) => _json(
    'POST',
    '/api/calls/mute-settings',
    body: <String, dynamic>{
      'user_id': userId,
      if (muteAll != null) 'mute_all': muteAll,
      if (ringtone != null) 'ringtone': ringtone,
    },
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> muteCallUser({
    required String userId,
    required String mutedUserId,
  }) => _json(
    'POST',
    '/api/calls/mute-user',
    body: <String, dynamic>{'user_id': userId, 'muted_user_id': mutedUserId},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> unmuteCallUser({
    required String userId,
    required String mutedUserId,
  }) => _json(
    'POST',
    '/api/calls/unmute-user',
    body: <String, dynamic>{'user_id': userId, 'muted_user_id': mutedUserId},
    returnErrorBody: true,
  );

  Future<List<Map<String, dynamic>>> mutedCallUsers({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/calls/muted-users?user_id=${Uri.encodeQueryComponent(userId)}',
      returnErrorBody: true,
    );
    final rows = value?['users'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  /// Inbox message mute + delete (Vinay, 2026-11-21): mute messages
  /// from selected persons from the inbox long-press menu, and delete
  /// a whole conversation. Stored server-side so the setting survives
  /// reinstall — mirrors the call-mute methods above.
  Future<Map<String, dynamic>?> muteMessageUser({
    required String userId,
    required String mutedUserId,
  }) => _json(
    'POST',
    '/api/messages/mute-user',
    body: <String, dynamic>{'user_id': userId, 'muted_user_id': mutedUserId},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> unmuteMessageUser({
    required String userId,
    required String mutedUserId,
  }) => _json(
    'POST',
    '/api/messages/unmute-user',
    body: <String, dynamic>{'user_id': userId, 'muted_user_id': mutedUserId},
    returnErrorBody: true,
  );

  Future<List<Map<String, dynamic>>> mutedMessageUsers({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/messages/muted-users?user_id=${Uri.encodeQueryComponent(userId)}',
      returnErrorBody: true,
    );
    final rows = value?['users'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Map<String, dynamic>?> deleteConversation({
    required String userId,
    required String otherUserId,
  }) => _json(
    'POST',
    '/api/messages/conversation/delete',
    body: <String, dynamic>{'user_id': userId, 'other_user_id': otherUserId},
    returnErrorBody: true,
  );

  Future<List<Map<String, dynamic>>> officialMessages() async {
    final value = await _json('GET', '/api/messages/official');
    final rows = value?['notices'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<List<Map<String, dynamic>>> activityMessages({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/messages/activity?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['activity'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<bool> markActivityMessagesRead({
    required String userId,
    required List<String> itemIds,
  }) async {
    if (itemIds.isEmpty) return true;
    final value = await _json(
      'POST',
      '/api/messages/activity/read',
      body: <String, dynamic>{'user_id': userId, 'item_ids': itemIds},
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<Map<String, String?>> profileMedia({String? userId}) async {
    final suffix = userId == null || userId.trim().isEmpty
        ? ''
        : '?user_id=${Uri.encodeQueryComponent(userId.trim())}';
    final value = await _json(
      'GET',
      '/api/profile-media$suffix',
      returnErrorBody: true,
    );
    final raw = value?['media'];
    if (raw is! Map) return const <String, String?>{};
    return raw.map((key, item) => MapEntry(key.toString(), item?.toString()));
  }

  Future<bool> saveProfileMedia({
    required String slot,
    required String assetKey,
  }) async {
    final value = await _json(
      'POST',
      '/api/profile-media',
      returnErrorBody: true,
      body: <String, dynamic>{'slot': slot, 'asset_key': assetKey},
    );
    return value?['ok'] == true;
  }

  Future<bool> deleteProfileMedia({required String slot}) async {
    final value = await _json(
      'DELETE',
      '/api/profile-media',
      returnErrorBody: true,
      body: <String, dynamic>{'slot': slot, 'confirm_remove': true},
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> profileTrends({
    required String userId,
    int limit = 40,
  }) async {
    final value = await _json(
      'GET',
      '/api/profile/trends?user_id=${Uri.encodeQueryComponent(userId)}&limit=$limit',
      returnErrorBody: true,
    );
    final rows = value?['trends'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>?> addProfileTrend({
    required String userId,
    required String text,
  }) => _json(
    'POST',
    '/api/profile/trends',
    body: <String, dynamic>{'user_id': userId, 'text': text},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> socialStats({required String userId}) => _json(
    'GET',
    '/api/social/stats?user_id=${Uri.encodeQueryComponent(userId)}',
  );

  Future<bool> followStatus({
    required String userId,
    required String targetUserId,
  }) async {
    final value = await _json(
      'GET',
      '/api/social/follow?user_id=${Uri.encodeQueryComponent(userId)}'
          '&target_user_id=${Uri.encodeQueryComponent(targetUserId)}',
    );
    return value?['following'] == true;
  }

  Future<bool> setUserFollow({
    required String userId,
    required String targetUserId,
    required bool follow,
  }) async {
    final value = await _json(
      'POST',
      '/api/social/follow',
      body: <String, dynamic>{
        'user_id': userId,
        'target_user_id': targetUserId,
        'follow': follow,
      },
      returnErrorBody: true,
    );
    return value?['ok'] == true && value?['following'] == follow;
  }

  Future<List<Map<String, dynamic>>> blockedUsers({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/social/blocked?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['blocked'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    // The server returns plain user-id strings; map rows may arrive
    // too. Normalise both shapes so callers always see user_id —
    // without this the list read back empty and the profile Block
    // state + the Block list screen never showed a block.
    return rows.map((row) {
      if (row is Map) return Map<String, dynamic>.from(row);
      return <String, dynamic>{'user_id': row.toString()};
    }).toList(growable: false);
  }

  Future<bool> setUserBlocked({
    required String userId,
    required String targetUserId,
    required bool blocked,
  }) async {
    final value = await _json(
      'POST',
      '/api/social/block',
      body: <String, dynamic>{
        'user_id': userId,
        'target_user_id': targetUserId,
        'blocked': blocked,
      },
      returnErrorBody: true,
    );
    return value?['ok'] == true && value?['blocked'] == blocked;
  }

  /// Look a user up by the public ID shown on their profile, for Block by ID.
  /// Returns null when no (visible) user has that ID.
  Future<Map<String, dynamic>?> userByPublicId(String publicId) async {
    final value = await _json(
      'GET',
      '/api/users/by-public-id?public_id=${Uri.encodeQueryComponent(publicId)}',
    );
    if (value?['ok'] != true) return null;
    final user = value?['user'];
    return user is Map ? Map<String, dynamic>.from(user) : null;
  }

  Future<List<Map<String, dynamic>>> followers({required String userId}) async {
    final value = await _json(
      'GET',
      '/api/social/followers?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['followers'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<List<Map<String, dynamic>>> following({required String userId}) async {
    final value = await _json(
      'GET',
      '/api/social/following?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['following'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  /// Global search: rooms by name/ID + users by name/public ID, from the
  /// server (not just the rooms already loaded on this device).
  Future<Map<String, List<Map<String, dynamic>>>> search({
    required String query,
  }) async {
    final value = await _json(
      'GET',
      '/api/search?q=${Uri.encodeQueryComponent(query)}',
    );
    List<Map<String, dynamic>> rows(dynamic raw) {
      if (raw is! List) return const <Map<String, dynamic>>[];
      return raw
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    }

    return <String, List<Map<String, dynamic>>>{
      'rooms': rows(value?['rooms']),
      'users': rows(value?['users']),
    };
  }

  Future<List<Map<String, dynamic>>> feedbackHistory({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/feedback?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['feedback'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<bool> submitFeedback({
    required String userId,
    required String category,
    required String message,
    String? deviceInfo,
    String? screenshotKey,
  }) async {
    final value = await _json(
      'POST',
      '/api/feedback',
      body: <String, dynamic>{
        'user_id': userId,
        'category': category,
        'message': message,
        if (deviceInfo != null && deviceInfo.isNotEmpty)
          'device_info': deviceInfo,
        if (screenshotKey != null && screenshotKey.isNotEmpty)
          'screenshot_key': screenshotKey,
      },
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  /// Sends one automatic crash report. Never throws: a failed send must
  /// never crash the app a second time.
  Future<bool> submitCrashReport({
    required String userId,
    required String error,
    String stack = '',
    String route = '',
    String deviceInfo = '',
    String appVersion = '',
  }) async {
    try {
      final value = await _json(
        'POST',
        '/api/crash-report',
        body: <String, dynamic>{
          'user_id': userId,
          'error': error,
          'stack': stack,
          'route': route,
          'device_info': deviceInfo,
          'app_version': appVersion,
        },
        returnErrorBody: true,
      );
      return value?['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Ghost2 app-problem report (2026-12-19). Never throws.
  Future<bool> submitProblemReport({
    required String userId,
    required String type,
    String route = '',
    int? durationMs,
    String errorCode = '',
    String giftId = '',
    String roomId = '',
    String message = '',
    String deviceInfo = '',
    String appVersion = '',
  }) async {
    try {
      final value = await _json(
        'POST',
        '/api/ghost2/problem-report',
        body: <String, dynamic>{
          'user_id': userId,
          'type': type,
          'route': route,
          if (durationMs != null) 'duration_ms': durationMs,
          'error_code': errorCode,
          'gift_id': giftId,
          'room_id': roomId,
          'message': message,
          'device_info': deviceInfo,
          'app_version': appVersion,
        },
        returnErrorBody: true,
      );
      return value?['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> medals({required String userId}) async {
    final value = await _json(
      'GET',
      '/api/medals?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['medals'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<List<Map<String, dynamic>>> familyList({String? country}) async {
    // Local scope (Top Families page, 2026-11-24): when a country is
    // given, the worker lists only families whose leader is there.
    final query = country != null && country.trim().isNotEmpty
        ? '/api/family/list?limit=100&country=${Uri.encodeQueryComponent(country.trim())}'
        : '/api/family/list?limit=100';
    final value = await _json('GET', query);
    final rows = value?['families'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Map<String, dynamic>?> familyState({required String userId}) => _json(
    'GET',
    '/api/family?user_id=${Uri.encodeQueryComponent(userId)}',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> createFamily({
    required String userId,
    required String name,
    required String tag,
    bool approvalRequired = true,
    String? logoKey,
  }) => _json(
    'POST',
    '/api/family/create',
    body: <String, dynamic>{
      'user_id': userId,
      'name': name,
      'tag': tag,
      'approval_required': approvalRequired,
      if (logoKey != null && logoKey.isNotEmpty) 'logo_key': logoKey,
    },
    returnErrorBody: true,
  );

  /// Sends a join request (approval family) or joins directly (open
  /// family). Returns both flags: [ok] means the server accepted the
  /// call, [joined] means the user is a member right now (Mr. Wrong,
  /// 2026-11-24: "Join button per touch kar ke family me id join bhi
  /// nhi ho rahi" — the old bool-only return hid the direct-join case,
  /// so both pages said "request sent" even when the user had joined).
  Future<({bool ok, bool joined})> requestFamilyJoin({
    required String userId,
    required String familyId,
  }) async {
    final value = await _json(
      'POST',
      '/api/family/join-request',
      body: <String, dynamic>{'user_id': userId, 'family_id': familyId},
      returnErrorBody: true,
    );
    return (ok: value?['ok'] == true, joined: value?['joined'] == true);
  }

  Future<bool> resolveFamilyJoin({
    required String userId,
    required String targetUserId,
    required bool approve,
  }) async {
    final value = await _json(
      'POST',
      '/api/family/join-request/resolve',
      body: <String, dynamic>{
        'user_id': userId,
        'target_user_id': targetUserId,
        'approve': approve,
      },
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<bool> setFamilyAdmin({
    required String userId,
    required String targetUserId,
    required bool admin,
  }) async {
    final value = await _json(
      'POST',
      '/api/family/admin',
      body: <String, dynamic>{
        'user_id': userId,
        'target_user_id': targetUserId,
        'admin': admin,
      },
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  /// Sets a family member's role (audit fix 2026-12-06): POST
  /// /api/family/set-role {familyId, userId, role} with
  /// role = admin | manager | member. Returns true only when the server
  /// confirms ok. NOTE: the Worker must implement /api/family/set-role;
  /// the members screen gates the buttons by the caller's own role.
  Future<bool> setFamilyRole({
    required String familyId,
    required String userId,
    required String role,
  }) async {
    final value = await _json(
      'POST',
      '/api/family/set-role',
      body: <String, dynamic>{
        'familyId': familyId,
        'userId': userId,
        'role': role,
      },
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<bool> removeFamilyMember({
    required String userId,
    required String targetUserId,
  }) async {
    final value = await _json(
      'POST',
      '/api/family/member/remove',
      body: <String, dynamic>{
        'user_id': userId,
        'target_user_id': targetUserId,
      },
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<bool> leaveFamily({required String userId}) async {
    final value = await _json(
      'POST',
      '/api/family/leave',
      body: <String, dynamic>{'user_id': userId},
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<Map<String, dynamic>?> updateFamilyNameTag({
    required String userId,
    String? name,
    String? tag,
  }) => _json(
    'POST',
    '/api/family/update',
    body: <String, dynamic>{
      'user_id': userId,
      if (name != null) 'name': name,
      if (tag != null) 'tag': tag,
    },
    returnErrorBody: true,
  );

  Future<bool> updateFamilyNotice({
    required String userId,
    required String notice,
  }) async {
    final value = await _json(
      'POST',
      '/api/family/notice',
      body: <String, dynamic>{'user_id': userId, 'notice': notice},
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> familyWalletTransfers({
    int limit = 100,
  }) async {
    final value = await _json(
      'GET',
      '/api/family/wallet/transfers?limit=$limit',
      returnErrorBody: true,
    );
    final rows = value?['transfers'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>?> sendFamilyCoins({
    required String receiverUserId,
    required int coins,
  }) => _json(
    'POST',
    '/api/family/wallet/send',
    returnErrorBody: true,
    body: <String, dynamic>{'receiver_user_id': receiverUserId, 'coins': coins},
  );

  /// Family detail page (Mr. Wrong, 2026-11-24): HOME tab — EXP card,
  /// rank, announcement, top members, member list, family room.
  Future<Map<String, dynamic>?> familyDetail({required String familyId}) =>
      _json(
        'GET',
        '/api/family/detail?family_id=${Uri.encodeQueryComponent(familyId)}',
        returnErrorBody: true,
      );

  /// Ranking of the Month (Mr. Wrong, 2026-11-24): Charm / Wealth /
  /// Active Star tabs inside one family.
  Future<Map<String, dynamic>?> familyMonthlyRanking({
    required String familyId,
    required String kind,
  }) => _json(
    'GET',
    '/api/family/monthly-ranking?family_id=${Uri.encodeQueryComponent(familyId)}&kind=${Uri.encodeQueryComponent(kind)}',
    returnErrorBody: true,
  );

  /// Family vault reward history (level-up + monthly top-10).
  Future<List<Map<String, dynamic>>> familyVault({
    required String familyId,
    int limit = 50,
  }) async {
    final value = await _json(
      'GET',
      '/api/family/vault?family_id=${Uri.encodeQueryComponent(familyId)}&limit=$limit',
      returnErrorBody: true,
    );
    final rows = value?['history'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  /// Family Trends feed (Mr. Wrong, 2026-11-24).
  Future<List<Map<String, dynamic>>> familyTrends({
    required String familyId,
    int limit = 50,
  }) async {
    final value = await _json(
      'GET',
      '/api/family/trends?family_id=${Uri.encodeQueryComponent(familyId)}&limit=$limit',
      returnErrorBody: true,
    );
    final rows = value?['posts'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>?> createFamilyTrendPost({
    required String userId,
    required String text,
  }) => _json(
    'POST',
    '/api/family/trends/post',
    body: <String, dynamic>{'user_id': userId, 'text': text},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> likeFamilyTrendPost({
    required String userId,
    required String postId,
  }) => _json(
    'POST',
    '/api/family/trends/like',
    body: <String, dynamic>{'user_id': userId, 'post_id': postId},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> commentFamilyTrendPost({
    required String userId,
    required String postId,
    required String text,
  }) => _json(
    'POST',
    '/api/family/trends/comment',
    body: <String, dynamic>{'user_id': userId, 'post_id': postId, 'text': text},
    returnErrorBody: true,
  );

  Future<List<Map<String, dynamic>>> familyTrendComments({
    required String postId,
  }) async {
    final value = await _json(
      'GET',
      '/api/family/trends/comments?post_id=${Uri.encodeQueryComponent(postId)}',
      returnErrorBody: true,
    );
    final rows = value?['comments'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  /// Family Weekly Rewards (Mr. Wrong, 2026-11-24): this week's
  /// gifting, tiers, and the This/Last period member rankings.
  Future<Map<String, dynamic>?> familyWeekly({required String familyId}) =>
      _json(
        'GET',
        '/api/family/weekly?family_id=${Uri.encodeQueryComponent(familyId)}',
        returnErrorBody: true,
      );

  Future<Map<String, dynamic>?> cpState({required String userId}) => _json(
    'GET',
    '/api/cp?user_id=${Uri.encodeQueryComponent(userId)}',
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> cpRequest({
    required String userId,
    required String targetUserId,
  }) => _json(
    'POST',
    '/api/cp/request',
    body: <String, dynamic>{'user_id': userId, 'target_user_id': targetUserId},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> cpRespond({
    required String userId,
    required bool accept,
  }) => _json(
    'POST',
    '/api/cp/respond',
    body: <String, dynamic>{'user_id': userId, 'accept': accept},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> cpDisconnectRequest({required String userId}) =>
      _json(
        'POST',
        '/api/cp/disconnect/request',
        body: <String, dynamic>{'user_id': userId},
        returnErrorBody: true,
      );

  Future<Map<String, dynamic>?> cpDisconnectRespond({
    required String userId,
    required bool accept,
  }) => _json(
    'POST',
    '/api/cp/disconnect/respond',
    body: <String, dynamic>{'user_id': userId, 'accept': accept},
    returnErrorBody: true,
  );

  Future<Map<String, dynamic>?> cpHeartbeat({
    required String userId,
    required String action,
    String? choice,
  }) => _json(
    'POST',
    '/api/cp/heartbeat',
    body: <String, dynamic>{
      'user_id': userId,
      'action': action,
      if (choice != null) 'choice': choice,
    },
    returnErrorBody: true,
  );

  Future<bool> cpDisconnect({required String userId}) async {
    final value = await _json(
      'POST',
      '/api/cp/disconnect',
      body: <String, dynamic>{'user_id': userId},
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<Map<String, dynamic>?> cpSetRing({
    required String userId,
    String? ringId,
  }) => _json(
    'POST',
    '/api/cp/ring',
    body: <String, dynamic>{'user_id': userId, 'ring_id': ringId ?? ''},
    returnErrorBody: true,
  );

  Future<List<Map<String, dynamic>>> cpMemories({
    required String userId,
  }) async {
    final value = await _json(
      'GET',
      '/api/cp/memories?user_id=${Uri.encodeQueryComponent(userId)}',
    );
    final rows = value?['memories'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<bool> addCpMemory({
    required String userId,
    required String text,
  }) async {
    final value = await _json(
      'POST',
      '/api/cp/memories',
      body: <String, dynamic>{'user_id': userId, 'text': text},
      returnErrorBody: true,
    );
    return value?['ok'] == true;
  }

  Future<List<Map<String, dynamic>>> cpRanking() async {
    final value = await _json('GET', '/api/cp/ranking?limit=100');
    final rows = value?['ranking'];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Map<String, dynamic>?> inviteSummary({required String userId}) =>
      _json(
        'GET',
        '/api/invite/summary?user_id=${Uri.encodeQueryComponent(userId)}',
        returnErrorBody: true,
      );

  Future<Map<String, dynamic>?> bindInvitationCode({
    required String userId,
    required String invitationCode,
  }) => _json(
    'POST',
    '/api/invite/bind',
    body: <String, dynamic>{
      'user_id': userId,
      'invitation_code': invitationCode,
      // One device, one ID uses an invite code (Vinay, 2026-11-23):
      // the server rejects a second account binding from this device.
      if ((deviceKey?.trim() ?? '').isNotEmpty) 'device_key': deviceKey!.trim(),
    },
    returnErrorBody: true,
  );

  /// Withdraw referral dollars to a coin seller / merchant (worker:
  /// POST /api/invite/withdraw). One fresh idempotency key per attempt
  /// so a retry of the same attempt returns the original withdrawal
  /// instead of paying twice.
  Future<Map<String, dynamic>?> withdrawInviteDollars({
    required String userId,
    required String providerUserId,
    required int amountUsdCents,
  }) => _json(
    'POST',
    '/api/invite/withdraw',
    body: <String, dynamic>{
      'user_id': userId,
      'provider_user_id': providerUserId,
      'amount_usd_cents': amountUsdCents,
      'idempotency_key': _idempotencyKey(),
    },
    returnErrorBody: true,
  );

  // ---- Agency / BD / Host Phase 2 (worker: /hierarchy/*) ----
  // The server is the source of truth: roles, targets and settlement
  // balances are all computed in the Worker; the app only displays
  // them and sends the user's actions.

  /// Active hierarchy roles for the caller (host / agency / bd) plus
  /// pending invite / application counts. Returns null when offline.
  Future<Map<String, dynamic>?> hierarchyRoles() => _json(
    'GET',
    '/hierarchy/roles',
    returnErrorBody: true,
  );

  /// Role portal: real gift stats, target progress, members, parent
  /// and wallet / settlement balance for one active role. The server
  /// answers 400 ("role is not active") when the role is not held.
  Future<Map<String, dynamic>?> hierarchyPortal({
    required String role,
    int? fromMillis,
    int? toMillis,
  }) {
    final query = StringBuffer('/hierarchy/portal?role=${Uri.encodeQueryComponent(role)}');
    if (fromMillis != null) query.write('&from=$fromMillis');
    if (toMillis != null) query.write('&to=$toMillis');
    return _json('GET', query.toString(), returnErrorBody: true);
  }

  /// Pending role invitations sent to the caller.
  Future<List<Map<String, dynamic>>> hierarchyInvites() async {
    final value = await _json('GET', '/hierarchy/invites');
    final raw = value?['invites'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  /// Invite a user to become a Host (caller must be an Agency) or an
  /// Agency (caller must be a BD).
  Future<Map<String, dynamic>?> hierarchyInvite({
    required String targetUserId,
    required String role,
  }) => _json(
    'POST',
    '/hierarchy/invite',
    body: <String, dynamic>{
      'target_user_id': targetUserId,
      'role': role,
    },
    returnErrorBody: true,
  );

  /// Accept or decline a role invitation.
  Future<Map<String, dynamic>?> hierarchyInviteRespond({
    required String inviteId,
    required bool accept,
  }) => _json(
    'POST',
    '/hierarchy/invite/respond',
    body: <String, dynamic>{
      'invite_id': inviteId,
      'accept': accept,
    },
    returnErrorBody: true,
  );

  /// Update the contact info shown for one of the caller's roles.
  Future<Map<String, dynamic>?> hierarchyContact({
    required String role,
    required String contact,
  }) => _json(
    'POST',
    '/hierarchy/contact',
    body: <String, dynamic>{
      'role': role,
      'contact': contact,
    },
    returnErrorBody: true,
  );

  /// Create the caller's own Agency (also makes them a Host of it).
  Future<Map<String, dynamic>?> hierarchyAgencyCreate() => _json(
    'POST',
    '/hierarchy/agency/create',
    body: const <String, dynamic>{},
    returnErrorBody: true,
  );

  /// Apply to join an Agency as a Host. The Agency Owner approves.
  Future<Map<String, dynamic>?> hierarchyApply({
    required String agencyUserId,
  }) => _json(
    'POST',
    '/hierarchy/apply',
    body: <String, dynamic>{'agency_user_id': agencyUserId},
    returnErrorBody: true,
  );

  /// Pending Host applications to the caller's Agency.
  Future<List<Map<String, dynamic>>> hierarchyApplications() async {
    final value = await _json('GET', '/hierarchy/applications');
    final raw = value?['applications'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  /// Approve or reject a Host application to the caller's Agency.
  Future<Map<String, dynamic>?> hierarchyApplicationRespond({
    required String applicationId,
    required bool accept,
  }) => _json(
    'POST',
    '/hierarchy/application/respond',
    body: <String, dynamic>{
      'application_id': applicationId,
      'accept': accept,
    },
    returnErrorBody: true,
  );

  /// Send a leave request as a Host (Correction 17): the 1st request
  /// gives the Agency Owner 15 days to remove the Host; after 15 days
  /// a 2nd request enables force exit. Returns the leave request state.
  Future<Map<String, dynamic>?> hierarchyLeave() => _json(
    'POST',
    '/hierarchy/leave',
    body: const <String, dynamic>{'role': 'host'},
    returnErrorBody: true,
  );

  /// Pending leave requests for the caller's Agency (agency owner).
  Future<List<Map<String, dynamic>>> hierarchyLeaveRequests() async {
    final value = await _json('GET', '/hierarchy/leave/requests');
    final raw = value?['leave_requests'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  /// Force exit after the 2nd leave request (Correction 17): the Host
  /// is removed and ALL diamonds auto-exchange to coins at 50%.
  Future<Map<String, dynamic>?> hierarchyForceExit() => _json(
    'POST',
    '/hierarchy/leave/force-exit',
    body: const <String, dynamic>{},
    returnErrorBody: true,
  );

  /// Remove a Host from the caller's own Agency (Correction 25): only
  /// on the 1st or 16th of the month (UTC); other days the server
  /// rejects. Owner-panel removal is separate and unrestricted.
  Future<Map<String, dynamic>?> hierarchyRemoveHost({required String hostUserId}) => _json(
    'POST',
    '/hierarchy/host/remove',
    body: <String, dynamic>{'host_user_id': hostUserId},
    returnErrorBody: true,
  );

  /// Coin sellers / merchants that can receive a settlement transfer.
  Future<Map<String, dynamic>?> settlementRecipients({String query = ''}) =>
      _json(
        'GET',
        '/wallet/settlement/recipients?q=${Uri.encodeQueryComponent(query)}',
        returnErrorBody: true,
      );

  /// Transfer settlement dollars (min $3, all roles — enforced server-side)
  /// to a coin seller / merchant.
  Future<Map<String, dynamic>?> settlementTransfer({
    required String recipientUserId,
    required int usdCents,
    required String senderRole,
    String recipientRole = '',
  }) => _json(
    'POST',
    '/wallet/settlement/transfer',
    body: <String, dynamic>{
      'recipient_user_id': recipientUserId,
      'usd_cents': usdCents,
      'sender_role': senderRole,
      if (recipientRole.isNotEmpty) 'recipient_role': recipientRole,
    },
    returnErrorBody: true,
  );

  /// The caller's past settlement transfers for one role.
  Future<List<Map<String, dynamic>>> settlementTransfers({
    required String role,
  }) async {
    final value = await _json(
      'GET',
      '/wallet/settlement/transfers?role=${Uri.encodeQueryComponent(role)}',
    );
    final raw = value?['transfers'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }
}
