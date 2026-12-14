import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/h5/h5_page.dart';

void main() {
  test('greedy girl loads the new tinni H5 copy direct from GCS', () {
    expect(H5Urls.isDirectGcs(H5Page.greedyGirl), isTrue);
    expect(H5Urls.keyFor(H5Page.greedyGirl), 'tinni/greedy-girl.html');
    expect(
      H5Urls.urlFor(H5Page.greedyGirl),
      startsWith(
        'https://storage.googleapis.com/darkvibex-h5/tinni/greedy-girl.html?t=',
      ),
    );
    final h5 = File('lib/h5/h5_page.dart').readAsStringSync();
    expect(h5, contains('widget.page == H5Page.greedyGirl'));
  });

  test('games list opens greedy H5, not the old native screen', () {
    final games = File('lib/screens/games_screen.dart').readAsStringSync();
    expect(games, contains('_openGreedyGirl'));
    expect(games, contains('H5Page.greedyGirl'));
    expect(games, isNot(contains('showGreedyGirl')));
    expect(games, isNot(contains('food multipliers')));
  });

  test('backend sends x-user-id so game rounds do not stall on 401', () {
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, contains("request.headers.set('x-user-id', uid)"));
    expect(api, contains("headers['x-user-id'] = uid"));
    final state = File('lib/app/app_state.dart').readAsStringSync();
    expect(state, contains('BackendApi.userId = userId;'));
    expect(state, contains('BackendApi.userId = null;'));
  });

  test('no duplicate or demo game entries in games list', () {
    final games = File('lib/screens/games_screen.dart').readAsStringSync();
    expect(games, isNot(contains('LocalLudo')));
    expect(games, isNot(contains('Play on this phone')));
    expect(games, isNot(contains('showFruitParty')));
    expect(games, contains('_openGirlsParty'));
    expect(games, contains('H5Page.ludoLobby'));
    expect(H5Urls.isDirectGcs(H5Page.girlsParty), isTrue);
    expect(H5Urls.keyFor(H5Page.girlsParty), 'tinni/girls-party.html');
    expect(File('lib/screens/local_ludo_screen.dart').existsSync(), isFalse);
    expect(File('lib/games/local_ludo_game.dart').existsSync(), isFalse);
  });

  test('occupied seat shows only the name, no heart count pill', () {
    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(room, isNot(contains('Heart count pill')));
    expect(room, isNot(contains('_compactCharm')));
  });
}
// Duplicate/demo rule (2026-12-14): ek game ek hi entry, demo/local
// game nahi — checks upar wale test file ke saath CI me chalte hain.
