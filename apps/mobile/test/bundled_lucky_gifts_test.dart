// Bundled Lucky gifts (Mr. Wrong, 2026-12-18): Lucky gift app
// ke andar, turant dikhe, server wait nahi. Bade Normal gift
// server se hi aayenge, naye server gift band nahi honge.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/infra/bundled_lucky_gifts.dart';

void main() {
  test('65 Lucky gift bundled, art file app me maujood', () {
    expect(bundledLuckyGifts.length, 65);
    final ids = <String>{};
    for (final gift in bundledLuckyGifts) {
      expect(gift['category'], 'lucky');
      expect(ids.add(gift['id'] as String), isTrue);
      final local = gift['local_asset'] as String;
      expect(local, startsWith('assets/gifts/lucky/'));
      expect(File(local).existsSync(), isTrue, reason: local);
      expect(File(local).lengthSync(), greaterThan(0));
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/gifts/lucky/'));
  });

  test('bundled art sirf Lucky ki, bade Normal server se', () {
    expect(
      bundledLuckyAssetFor('gifts/glass/cherry.png'),
      'assets/gifts/lucky/cherry.webp',
    );
    expect(bundledLuckyAssetFor('gifts/normal-3d/rose.png'), isNull);
    expect(bundledLuckyAssetFor(''), isNull);
  });

  test('merge: bundled pehle turant, server naye gift baad me', () {
    // Server khali (first open / server fail): Lucky phir bhi pura.
    final onlyBundled = mergeGiftCatalog(const []);
    expect(onlyBundled.length, 65);
    expect(onlyBundled.first['category'], 'lucky');

    final merged = mergeGiftCatalog([
      <String, dynamic>{
        'id': 'glass-cherry',
        'name': 'Cherry',
        'coin_cost': 12,
        'category': 'lucky',
        'asset_key': 'gifts/glass/cherry.png',
      },
      <String, dynamic>{
        'id': 'big-normal',
        'name': 'Big Normal',
        'coin_cost': 900000,
        'category': 'normal',
        'asset_key': 'gifts/normal-3d/big-normal.png',
      },
      <String, dynamic>{
        'id': 'new-server-gift',
        'name': 'New Server Gift',
        'coin_cost': 500,
        'category': 'normal',
        'asset_key': 'gifts/normal-3d/new-server-gift.png',
      },
    ]);
    // 65 bundled + 2 server-only, koi duplicate nahi.
    expect(merged.length, 67);
    expect(merged.map((g) => g['id']).toSet().length, 67);
    // Bundled pehle, server-only baad me server order me.
    expect(merged[65]['id'], 'big-normal');
    expect(merged[66]['id'], 'new-server-gift');
    // Server price jeet ti hai, bundled art rehti hai.
    final cherry = merged.firstWhere((g) => g['id'] == 'glass-cherry');
    expect(cherry['coin_cost'], 12);
    expect(cherry['local_asset'], 'assets/gifts/lucky/cherry.webp');
  });

  test('catalog server wait nahi karta, tile bundled se turant', () {
    final backend = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(backend, contains('mergeGiftCatalog(cached'));
    expect(backend, contains('_refreshCatalogInBackground(userId)'));
    final preview = File(
      'lib/widgets/gift_media_preview.dart',
    ).readAsStringSync();
    expect(preview, contains('bundledLuckyAssetFor(widget.assetKey)'));
    expect(preview, contains('Image.asset(bundled'));
  });
}
