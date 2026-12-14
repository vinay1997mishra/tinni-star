import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/h5/h5_page.dart';
import 'package:tinnistar/infra/backend_api.dart';

void main() {
  test('dragontiger page loads direct from tinni prefix with its title', () {
    expect(H5Urls.isDirectGcs(H5Page.dragonTiger), isTrue);
    expect(H5Urls.keyFor(H5Page.dragonTiger), 'tinni/dragontiger.html');
    expect(H5Urls.titleFor(H5Page.dragonTiger), 'Dragon Tiger');
    expect(
      H5Urls.urlFor(H5Page.dragonTiger),
      startsWith(
        'https://storage.googleapis.com/darkvibex-h5/tinni/dragontiger.html?t=',
      ),
    );
    expect(BackendApi.appId, 'tinni');
  });

  test('dragontiger api paths and bridge actions are wired', () {
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, contains("'/api/games/dragontiger/state'"));
    expect(api, contains("'/api/games/dragontiger/deal'"));
    expect(api, contains("'/api/games/dragontiger/my-deals'"));
    expect(api, contains("'amount': amount,"));
    expect(api, contains("'choice': choice,"));
    expect(api, contains("'request_id': requestId,"));

    final h5 = File('lib/h5/h5_page.dart').readAsStringSync();
    expect(h5, contains('dragonTigerState()'));
    expect(h5, contains('dragonTigerDeal('));
    expect(h5, contains('dragonTigerMyDeals()'));
    expect(h5, contains("case 'state':"));
    expect(h5, contains("case 'deal':"));
    expect(h5, contains("case 'my_deals':"));
    expect(h5, contains("case 'balance':"));
    expect(h5, contains("case 'open_recharge':"));
    expect(h5, contains('dealAmount < 200'));
    expect(h5, contains('NavGuard.showSheet<void>('));
    expect(h5, contains('RechargeScreen(state: state)'));
    expect(h5, contains('megaWheelState()'));
    expect(h5, contains('megaWheelSpin('));
    expect(h5, contains('lucky777State()'));
    expect(h5, contains('lucky777Spin('));
  });

  test('dragontiger entry sits after megawheel in games and room lists', () {
    final games = File('lib/screens/games_screen.dart').readAsStringSync();
    expect(games, contains("Key('open-dragontiger')"));
    expect(games, contains("'DRAGON TIGER'"));
    expect(
      games.indexOf("Key('open-megawheel')"),
      lessThan(games.indexOf("Key('open-dragontiger')")),
    );

    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(
      room,
      contains("onDragonTiger: () => Navigator.pop(context, 'dragontiger')"),
    );
    expect(room, contains('_overlayGamePage = H5Page.dragonTiger'));

    final gameRoom = File('lib/screens/game_room_screen.dart')
        .readAsStringSync();
    expect(gameRoom, contains("Key('game-room-play-dragontiger')"));
    expect(gameRoom, contains('H5Page.dragonTiger'));
    expect(
      gameRoom.indexOf("Key('game-room-play-megawheel')"),
      lessThan(gameRoom.indexOf("Key('game-room-play-dragontiger')")),
    );
  });

  test('dragontiger deal post is idempotent, reads are not money posts', () {
    expect(BackendApi.isMoneyPath('/api/games/dragontiger/deal'), isTrue);
    expect(BackendApi.isMoneyPath('/api/games/dragontiger/state'), isFalse);
    expect(BackendApi.isMoneyPath('/api/games/dragontiger/my-deals'), isFalse);
    expect(BackendApi.isMoneyPath('/api/games/megawheel/spin'), isTrue);
    expect(BackendApi.isMoneyPath('/api/games/lucky777/spin'), isTrue);
  });
}
