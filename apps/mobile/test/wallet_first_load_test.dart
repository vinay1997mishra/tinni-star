// Wallet pehli baar 0 (2026-12-19): GCloud backend balance flat
// bhejta hai ({ok, coins, diamonds, ...}), nested wallet map nahi.
// App sirf nested padhta tha, isliye pehla balance 0 rehta tha.
import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/app/app_state.dart';

void main() {
  test('flat GCloud wallet jawab pehli baar me sahi balance deta hai', () {
    final state = AppState();
    expect(state.walletLoaded, isFalse);
    expect(state.coins, 0);

    state.applyWalletResponse(<String, dynamic>{
      'ok': true,
      'coins': 100001181,
      'coin_balance': 100001181,
      'diamonds': 1680,
      'position': 'normal',
    });

    expect(state.coins, 100001181);
    expect(state.diamonds, 1680);
    expect(state.walletLoaded, isTrue);
  });

  test('nested wallet jawab bhi chalta hai (purana shape)', () {
    final state = AppState();
    state.applyWalletResponse(<String, dynamic>{
      'ok': true,
      'wallet': <String, dynamic>{
        'coins': 5000,
        'diamonds': 25,
        'role': 'user',
        'vip_level': 2,
      },
    });
    expect(state.coins, 5000);
    expect(state.diamonds, 25);
    expect(state.vipLevel, 2);
    expect(state.walletLoaded, isTrue);
  });

  test('khali/galti jawab par walletLoaded nahi hota, jhootha 0 pakka nahi',
      () {
    final state = AppState();
    state.applyWalletResponse(null);
    state.applyWalletResponse(<String, dynamic>{'ok': false});
    expect(state.walletLoaded, isFalse);
  });

  test('asal 0 balance bhi loaded mana jata hai', () {
    final state = AppState();
    state.applyWalletResponse(<String, dynamic>{
      'ok': true,
      'coins': 0,
      'diamonds': 0,
    });
    expect(state.coins, 0);
    expect(state.walletLoaded, isTrue);
  });
}
