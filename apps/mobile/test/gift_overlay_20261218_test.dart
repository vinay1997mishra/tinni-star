// Gift bada saaf dikhe (Mr. Wrong, 2026-12-18): screen overlay,
// VIP0/black strip band, ek combo = ek chat card, 100 lagatar
// Lucky tap x100, 100x-2000x win banner global sabhi rooms me.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/screens/gift_jeevant.dart';
import 'package:tinnistar/widgets/top_room_banner.dart';

void main() {
  final room = File('lib/screens/room_screen.dart').readAsStringSync();
  final banner = File('lib/widgets/top_room_banner.dart').readAsStringSync();

  test('gift seat ke andar nahi, screen overlay par 62 percent bada', () {
    expect(room, contains('_buildGiftOverlayEffect(receiverId)'));
    expect(room, contains("Key('room-gift-overlay-\$receiverId')"));
    expect(room, contains('size.width * .62'));
    // Purana seat-clipped path gaya.
    expect(room, isNot(contains('_buildSeatGiftImpactEffect')));
    // Multi-select: har receiver ki apni copy parallel.
    expect(room, contains('for (final receiverId in activeGiftReceiverIds)'));
    expect(room, contains('_seatCentreDelta(receiverId)'));
    // Photo fail ho to bada fallback peeche.
    expect(room, contains('JeevantGiftFallback('));
  });

  test('VIP0 sunehri patti aur kaali win patti band', () {
    expect(room, contains('if (vipLevel <= 0) return;'));
    expect(room, isNot(contains('Lucky win! You won')));
  });

  test('100 lagatar tap: counter, turant xN, balance pending charge', () {
    expect(room, contains('int _giftComboSending = 0;'));
    expect(room, contains('_giftComboSending++;'));
    expect(room, contains('_giftComboSending--;'));
    expect(room, contains('_giftComboTotal += optimisticCopies'));
    expect(room, contains('_giftSendsInFlight++'));
    expect(
      room,
      contains("'jeevant_count': _giftComboCount * recipientIds.length"),
    );
    // Lucky receiver 20 percent, normal 100 percent.
    expect(room, contains('(jeevantCost * 20) ~/ 100'));
    // Repeat aakhri tap ke 5s baad ruke.
    expect(room, contains('_giftComboLastTapAt'));
  });

  test('ek combo = ek chat card, 100 line spam nahi', () {
    final chat = <Map<String, dynamic>>[
      for (var i = 0; i < 100; i++)
        <String, dynamic>{
          'user_id': 'u1',
          'text': '🎁 Asha sent Balloon to Ravi 🎉 Lucky win: +30 coins (3×)!',
        },
      <String, dynamic>{'user_id': 'u2', 'text': 'hello'},
    ];
    final out = coalesceGiftChatMessages(chat);
    expect(out.length, 2);
    expect(out.first['gift_card'], isTrue);
    expect(out.first['gift_card_count'], 100);
    expect(out.first['gift_card_win'], 3000);
    expect(room, contains('coalesceGiftChatMessages(chat)'));
    expect(room, contains('_queueGiftChatAnnouncement('));
  });

  test('banner range final: 99 no, 100 yes, 2000 yes, 2001 no', () {
    // Mr. Wrong final (2026-12-18): banner 100x se 2000x tak hi
    // chalega; 100x se neeche nahi, 2000x se upar nahi.
    expect(TopRoomBanner.luckyBannerInRange(99), isFalse);
    expect(TopRoomBanner.luckyBannerInRange(100), isTrue);
    expect(TopRoomBanner.luckyBannerInRange(2000), isTrue);
    expect(TopRoomBanner.luckyBannerInRange(2001), isFalse);
    expect(TopRoomBanner.luckyBannerInRange(0), isFalse);
    expect(TopRoomBanner.luckyBannerInRange(null), isFalse);
    // Luxury tiers (Mr. Wrong, 2026-12-18): har badi win ke saath
    // banner aur luxury. Tier seema saaf: 100-249 / 250-499 /
    // 500-999 / 1000-1999 / 2000 sabse luxury; bahar koi tier nahi.
    expect(TopRoomBanner.luckyLuxuryTier(99), -1);
    expect(TopRoomBanner.luckyLuxuryTier(100), 0);
    expect(TopRoomBanner.luckyLuxuryTier(249), 0);
    expect(TopRoomBanner.luckyLuxuryTier(250), 1);
    expect(TopRoomBanner.luckyLuxuryTier(499), 1);
    expect(TopRoomBanner.luckyLuxuryTier(500), 2);
    expect(TopRoomBanner.luckyLuxuryTier(999), 2);
    expect(TopRoomBanner.luckyLuxuryTier(1000), 3);
    expect(TopRoomBanner.luckyLuxuryTier(1999), 3);
    expect(TopRoomBanner.luckyLuxuryTier(2000), 4);
    expect(TopRoomBanner.luckyLuxuryTier(2001), -1);
    expect(TopRoomBanner.luckyLuxuryTier(null), -1);
    // Har tier ka rang alag: aam sunehra, gulabi-baingani,
    // laal-sunehra, baingani-sunehra premium, 2000 teen-rang.
    expect(
      TopRoomBanner.luckyGradientForMultiplier(100).first.toARGB32(),
      0xFFFFC94D,
    );
    expect(
      TopRoomBanner.luckyGradientForMultiplier(250).first.toARGB32(),
      0xFFE91E63,
    );
    expect(
      TopRoomBanner.luckyGradientForMultiplier(500).first.toARGB32(),
      0xFFD32F2F,
    );
    expect(
      TopRoomBanner.luckyGradientForMultiplier(1000).first.toARGB32(),
      0xFF6A1B9A,
    );
    expect(TopRoomBanner.luckyGradientForMultiplier(2000).length, 3);
    expect(
      TopRoomBanner.luckyGradientForMultiplier(2000).last.toARGB32(),
      0xFFFFD700,
    );
    // Kinara, glow aur pankh tier ke saath badhen.
    for (var tier = 0; tier < 4; tier++) {
      expect(
        TopRoomBanner.luckyBorderWidthForTier(tier + 1),
        greaterThan(TopRoomBanner.luckyBorderWidthForTier(tier)),
      );
      expect(
        TopRoomBanner.luckyGlowBlurForTier(tier + 1),
        greaterThan(TopRoomBanner.luckyGlowBlurForTier(tier)),
      );
      expect(
        TopRoomBanner.luckyWingFeathersForTier(tier + 1),
        greaterThan(TopRoomBanner.luckyWingFeathersForTier(tier)),
      );
    }
    expect(TopRoomBanner.luckyWingFeathersForTier(0), 3);
    expect(TopRoomBanner.luckyWingFeathersForTier(4), 7);
  });

  test('100x-2000x win banner global, Go, rang multiplier hisab se', () {
    // Teeno trigger ek hi range helper se: dusra room (global
    // feed), isi room me dusra user, aur apna win.
    expect(room, contains('!TopRoomBanner.luckyBannerInRange(itemMultiplier)'));
    expect(
      room,
      contains('if (!TopRoomBanner.luckyBannerInRange(multiplier)) return;'),
    );
    expect(room, contains('TopRoomBanner.luckyBannerInRange(luckyMultiplier)'));
    expect(banner, contains('multiplier >= 100 && multiplier <= 2000'));
    expect(room, contains('_applyGlobalBanners'));
    // Naam + Win coins + gift, DP, xN Times, Pro, Go ->
    // Confirm/Cancel -> jeet wala room.
    expect(room, contains(r'Win $winCoins by sending $giftName'));
    expect(room, contains('avatarUrl:'));
    expect(room, contains("'Enter this room?'"));
    expect(room, contains("Text('Confirm')"));
    expect(room, contains("Text('Cancel')"));
    expect(room, contains('priority: true'));
    expect(banner, contains('luckyGradientForMultiplier'));
    expect(banner, contains("Key('top-banner-go')"));
    expect(banner, contains("Key('top-banner-multiplier')"));
    expect(banner, contains("'x\$multiplier Times'"));
    expect(banner, contains('_GoldenWingsPainter'));
    expect(banner, contains("'Pro'"));
    // 100 gift / 30 sec: parallel connection + chhota show cycle,
    // har gift alag dikhe, queue peeche na atke.
    final backend = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(backend, contains('maxConnectionsPerHost = 32'));
    expect(room, contains('isDragon ? 3000 : 900'));
  });
}
