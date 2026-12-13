import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/h5/h5_page.dart';
import 'package:tinnistar/infra/backend_api.dart';

void main() {
  test('aviator page loads direct from shared bucket with its title', () {
    expect(H5Urls.isDirectGcs(H5Page.aviator), isTrue);
    expect(H5Urls.keyFor(H5Page.aviator), 'aviator.html');
    expect(H5Urls.titleFor(H5Page.aviator), 'Aviator');
    expect(
      H5Urls.urlFor(H5Page.aviator),
      startsWith('https://storage.googleapis.com/darkvibex-h5/aviator.html?t='),
    );
  });

  test('aviator api paths and bridge actions are wired', () {
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, contains("'/api/games/aviator/round'"));
    expect(api, contains("'/api/games/aviator/my-bets'"));
    expect(api, contains("'/api/games/aviator/history'"));
    expect(api, contains("'/api/games/aviator/bet'"));
    expect(api, contains("'/api/games/aviator/cashout'"));
    expect(api, contains("'auto_cashout': autoCashout"));

    final h5 = File('lib/h5/h5_page.dart').readAsStringSync();
    expect(h5, contains('aviatorRound()'));
    expect(h5, contains('aviatorMyBets()'));
    expect(h5, contains('aviatorHistory()'));
    expect(h5, contains('aviatorBet('));
    expect(h5, contains('aviatorCashout('));
    expect(h5, contains("case 'cashout':"));
  });

  test('aviator entry sits beside the other bet games', () {
    final games = File('lib/screens/games_screen.dart').readAsStringSync();
    expect(games, contains("Key('open-aviator')"));
    expect(games, contains("'AVIATOR'"));

    final room = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(
      room,
      contains("onAviator: () => Navigator.pop(context, 'aviator')"),
    );
    expect(room, contains('_overlayGamePage = H5Page.aviator'));

    final gameRoom = File('lib/screens/game_room_screen.dart')
        .readAsStringSync();
    expect(gameRoom, contains("Key('game-room-play-aviator')"));
    expect(gameRoom, contains('H5Page.aviator'));
  });

  test('aviator money posts are idempotent', () {
    expect(BackendApi.isMoneyPath('/api/games/aviator/bet'), isTrue);
    expect(BackendApi.isMoneyPath('/api/games/aviator/cashout'), isTrue);
    expect(BackendApi.isMoneyPath('/api/games/aviator/round'), isFalse);
  });
}
