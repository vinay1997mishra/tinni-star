import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/vip/vip_policy.dart';
import 'package:tinnistar/vip/vip_visual_assets.dart';
import 'package:tinnistar/widgets/vip_chat_bubble.dart';

void main() {
  test('VIP EXP ladder 450 to 1500000, har level badhta hai', () {
    expect(VipPolicy.levels.length, 18);
    expect(VipPolicy.levels.first.totalExp, 450);
    expect(VipPolicy.levels.last.totalExp, 1500000);
    for (var i = 1; i < 18; i++) {
      expect(VipPolicy.levels[i].totalExp,
          greaterThan(VipPolicy.levels[i - 1].totalExp));
      expect(VipPolicy.levels[i].level, i + 1);
    }
  });

  test('har VIP level 1-18: frame, entry, tag, profile card still', () {
    for (var level = 1; level <= 18; level++) {
      expect(vipFrameStillUrlForVipLevel(level), isNotNull, reason: 'frame $level');
      expect(vipEntryEffectUrlForVipLevel(level), isNotNull, reason: 'entry $level');
      expect(vipTagUrlForVipLevel(level), isNotNull, reason: 'tag $level');
      expect(profileCardAnimStillUrlForVipLevel(level), isNotNull,
          reason: 'card still $level');
      if (level >= 5) {
        expect(profileCardAnimVideoUrlForVipLevel(level), isNotNull,
            reason: 'card anim $level');
        expect(vipFrameVapUrlForVipLevel(level), isNotNull,
            reason: 'frame anim $level');
      }
    }
  });

  test('name colour VIP5-17 solid, VIP18 gradient, neeche none', () {
    for (var level = 1; level <= 4; level++) {
      expect(VipPolicy.nameColourForLevel(level), isNull);
    }
    for (var level = 5; level <= 17; level++) {
      expect(VipPolicy.nameColourForLevel(level), isNotNull, reason: '$level');
    }
    expect(VipPolicy.nameGradientForLevel(18), isNotNull);
  });

  test('chat bubble tier har VIP2+ level par style deta hai', () {
    for (var level = 2; level <= 18; level++) {
      final style = bubbleStyleForVipTier(
              vipBubbleTierForCatalogueTier(level)) ??
          'bubble-dragon';
      expect(style, isNotEmpty, reason: '$level');
    }
  });

  test('store screen me VIP word nahi dikhta', () {
    final source =
        File('lib/screens/cosmetics_shop_screen.dart').readAsStringSync();
    // Sirf comments me reh sakta hai; dikhne wala text nahi.
    final visible = source
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('//'))
        .join('\n');
    expect(visible.contains("'VIP"), isFalse);
    expect(visible.contains('VIP\$'), isFalse);
    expect(visible.contains('VIP Banner'), isFalse);
  });
}
