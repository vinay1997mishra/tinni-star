import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'backend_api.dart';
import 'backend_http.dart';

/// Disk cache for gift + game media (Tinni, 2026-12-07): once a file is
/// downloaded it lives on the phone disk permanently, so the Gift Box and
/// the games show it instantly with no server round-trip and no loading
/// spinner. Rule (Mr. Wrong, 2026-12-07): only the media the user sees
/// (automatic show) or touches is downloaded — never everything at once;
/// a downloaded file is never fetched again. Video and GLB stay
/// network-based for gifts; game kiss videos play from the disk file
/// once downloaded (see _KissVideo). SVGA uses flutter_svga's own cache
/// (see main.dart) plus a permanent copy on touch.
class GiftMediaCache {
  GiftMediaCache._();
  static final GiftMediaCache instance = GiftMediaCache._();

  static HttpClient? _client;
  static HttpClient get _httpClient => _client ??= HttpClient();

  Directory? _giftDir;
  Directory? _gameDir;
  final Map<String, File> _knownFiles = <String, File>{};
  final Map<String, Future<File?>> _inFlight = <String, Future<File?>>{};

  /// Already-downloaded file known in memory: returns synchronously so
  /// a cached gift tile paints on the first frame, no blank flash.
  File? knownFileForKey(String key) => _knownFiles['k:${key.trim()}'];
  File? knownFileForUrl(String url) => _knownFiles['u:${url.trim()}'];

  Future<Directory> _dirFor(String name, Directory? cached) async {
    if (cached != null) return cached;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/$name');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _giftMediaDir() async {
    _giftDir ??= await _dirFor('gift_media', _giftDir);
    return _giftDir!;
  }

  Future<Directory> _gameMediaDir() async {
    _gameDir ??= await _dirFor('game_media', _gameDir);
    return _gameDir!;
  }

  /// File name for an R2 key. Keys are unique, so the sanitized key is a
  /// unique file name; the extension is kept so image decoders see it.
  String fileNameForKey(String key) =>
      key.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  /// File name for a direct URL (game media): FNV-1a hash of the URL plus
  /// the original extension, so the decoder still sees the file type.
  /// No new package needed — the hash is a few lines, deterministic per
  /// URL, and unique across the small game-media set.
  String fileNameForUrl(String url) {
    var hash = 0xcbf29ce484222325;
    for (final byte in utf8.encode(url)) {
      hash ^= byte;
      hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    final uri = Uri.tryParse(url);
    final path = uri?.path ?? url;
    final dot = path.lastIndexOf('.');
    final ext = dot >= 0 && path.length - dot <= 6
        ? path.substring(dot)
        : '';
    return '${hash.toRadixString(16)}$ext';
  }

  /// A cached file is valid only when it exists and is not empty — a
  /// zero-byte file means an interrupted download, so it is re-fetched.
  Future<File?> _validFile(File file) async {
    try {
      if (await file.exists() && await file.length() > 0) return file;
    } catch (_) {}
    return null;
  }

  /// Download [url] into [file] (via a temp file, then rename, so a
  /// killed download never leaves a corrupt file behind). Null on failure.
  Future<File?> _download(
    String url,
    File file, {
    Map<String, String>? headers,
  }) async {
    try {
      final uri = Uri.parse(url);
      final request =
          await _httpClient.getUrl(uri).timeout(backendRequestTimeout);
      // The public asset bucket rejects any Authorization header
      // (401, verified 2026-12-14): session headers go only to our
      // own backend, never to the bucket host. This was why every
      // gift thumb failed and the box stayed blank.
      final isPublicBucket = uri.host == 'storage.googleapis.com';
      headers?.forEach((name, value) {
        if (isPublicBucket &&
            name.toLowerCase() == HttpHeaders.authorizationHeader) {
          return;
        }
        request.headers.set(name, value);
      });
      request.headers.set('x-app-id', BackendApi.appId);
      final response = await request.close().timeout(backendRequestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      // Body wait is bounded too: a stalled stream used to hang the
      // tile download forever with no error and no retry.
      final bytes = await consolidateHttpClientResponseBytes(response)
          .timeout(backendRequestTimeout);
      if (bytes.isEmpty) return null;
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// Cached file for [key], downloading it first if missing. Null when the
  /// key is empty or the download fails — the caller shows the emoji
  /// fallback in that case, never a spinner.
  Future<File?> fileFor(BackendApi backend, String key,
      {bool fullSize = false}) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return Future<File?>.value(null);
    final cacheKey = fullSize ? 'kf:$trimmed' : 'k:$trimmed';
    final known = _knownFiles[cacheKey];
    if (known != null) return Future<File?>.value(known);
    // Coalesce: many tiles asking for the same file share one download.
    return _inFlight.putIfAbsent(cacheKey, () async {
      try {
        final dir = await _giftMediaDir();
        final file = File(
            '${dir.path}/${fileNameForKey(trimmed)}${fullSize ? '' : '.thumb.webp'}');
        var result = await _validFile(file);
        if (result == null && !fullSize) {
          // 256px thumb (~30KB) instead of the ~2MB tile PNG, so the
          // gift box never sits blank on first open (2026-12-14).
          // One retry: a single dropped download must not leave the
          // tile blank until the box is reopened.
          result = await _download(
            backend.giftThumbUrl(trimmed),
            file,
            headers: backend.fileHeaders,
          );
          if (result == null) {
            await Future<void>.delayed(const Duration(milliseconds: 600));
            result = await _download(
              backend.giftThumbUrl(trimmed),
              file,
              headers: backend.fileHeaders,
            );
          }
        }
        result ??= await _download(
          backend.fileUrl(trimmed),
          file,
          headers: backend.fileHeaders,
        );
        if (result != null) _knownFiles[cacheKey] = result;
        return result;
      } catch (_) {
        return null;
      } finally {
        _inFlight.remove(cacheKey);
      }
    });
  }

  /// Cached file for a direct URL (game media: background, girl stills,
  /// kiss videos), downloading it first if missing. The file lives in
  /// the phone storage permanently — a later call returns it from disk
  /// and never downloads again.
  Future<File?> fileForUrl(String url, {Map<String, String>? headers}) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return Future<File?>.value(null);
    final known = _knownFiles['u:$trimmed'];
    if (known != null) return Future<File?>.value(known);
    return _inFlight.putIfAbsent('u:$trimmed', () async {
      try {
        final dir = await _gameMediaDir();
        final file = File('${dir.path}/${fileNameForUrl(trimmed)}');
        final cached = await _validFile(file);
        final result =
            cached ?? await _download(trimmed, file, headers: headers);
        if (result != null) _knownFiles['u:$trimmed'] = result;
        return result;
      } catch (_) {
        return null;
      } finally {
        _inFlight.remove('u:$trimmed');
      }
    });
  }

  /// The disk file for [url] when it was already downloaded, null
  /// otherwise. Never downloads — use it to decide whether to play a
  /// video from disk or stream it while the permanent copy downloads.
  Future<File?> cachedFileForUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    try {
      final dir = await _gameMediaDir();
      return await _validFile(File('${dir.path}/${fileNameForUrl(trimmed)}'));
    } catch (_) {
      return null;
    }
  }
}
