import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'backend_api.dart';
import 'backend_http.dart';

/// Disk cache for gift tile images (Tinni, 2026-12-07): once a gift tile
/// PNG is downloaded it lives on the phone disk, so the Gift Box shows it
/// instantly with no server round-trip and no loading spinner. Only the
/// tile PNG is cached; video and GLB stay network-based, and SVGA uses
/// flutter_svga's own cache (see main.dart).
class GiftMediaCache {
  GiftMediaCache._();
  static final GiftMediaCache instance = GiftMediaCache._();

  static HttpClient? _client;
  static HttpClient get _httpClient => _client ??= HttpClient();

  Directory? _dir;

  Future<Directory> _giftDir() async {
    final cached = _dir;
    if (cached != null) return cached;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/gift_media');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  /// File name for an R2 key. Keys are unique, so the sanitized key is a
  /// unique file name; the extension is kept so image decoders see it.
  String fileNameForKey(String key) =>
      key.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  /// Cached file for [key], downloading it first if missing. Null when the
  /// key is empty or the download fails — the caller shows the emoji
  /// fallback in that case, never a spinner.
  Future<File?> fileFor(BackendApi backend, String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return null;
    try {
      final dir = await _giftDir();
      final file = File('${dir.path}/${fileNameForKey(trimmed)}');
      if (await file.exists()) return file;
      final request = await _httpClient
          .getUrl(Uri.parse(backend.fileUrl(trimmed)))
          .timeout(backendRequestTimeout);
      backend.fileHeaders.forEach(request.headers.set);
      final response =
          await request.close().timeout(backendRequestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final bytes = await consolidateHttpClientResponseBytes(response);
      if (bytes.isEmpty) return null;
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// Download only the tiles that are not cached yet. Fire-and-forget.
  Future<void> prefetchMissing(BackendApi backend, Iterable<String> keys) async {
    for (final key in keys) {
      await fileFor(backend, key);
    }
  }

  /// Delete cached files whose key is no longer in the catalog.
  Future<void> pruneOrphans(Set<String> keepKeys) async {
    try {
      final dir = await _giftDir();
      final keep = keepKeys.map(fileNameForKey).toSet();
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = entity.path.split('/').last;
          if (!keep.contains(name)) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }
}
