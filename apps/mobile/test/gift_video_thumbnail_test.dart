import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('gift categories are available in every mobile gift picker', () {
    final festival = File('lib/screens/gifts_screen.dart').readAsStringSync();
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    final preview =
        File('lib/widgets/gift_media_preview.dart').readAsStringSync();
    final pubspec = File('pubspec.yaml').readAsStringSync();

    expect(pubspec, contains('video_player:'));
    expect(festival, contains("gift['video_key']"));
    expect(festival, contains("gift['asset_key']"));
    // Disk cache (Tinni, 2026-12-07): tiles render from the phone disk
    // (Image.file via GiftMediaCache) instead of Image.network — the first
    // download still comes from the backend file URL, in gift_media_cache.
    final mediaCache =
        File('lib/infra/gift_media_cache.dart').readAsStringSync();
    expect(preview, contains('Image.file('));
    expect(preview, contains('GiftMediaCache'));
    expect(preview, contains('fileFor('));
    expect(mediaCache, contains('backend.fileUrl('));
    // Instant thumb (2026-12-14): tile thumb streams from this app's
    // own bucket prefix while the disk copy downloads, with no auth
    // header to the bucket host; a committed GCloud gift send maps
    // onto the fields the room reads.
    expect(preview, contains('Image.network'));
    expect(preview, contains('giftThumbUrl'));
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, contains('assetBase'));
    expect(api, contains('/gifts/thumb/'));
    expect(api, contains('normalizeGiftSendResult'));
    expect(api, contains('sender_coin_balance'));
    expect(mediaCache, contains('storage.googleapis.com'));
    // Transparent gift fix (2026-12-14): thumb -> full swap never
    // blanks (gapless), a continuous combo repeat to the same
    // receivers restarts the flight instead of coalescing into the
    // fade, and the gift stays opaque until the last 8% of flight.
    expect(preview, contains('gaplessPlayback: true'));
    expect(
      room,
      contains('ids.any((id) => !activeGiftReceiverIds.contains(id))'),
    );
    expect(room, contains('flight < .92'));
    expect(festival, contains('GiftMediaPreview('));
    // CP + Country categories are gone (Tinni, 2026-12-07): the 384 old
    // gifts were permanently removed, so the pickers only list the four
    // remaining categories.
    for (final category in [
      'Normal',
      'Lucky',
      'Luxury',
      'Backpack',
    ]) {
      expect(
        festival,
        contains("'$category'"),
        reason: '$category category should be available in the mobile gift grid',
      );
      expect(
        room,
        contains("'$category'"),
        reason: '$category category should be available in the room gift picker',
      );
    }
    expect(room, contains("item['video_key']"));
    expect(room, contains('GiftMediaPreview('));
    expect(preview, contains('VideoPlayerController.networkUrl'));
    expect(preview, contains('widget.assetKey.trim().isNotEmpty ?'));
    expect(
      preview.indexOf('final assetKey = widget.assetKey.trim();'),
      lessThan(preview.indexOf('if (_videoReady')),
    );
    expect(preview, contains('Image.file('));
    expect(preview, contains('setLooping(false)'));
    expect(preview, contains('setVolume(0)'));
    expect(preview, contains('controller.play()'));
  });
}
