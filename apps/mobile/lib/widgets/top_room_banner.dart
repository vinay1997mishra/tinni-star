import 'package:material_ui/material_ui.dart';

import 'disk_cached_image.dart';
import 'level_medal.dart';
import 'lucky_banner_design.dart';

/// Top-of-room banner (Vinay, 2026-11-22): the room's banner at the
/// top, styled after the Oyaar video Vinay sent (2026-11-22 12:21 IST).
///
/// EVERY banner kind has its OWN design (Vinay, 2026-11-22 12:23 IST:
/// "Haan alag alag design hona chahiye"):
/// - Lucky win: red/gold gradient, gold "WIN" label on top, "Lucky
///   gift won X" + the multiplier ("x100") on the right.
/// - Gift: pink/magenta gradient, "Sent gifts worth X".
/// - Game win: purple gradient, gold crown on top, "won X in the game".
/// - Rocket: blue gradient, "Room ID: X Rocket ready for launch!".
/// - VIP entry: gold/purple gradient, crown + "entered the room".
/// - Event: orange gradient.
///
/// Banners SLIDE in from the right and slide out to the left (like
/// Oyaar), one message at a time — NOT a continuously scrolling
/// marquee. The room keeps a queue and rotates the message every
/// few seconds; when the queue is empty the banner hides.
///
/// A banner that names another room (a Rocket launch, big gift or
/// 100x-2000x Lucky win elsewhere) is tappable — tapping it asks
/// "Enter this room?" (Cancel / Confirm, like Oyaar) and Confirm
/// takes the user into that room. In-room banners and game-win
/// banners (no room) are not tappable.
enum TopBannerKind { gift, lucky, game, rocket, vip, event }

class TopRoomBanner extends StatelessWidget {
  const TopRoomBanner({
    super.key,
    required this.text,
    required this.kind,
    this.rocketLevel,
    this.multiplier,
    this.avatarUrl,
    this.onTap,
  });

  /// The banner message, e.g. "Rahul sent Crown to Priya".
  final String text;

  /// Which design this banner uses.
  final TopBannerKind kind;

  /// Rocket level (only for kind == rocket): every rocket level has
  /// its own banner design (Vinay, 2026-11-22).
  final int? rocketLevel;

  /// Lucky multiplier (100x-2000x win banner, 2026-12-18): bada
  /// xN chip aur multiplier hisab se rang.
  final int? multiplier;

  /// Banner range final (Mr. Wrong, 2026-12-18): Lucky win kitne
  /// bhi x ki ho sakti hai, lekin banner sirf 100x se 2000x tak
  /// chalega. 100x se neeche banner nahi, 2000x se upar banner
  /// nahi. Range ke andar har win ka banner sabhi rooms me global
  /// (isi app ke andar, dusre app me nahi).
  static bool luckyBannerInRange(int? multiplier) =>
      multiplier != null && multiplier >= 100 && multiplier <= 2000;

  /// Luxury tier FINAL (Mr. Wrong, 2026-12-18): "har banne winn
  /// ke sath luxury hota jayega" — tier seema 100, 200, 300, 400,
  /// 500, 750, 1000, 1250, 1500, 2000. Har tier par banner pehle
  /// se zyada luxury rang/chamak/pankh, 2000 sabse luxury.
  /// Range se bahar -1 (banner hi nahi chalega).
  static const List<int> luckyLuxuryTierStarts = luckyBannerTierStarts;

  static int luckyLuxuryTier(int? multiplier) {
    if (!luckyBannerInRange(multiplier)) return -1;
    return switch (multiplier!) {
      >= 2000 => 9,
      >= 1500 => 8,
      >= 1250 => 7,
      >= 1000 => 6,
      >= 750 => 5,
      >= 500 => 4,
      >= 400 => 3,
      >= 300 => 2,
      >= 200 => 1,
      _ => 0,
    };
  }

  /// Har tier ka rang alag saaf dikhe: aam sunehra se shuru, har
  /// tier par gehra/chamkeela, 2000 par teen-rang sabse luxury.
  static List<Color> luckyGradientForMultiplier(int multiplier) =>
      LuckyBannerDesignStore.resolve(multiplier).gradient;

  /// Tier badhne par kinara mota + glow bada: luxury saaf badhe.
  static double luckyBorderWidthForTier(int tier) => 2.0 + tier * 0.25;

  static double luckyGlowBlurForTier(int tier) => 6.0 + tier * 2.0;

  static Color luckyBorderColorForTier(int tier) => switch (tier) {
    >= 8 => const Color(0xFFFFF3C4),
    >= 6 => const Color(0xFFFFE082),
    _ => const Color(0xFFFFD700),
  };

  /// Pankh bhi har tier ke saath badhen: 3 -> 12 pankh.
  static int luckyWingFeathersForTier(int tier) => 3 + tier;

  /// Avatar image URL to show at the left (VIP entry banner, Vinay
  /// 2026-11-22 13:42 IST: "jo bhi user name hoga aur uski dp bhi
  /// show hogi" — the entering user's DP shows in the banner).
  final String? avatarUrl;

  /// Tap handler for cross-room banners (null = not tappable).
  final VoidCallback? onTap;

  /// Gradient colours per kind (Oyaar video, Vinay 2026-11-22).
  static const Map<TopBannerKind, List<Color>> kindGradients = {
    TopBannerKind.gift: [Color(0xFFE91E63), Color(0xFF9C27B0)],
    TopBannerKind.lucky: [Color(0xFFD32F2F), Color(0xFFFF8F00)],
    TopBannerKind.game: [Color(0xFF7B1FA2), Color(0xFF512DA8)],
    TopBannerKind.rocket: [Color(0xFF1565C0), Color(0xFF0D47A1)],
    TopBannerKind.vip: [Color(0xFFFFB300), Color(0xFF6A1B9A)],
    TopBannerKind.event: [Color(0xFFFF6D00), Color(0xFFE65100)],
  };

  /// Rocket banner gradient per rocket level (Vinay, 2026-11-22
  /// 12:35 IST: "Rocket wale me har rocket ka alag banner hota
  /// hai") — every rocket level has its OWN banner design, so the
  /// gradient changes as the level rises: blue → teal → purple →
  /// pink → orange → gold.
  static List<Color> rocketGradientForLevel(int level) {
    return switch (level) {
      <= 3 => [const Color(0xFF1565C0), const Color(0xFF0D47A1)],
      <= 6 => [const Color(0xFF00897B), const Color(0xFF00695C)],
      <= 9 => [const Color(0xFF7B1FA2), const Color(0xFF4A148C)],
      <= 12 => [const Color(0xFFE91E63), const Color(0xFF880E4F)],
      <= 15 => [const Color(0xFFFF6D00), const Color(0xFFBF360C)],
      _ => [const Color(0xFFFFB300), const Color(0xFFFF6F00)],
    };
  }

  /// Top label per kind (shown above the text, like Oyaar's gold
  /// "WIN" on the Lucky banner and the crown on the game banner).
  static const Map<TopBannerKind, String> kindLabels = {
    TopBannerKind.lucky: 'WIN',
    TopBannerKind.game: '👑',
    TopBannerKind.rocket: '🚀',
    TopBannerKind.vip: '👑',
  };

  @override
  Widget build(BuildContext context) {
    // Every rocket level has its own banner design (Vinay,
    // 2026-11-22) — the gradient comes from the level, not the kind.
    final gradient = kind == TopBannerKind.rocket && rocketLevel != null
        ? rocketGradientForLevel(rocketLevel!)
        : kind == TopBannerKind.lucky && multiplier != null
        ? luckyGradientForMultiplier(multiplier!)
        : kindGradients[kind] ?? kindGradients[TopBannerKind.event]!;
    // Luxury tier sirf Lucky win banner par; baki banner waisa hi.
    final luxuryTier = kind == TopBannerKind.lucky
        ? luckyLuxuryTier(multiplier)
        : -1;
    // Design server se, na aaye to bundled fallback (2026-12-18).
    final design = luxuryTier >= 0
        ? LuckyBannerDesignStore.resolve(multiplier)
        : null;
    final label = design?.labelText ?? kindLabels[kind];
    // Ribbon-style banner (Vinay, 2026-11-22 12:31 IST: "Thoda
    // rebbon benner hai to isme design bhi add kar ek dum simple
    // mat rakh") — NOT plain: ornate gold border, glossy highlight
    // at the top, ribbon folds at both ends, sparkles, and a soft
    // shadow so the banner reads as a celebration ribbon.
    final content = Container(
      key: const Key('top-room-banner'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradient,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: design?.borderColor ?? const Color(0xFFFFD700),
          width: design?.borderWidth ?? 2,
        ),
        boxShadow: [
          BoxShadow(
            color: design != null
                ? design.borderColor.withValues(alpha: design.glowAlpha)
                : Colors.black.withOpacity(0.45),
            blurRadius: design?.glowBlur ?? 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Server background tasveer disk cache se: pehli baar
          // download, fir cache se turant; na ho to gradient hi.
          if (design?.backgroundImageUrl != null)
            Positioned.fill(
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: DiskCachedImage(
                    url: design!.backgroundImageUrl!,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
          // Sunehre pankh (100x-2000x win banner, video jaisa).
          if (kind == TopBannerKind.lucky && luckyBannerInRange(multiplier))
            Positioned.fill(
              child: IgnorePointer(
                // Server pankh tasveer; na ho/fail ho to bundled
                // sunehre pankh (banner khali nahi dikhega).
                child: design?.wingImageUrl == null
                    ? CustomPaint(
                        painter: _GoldenWingsPainter(
                          tier: luxuryTier,
                          feathers: design?.wingFeathers,
                          alpha: design?.wingAlpha,
                        ),
                      )
                    : DiskCachedImage(
                        url: design!.wingImageUrl!,
                        fit: BoxFit.cover,
                        fallback: CustomPaint(
                          painter: _GoldenWingsPainter(
                            tier: luxuryTier,
                            feathers: design.wingFeathers,
                            alpha: design.wingAlpha,
                          ),
                        ),
                      ),
              ),
            ),
          // Glossy highlight at the top (ribbon shine).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 8,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(8),
                ),
                gradient: LinearGradient(
                  colors: [
                    Colors.white.withOpacity(0.35),
                    Colors.white.withOpacity(0.0),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (label != null)
                Text(
                  label,
                  style: TextStyle(
                    color: design?.labelColor ?? const Color(0xFFFFD700),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
              Row(
                children: [
                  // Ribbon fold notch at the left end.
                  const Icon(
                    Icons.bookmark_rounded,
                    size: 12,
                    color: Color(0xFFFFD700),
                  ),
                  const SizedBox(width: 4),
                  // VIP entry DP (Vinay, 2026-11-22 13:42 IST: "jo
                  // bhi user name hoga aur uski dp bhi show hogi").
                  if (avatarUrl != null && avatarUrl!.isNotEmpty) ...[
                    CircleAvatar(
                      radius: luckyBannerInRange(multiplier) ? 17 : 11,
                      backgroundImage: NetworkImage(avatarUrl!),
                    ),
                    const SizedBox(width: 6),
                  ],
                  // Rocket banner (Vinay, 2026-11-22 13:30 IST: "Inke
                  // Rocket bhi bani hui dikhni chahiye") — the built
                  // rocket medal for that level shows in the banner,
                  // not just a small icon.
                  if (kind == TopBannerKind.rocket && rocketLevel != null) ...[
                    LevelMedal(
                      series: MedalSeries.rocket,
                      level: rocketLevel!,
                      size: 28,
                      animated: false,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: design?.textColor ?? Colors.white,
                        fontSize: design?.textSize ?? 11,
                        fontWeight: design?.textWeight ?? FontWeight.w700,
                      ),
                    ),
                  ),
                  // Sparkle at the right end; tier ke saath bada.
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: design?.sparkleSize ?? 12,
                    color: design?.labelColor ?? const Color(0xFFFFD700),
                  ),
                  if (luckyBannerInRange(multiplier)) ...[
                    const SizedBox(width: 6),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          key: const Key('top-banner-multiplier'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: design?.chipColor ?? const Color(0xFFFFD700),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'x$multiplier Times',
                            style: TextStyle(
                              color:
                                  design?.chipTextColor ??
                                  const Color(0xFF8B0000),
                              fontWeight: FontWeight.w900,
                              fontSize: design?.chipTextSize ?? 14,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: design?.proColor ?? const Color(0xFF6A1B9A),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Pro',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 9,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (onTap != null) ...[
                    const SizedBox(width: 6),
                    Container(
                      key: const Key('top-banner-go'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'Go',
                        style: TextStyle(
                          color: Color(0xFF8B0000),
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return GestureDetector(onTap: onTap, child: content);
  }
}

/// Golden wings behind the 100x-2000x Lucky win banner; tier
/// badhne par pankh zyada, lambe aur zyada chamkeele.
class _GoldenWingsPainter extends CustomPainter {
  const _GoldenWingsPainter({this.tier = 0, this.feathers, this.alpha});

  final int tier;
  final int? feathers;
  final double? alpha;

  @override
  void paint(Canvas canvas, Size size) {
    final feathers =
        this.feathers ?? TopRoomBanner.luckyWingFeathersForTier(tier);
    final paint = Paint()
      ..color = const Color(
        0xFFFFD700,
      ).withValues(alpha: alpha ?? 0.35 + tier * 0.05)
      ..style = PaintingStyle.fill;
    for (final side in const [-1.0, 1.0]) {
      final cx = side < 0 ? 6.0 : size.width - 6;
      for (var i = 0; i < feathers; i++) {
        final y = size.height * (0.15 + i * (0.7 / feathers));
        final len = 28.0 + tier * 2 - i * 2;
        final path = Path()
          ..moveTo(cx, y)
          ..quadraticBezierTo(
            cx + side * len,
            y - 8,
            cx + side * (len + 8),
            y + 3,
          )
          ..quadraticBezierTo(cx + side * len * 0.5, y + 6, cx, y + 5)
          ..close();
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GoldenWingsPainter old) =>
      old.tier != tier || old.feathers != feathers || old.alpha != alpha;
}
