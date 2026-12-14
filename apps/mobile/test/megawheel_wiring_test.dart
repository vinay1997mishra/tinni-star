import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/h5/h5_page.dart';
import 'package:tinnistar/infra/backend_api.dart';

void main() {
  test('megawheel page loads direct from tinni prefix with its title', () {
    expect(H5Urls.isDirectGcs(H5Page.megaWheel), isTrue);
    expect(H5Urls.keyFor(H5Page.megaWheel), 'tinni/megawheel.html');
    expect(H5Urls.titleFor(H5Page.megaWheel), 'Mega Wheel');
    expect(
      H5Urls.urlFor(H5Page.megaWheel),
      startsWith(
        'https://storage.googleapis.com/darkvibex-h5/tinni/megawheel.html?t=',
      ),
    );
    expect(BackendApi.appId, 'tinni');
  });

  test('megawheel api paths and bridge actions are wired', () {
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, contains("'/api/games/megawheel/state'"));
    expect(api, contains("'/api/games/megawheel/spin'"));
    expect(api, contains("'/api/games/megawheel/my-spins'"));
    expect(api, contains("'amount': amount, 'request_id': requestId"));

    final h5 = File('lib/h5/h5_page.dart').readAsStringSync();
    expect(h5, contains('megaWheelState()'));
    expect(h5, contains('megaWheelSpin('));
    expect(h5, contains('megaWheelMySpins()'));
    expect(h5, contains("case 'state':"));
    expect(h5, contains("case 'spin':"));
    expect(h5, contains("case 'my_spins':"));
    expect(h5, contains("case 'balance':"));
    expect(h5, contains("case 'open_recharge':"));
    // Recharge direct bottom-sheet se khulta hai, full page nahi.
    expect(h5, contains('NavGuard.showSheet<void>('));
    expect(h5, contains('RechargeScreen(state: state)'));
    // Lucky 777 wiring bhi salamat hai (regression nahi).
    expect(h5, contains('lucky777State()'));
    expect(h5, contains('lucky777Spin('));
  });

  test('megawheel entry sits after lucky777 in games and room lists', () {
    final games = File('lib/screens/games_screen.dart').readAsStringSync();
    expect(games, contains("Key('open-megawheel')"));
    expect(games, contains("'MEGA WHEEL'"));
    expect(
      games.indexOf("Key('open-aviator')"),
      lessThan(games.indexOf("Key('open-lucky777')")),
    );
    expect(
      games.indexOf("Key('open-lucky777')"),
      lessThan(games.indexOf("Key('open-megawheel')")),
    );

    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(
      room,
      contains("onMegaWheel: () => Navigator.pop(context, 'megawheel')"),
    );
    expect(room, contains('_overlayGamePage = H5Page.megaWheel'));

    final gameRoom = File('lib/screens/game_room_screen.dart')
        .readAsStringSync();
    expect(gameRoom, contains("Key('game-room-play-megawheel')"));
    expect(gameRoom, contains('H5Page.megaWheel'));
    expect(
      gameRoom.indexOf("Key('game-room-play-lucky777')"),
      lessThan(gameRoom.indexOf("Key('game-room-play-megawheel')")),
    );
  });

  test('megawheel spin post is idempotent, reads are not money posts', () {
    expect(BackendApi.isMoneyPath('/api/games/megawheel/spin'), isTrue);
    expect(BackendApi.isMoneyPath('/api/games/megawheel/state'), isFalse);
    expect(BackendApi.isMoneyPath('/api/games/megawheel/my-spins'), isFalse);
    expect(BackendApi.isMoneyPath('/api/games/lucky777/spin'), isTrue);
  });
}
