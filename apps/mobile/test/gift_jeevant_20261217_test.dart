import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final room = File('lib/screens/room_screen.dart').readAsStringSync();
  final jeevant = File('lib/screens/gift_jeevant.dart').readAsStringSync();

  test('jeevant gift bada, border nahi, fallback hai', () {
    expect(room, contains('(isLuckyGift ? .25 : .62)'));
    expect(room, contains('JeevantGiftFallback'));
    expect(room, isNot(contains('seatDiameter * (isBigGift ? 1.24 : 0.62)')));
    expect(jeevant, contains('JeevantRain'));
    expect(jeevant, contains('JeevantCountingStrip'));
  });

  test('counting strip, milestone, win sirf 5x upar', () {
    expect(room, contains('_jeevantEffects'));
    expect(room, contains('TopRoomBanner.luckyBannerInRange(multiplier)'));
    expect(jeevant, contains('milestones'));
    expect(jeevant, contains(r"'+$coins'"));
  });

  test('parallel gift, lucky 20 percent', () {
    expect(room, contains('while (_jeevantEffects.length > 4)'));
    expect(room, contains('(jeevantCost * 20) ~/ 100'));
  });
}
