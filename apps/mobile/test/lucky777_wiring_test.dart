import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/h5/h5_page.dart';
import 'package:tinnistar/infra/backend_api.dart';

void main() {
  test('lucky777 page loads direct from tinni prefix with its title', () {
    expect(H5Urls.isDirectGcs(H5Page.lucky777), isTrue);
    expect(H5Urls.keyFor(H5Page.lucky777), 'tinni/lucky777.html');
    expect(H5Urls.titleFor(H5Page.lucky777), 'Lucky 777');
    expect(
      H5Urls.urlFor(H5Page.lucky777),
      startsWith(
        'https://storage.googleapis.com/darkvibex-h5/tinni/lucky777.html?t=',
      ),
    );
    expect(BackendApi.appId, 'tinni');
  });

  test('lucky777 api paths and bridge actions are wired', () {
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, contains("'/api/games/lucky777/state'"));
    expect(api, contains("'/api/games/lucky777/spin'"));
    expect(api, contains("'/api/games/lucky777/my-spins'"));
    expect(api, contains("'amount': amount, 'request_id': requestId"));

    final h5 = File('lib/h5/h5_page.dart').readAsStringSync();
    expect(h5, contains('lucky777State()'));
    expect(h5, contains('lucky777Spin('));
    expect(h5, contains('lucky777MySpins()'));
    expect(h5, contains("case 'state':"));
    expect(h5, contains("case 'spin':"));
    expect(h5, contains("case 'my_spins':"));
    expect(h5, contains("case 'open_recharge':"));
    // Recharge direct bottom-sheet se khulta hai, full page nahi.
    expect(h5, contains('NavGuard.showSheet<void>('));
    expect(h5, contains('RechargeScreen(state: state)'));
  });

  test('lucky777 entry sits after aviator in games and room lists', () {
    final games = File('lib/screens/games_screen.dart').readAsStringSync();
    expect(games, contains("Key('open-lucky777')"));
    expect(games, contains("'LUCKY 777'"));
    expect(
      games.indexOf("Key('open-aviator')"),
      lessThan(games.indexOf("Key('open-lucky777')")),
    );

    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(
      room,
      contains("onLucky777: () => Navigator.pop(context, 'lucky777')"),
    );
    expect(room, contains('_overlayGamePage = H5Page.lucky777'));

    final gameRoom = File('lib/screens/game_room_screen.dart')
        .readAsStringSync();
    expect(gameRoom, contains("Key('game-room-play-lucky777')"));
    expect(gameRoom, contains('H5Page.lucky777'));
    expect(
      gameRoom.indexOf("Key('game-room-play-aviator')"),
      lessThan(gameRoom.indexOf("Key('game-room-play-lucky777')")),
    );
  });

  test('lucky777 spin post is idempotent, reads are not money posts', () {
    expect(BackendApi.isMoneyPath('/api/games/lucky777/spin'), isTrue);
    expect(BackendApi.isMoneyPath('/api/games/lucky777/state'), isFalse);
    expect(BackendApi.isMoneyPath('/api/games/lucky777/my-spins'), isFalse);
  });
}
