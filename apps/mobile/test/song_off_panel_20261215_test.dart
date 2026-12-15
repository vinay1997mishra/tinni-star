import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final room = File('lib/screens/room_screen.dart').readAsStringSync();

  test('song panel continue nahi dikhta, BGM touch par show hota hai', () {
    // Panel sirf tab dikhe jab BGM touch se show kiya gaya ho.
    expect(room, contains('bool _musicBarVisible = false;'));
    expect(
      room,
      contains('if (roomMusic.current != null && _musicBarVisible)'),
    );
    // BGM touch + song chal raha ho = chota panel turant show.
    final show = room.substring(
      room.indexOf('Future<void> _showRoomMusic()'),
      room.indexOf('Future<void> _stopRoomSong()'),
    );
    expect(show, contains('if (roomMusic.current != null)'));
    expect(show, contains('setState(() => _musicBarVisible = true)'));
  });

  test('back karne par panel hat jata hai, song bajta rehta hai', () {
    final pop = room.substring(room.indexOf('onPopInvokedWithResult'));
    expect(
      pop.substring(0, 600),
      contains('if (_musicBarVisible && roomMusic.current != null)'),
    );
    expect(
      pop.substring(0, 600),
      contains('setState(() => _musicBarVisible = false)'),
    );
    // Playlist sheet band (back) hone par bhi panel hat jaye.
    expect(room, contains('if (mounted && _musicBarVisible)'));
  });

  test('song off option panel aur playlist dono me hai', () {
    expect(room, contains("key: const Key('room-music-stop')"));
    expect(room, contains("tooltip: 'Song off'"));
    expect(room, contains("key: const Key('bgm-song-off')"));
    final stop = room.substring(
      room.indexOf('Future<void> _stopRoomSong()'),
      room.indexOf('Future<void> _openBgmPlaylist()'),
    );
    expect(stop, contains('await roomMusic.stopRoomPlayback();'));
    expect(stop, contains('setState(() => _musicBarVisible = false)'));
  });

  test('panel ke bahar upar touch karne par panel gayab', () {
    expect(room, contains("key: const Key('room-music-outside-dismiss')"));
    final dismiss = room.substring(
      room.indexOf('room-music-outside-dismiss') - 400,
      room.indexOf('room-music-outside-dismiss') + 300,
    );
    expect(dismiss, contains('_musicBarVisible'));
    expect(dismiss, contains('onTap: () => setState'));
  });

  test('LP pouch events ke niche, touch par sirf Open, coins auto add', () {
    expect(room, contains("key: const Key('room-lp-pouch')"));
    expect(room, contains("key: const Key('room-lp-open')"));
    expect(room, contains("'OPEN',"));
    // Open screen ke beech me popup me aata hai.
    expect(room, contains('Future<void> _showLpOpenPopup()'));
    expect(room, contains('barrierDismissible: true'));
    // Pouch events banner ke baad aata hai (events ke niche).
    expect(
      room.indexOf('roomEventsBanners'),
      lessThan(room.indexOf('room-lp-pouch')),
    );
    final claim = room.substring(
      room.indexOf('Future<void> _claimRoomLpFromPouch()'),
      room.indexOf('final RoomForegroundServiceBridge'),
    );
    expect(claim, contains('claimRoomLuckyPouch'));
    expect(claim, contains('setCoinBalance(balance)'));
    expect(claim, contains('widget.state.coins + amount'));
    expect(claim, contains('_lpClaiming'));
  });

  test('screen par kahin bhi bahar touch panel gayab, andar nahi', () {
    expect(room, contains('onPointerDown: (event)'));
    expect(room, contains('_musicBarKey'));
    expect(room, contains('box.size.contains(local)'));
  });

  test('v6: luxury pouch art + symbol-only BGM panel, koi text nahi', () {
    expect(room, contains('class _LpPouchArt'));
    expect(room, contains('class _LpPouchPainter'));
    expect(room, contains("'Lucky Pocket'"));
    final panel = room.substring(
      room.indexOf('class _RoomMusicPlayerBar'),
      room.indexOf('class _LpPouchArt'),
    );
    expect(panel, contains("key: const Key('room-music-pause')"));
    expect(panel, contains("key: const Key('room-music-next')"));
    expect(panel, contains("key: const Key('room-music-stop')"));
    expect(panel, contains('Icons.pause_rounded'));
    expect(panel, contains('Icons.skip_next_rounded'));
    expect(panel, contains('Icons.stop_rounded'));
    // Panel me koi text nahi: na naam, na slider, na label.
    expect(panel.contains('Text('), isFalse);
    expect(panel.contains('Slider('), isFalse);
    expect(panel.contains('song.title'), isFalse);
  });
}
