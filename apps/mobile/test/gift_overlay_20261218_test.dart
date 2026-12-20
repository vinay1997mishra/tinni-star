// Gift bada saaf dikhe (Mr. Wrong, 2026-12-18): screen overlay,
// VIP0/black strip band, ek combo = ek chat card, 100 lagatar
// Lucky tap x100, 100x-2000x win banner global sabhi rooms me.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/screens/gift_jeevant.dart';
import 'package:tinnistar/widgets/lucky_banner_design.dart';
import 'package:tinnistar/widgets/top_room_banner.dart';

void main() {
  final room = File('lib/screens/room_screen.dart').readAsStringSync();
  final banner = File('lib/widgets/top_room_banner.dart').readAsStringSync();

  test('gift seat ke andar nahi, screen overlay par 62 percent bada', () {
    expect(room, contains('_spawnGiftFlights(gift, ids.toList(), jeevantPerReceiver)'));
    expect(room, contains("Key('room-gift-overlay-\${flight['seq']}')"));
    expect(room, contains('(isLuckyGift ? .25 : .62)'));
    // Purana seat-clipped path gaya.
    expect(room, isNot(contains('_buildSeatGiftImpactEffect')));
    // Multi-select: har receiver ki apni copy parallel.
    expect(room, contains('for (final flight in _giftFlights)'));
    expect(room, contains('_seatCentreDelta(receiverId)'));
    // Photo fail ho to bada fallback peeche.
    expect(room, contains('JeevantGiftFallback('));
    // Yellow parda nahi (2026-12-19): gift ke peeche peeli
    // BoxShadow thi, 120 gift me poori screen peeli ho jati thi.
    expect(room, isNot(contains('Color(0x66FFD45A)')));
    // Gift rasta: niche se uth kar beech me, phir seat DP par
    // chhoti copy tikti hai (reference jaisa).
    expect(room, contains('bottomRise'));
    expect(room, contains('(0.85 - holdEnd)'));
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
      contains("'jeevant_count': _giftComboCount * effectiveRecipientIds.length"),
    );
    // Lucky receiver 20 percent, normal 100 percent.
    expect(room, contains('(jeevantCost * 20) ~/ 100'));
    // Repeat aakhri tap ke 5s baad ruke.
    expect(room, contains('_giftComboLastTapAt'));
    // Combo touch (Mr. Wrong, 2026-12-20): 30 second me 120 alag
    // touch = 120 gift har ID ko, counting har touch par badhe.
    // Select All 12 ID asal check me har touch alag send par 119
    // touch me sirf 94 register hue, isliye button Listener
    // onPointerDown hai aur server par queue ke jama touch ek
    // count-batch me jate hain (max 20 touch, count 7777 tak) —
    // debit/diamonds exact, koi touch miss/double nahi.
    expect(room, contains('_giftComboQueuedTaps++'));
    expect(room, contains('_sendOneComboTouch'));
    expect(room, contains('_drainGiftComboQueue'));
    expect(room, contains('onPointerDown: (_) => _sendGiftCombo()'));
    expect(room, isNot(contains('onTap: _sendGiftCombo,')));
    expect(room, isNot(contains('_flushGiftComboQueue')));
    expect(room, contains('count: comboCount,'));
    // Gift sheet selection room rebuild par reset nahi hota: state
    // sheet builder ke bahar hai.
    expect(
      room.indexOf("var selectedGiftCategory = 'Normal';"),
      lessThan(room.indexOf('showModalBottomSheet')),
    );
    // Fallback circle loaded gift ke peeche nahi dikhta.
    expect(room, contains('if (!fullAnimation && assetKey.isEmpty)'));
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
    // Luxury tiers FINAL (Mr. Wrong, 2026-12-18): seema 100, 200,
    // 300, 400, 500, 750, 1000, 1250, 1500, 2000 — har tier pehle
    // se zyada luxury, 2000 sabse luxury; bahar koi tier nahi.
    expect(TopRoomBanner.luckyLuxuryTierStarts, [
      100,
      200,
      300,
      400,
      500,
      750,
      1000,
      1250,
      1500,
      2000,
    ]);
    expect(TopRoomBanner.luckyLuxuryTier(99), -1);
    const starts = [100, 200, 300, 400, 500, 750, 1000, 1250, 1500, 2000];
    for (var tier = 0; tier < starts.length; tier++) {
      expect(TopRoomBanner.luckyLuxuryTier(starts[tier]), tier);
      if (tier > 0) {
        expect(TopRoomBanner.luckyLuxuryTier(starts[tier] - 1), tier - 1);
      }
    }
    expect(TopRoomBanner.luckyLuxuryTier(1999), 8);
    expect(TopRoomBanner.luckyLuxuryTier(2001), -1);
    expect(TopRoomBanner.luckyLuxuryTier(null), -1);
    // Har tier ka pehla rang alag, 2000 teen-rang sabse luxury.
    final firsts = {
      for (final start in starts)
        TopRoomBanner.luckyGradientForMultiplier(start).first.toARGB32(),
    };
    expect(firsts.length, starts.length);
    expect(
      TopRoomBanner.luckyGradientForMultiplier(100).first.toARGB32(),
      0xFFFFC94D,
    );
    expect(TopRoomBanner.luckyGradientForMultiplier(2000).length, 3);
    expect(
      TopRoomBanner.luckyGradientForMultiplier(2000).last.toARGB32(),
      0xFFFFD700,
    );
    // Kinara, glow aur pankh har tier ke saath badhen.
    for (var tier = 0; tier < 9; tier++) {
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
    expect(TopRoomBanner.luckyWingFeathersForTier(9), 12);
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
    // Combo sending fast (Mr. Wrong, 2026-12-20 FINAL): ek baar me
    // bheja jane wala koi bhi combo (7/77/120/177/777/7777) 1-2
    // second me hi send hoga, 30 second lagna galat hai. Bulk copies frame-batch
    // me turant nikalti hain, flight 600ms, saari ~1 second ke andar
    // seat DP par. Har touch wala alag send upar check ho chuka.
    final backend = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(backend, contains('maxConnectionsPerHost = 32'));
    expect(room, contains('isDragon ? 3000 : (durationMs ?? 1500)'));
    expect(room, contains('final bulk = total > 1;'));
    // Ek hi paint layer saari copies udata hai, har copy ka alag
    // widget nahi — warna 120 widget rebuild se stream 2 second se
    // zyada khinch jati hai (emulator me naapa gaya).
    expect(room, contains('_BulkGiftFlightLayer'));
    expect(room, contains('final launchSpanMs = total <= 20 ? 370 : 600;'));
    expect(room, contains('(elapsedMs - delayMs) / flightMs'));
    // Purani 200ms-gap wali 24 second stream gayi.
    expect(room, isNot(contains('(24000 ~/ total).clamp(90, 220);\n    for')));
  });

  test('banner design server se, cache/version, fallback pakka', () {
    LuckyBannerDesignStore.resetForTest();
    // Server design na aaye to bundled fallback har tier par.
    expect(LuckyBannerDesignStore.hasServerDesign, isFalse);
    expect(
      LuckyBannerDesignStore.resolve(100).gradient.first.toARGB32(),
      0xFFFFC94D,
    );
    expect(LuckyBannerDesignStore.resolve(2000).durationMs, 4000);
    expect(LuckyBannerDesignStore.resolve(2000).wingFeathers, 12);
    // Galat config par fallback hi rahe, banner khali nahi.
    expect(LuckyBannerDesignStore.applyServerJson(null), isFalse);
    expect(LuckyBannerDesignStore.applyServerJson({'x': 1}), isFalse);
    expect(LuckyBannerDesignStore.applyServerJson('garbage'), isFalse);
    expect(
      LuckyBannerDesignStore.resolve(500).gradient.first.toARGB32(),
      0xFFD32F2F,
    );
    // Server design override: rang/chamak/pankh/likhai/duration.
    final serverDesign = {
      'version': 3,
      'duration_ms': 6000,
      'tiers': [
        {
          'min_multiplier': 100,
          'gradient': ['#111111', '#222222'],
          'border_color': '#333333',
          'border_width': 5,
          'glow_blur': 20,
          'wing_feathers': 9,
          'wing_image_url': 'https://example.com/wings.png',
          'background_image_url': 'https://example.com/bg.png',
          'text_color': '#444444',
          'text_size': 14,
          'text_weight': 900,
          'label_text': 'MEGA WIN',
          'chip_color': '#555555',
          'duration_ms': 8000,
        },
      ],
    };
    expect(LuckyBannerDesignStore.shouldUpdate(3), isTrue);
    expect(LuckyBannerDesignStore.applyServerJson(serverDesign), isTrue);
    final design = LuckyBannerDesignStore.resolve(150);
    expect(design.gradient.first.toARGB32(), 0xFF111111);
    expect(design.borderWidth, 5);
    expect(design.glowBlur, 20);
    expect(design.wingFeathers, 9);
    expect(design.wingImageUrl, 'https://example.com/wings.png');
    expect(design.backgroundImageUrl, 'https://example.com/bg.png');
    expect(design.textSize, 14);
    expect(design.labelText, 'MEGA WIN');
    expect(design.durationMs, 8000);
    // Jo field server na de, wahan bundled fallback.
    expect(design.proColor.toARGB32(), 0xFF6A1B9A);
    // Upar wale tier par bhi server row chadha, duration global.
    expect(LuckyBannerDesignStore.resolve(2000).durationMs, 6000);
    // Version wahi/purana: dobara download/apply nahi ("Aise rakh").
    expect(LuckyBannerDesignStore.shouldUpdate(3), isFalse);
    expect(LuckyBannerDesignStore.shouldUpdate(2), isFalse);
    expect(LuckyBannerDesignStore.shouldUpdate(4), isTrue);
    expect(LuckyBannerDesignStore.applyServerJson(serverDesign), isFalse);
    // Naya version aaye tabhi update.
    final newer = Map<String, dynamic>.from(serverDesign)..['version'] = 4;
    expect(LuckyBannerDesignStore.applyServerJson(newer), isTrue);
    expect(LuckyBannerDesignStore.currentVersion, 4);
    // Hadd se bahar values clamp, galat rang/url fallback.
    final wild = LuckyBannerDesignConfig.fromJson({
      'version': 5,
      'tiers': [
        {
          'min_multiplier': 2000,
          'gradient': ['nope'],
          'border_width': 99,
          'duration_ms': 999999,
          'wing_image_url': 'javascript:alert(1)',
        },
      ],
    })!;
    final wildDesign = wild.resolve(2000);
    expect(wildDesign.borderWidth, 8);
    expect(wildDesign.durationMs, 15000);
    expect(wildDesign.wingImageUrl, isNull);
    expect(wildDesign.gradient.length, 3);
    LuckyBannerDesignStore.resetForTest();
    // Client taiyar: meta pehle, fir pura design, cache save.
    final backend = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(backend, contains("'/api/banners/design-meta'"));
    expect(backend, contains("'/api/banners/design'"));
    expect(backend, contains("'/api/banners/global'"));
    expect(room, contains('_refreshBannerDesign()'));
    expect(room, contains('LuckyBannerDesignStore.loadCache()'));
    expect(room, contains('LuckyBannerDesignStore.saveCache(raw)'));
    expect(banner, contains('DiskCachedImage'));
    // Bade Normal gift par bhi wahi save wala tareeka pehle se:
    // catalog-meta version, disk cache, media disk cache.
    expect(backend, contains("'/api/gifts/catalog-meta"));
    expect(backend, contains('gift_catalog_json'));
    expect(room, contains('GiftMediaCache.instance'));
  });
}
