import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lucky win banner design — server se badlega, bina APK
/// (Mr. Wrong, 2026-12-18): "Design or baki sab badal jana
/// chahiye" — rang, chamak, pankh, likhai ka andaaz, tier look,
/// kitni der ruke (duration), sab server config se. App sirf
/// banner chalane wala hissa rakhta hai, bundled fallback ke
/// saath: server design na aaye / galat aaye to banner khali
/// nahi dikhega, bundled tier design chalega.
///
/// Server schema (GET /api/banners/design):
/// {
///   "version": 1,
///   "duration_ms": 4000,
///   "tiers": [
///     {"min_multiplier": 100,
///      "gradient": ["#FFC94D", "#E65100"],
///      "border_color": "#FFD700", "border_width": 2,
///      "glow_blur": 6, "glow_alpha": 0.3,
///      "wing_feathers": 3, "wing_alpha": 0.35,
///      "wing_image_url": "https://.../wings.png",
///      "background_image_url": "https://.../bg.png",
///      "sparkle_size": 12,
///      "text_color": "#FFFFFF", "text_size": 11,
///      "text_weight": 700,
///      "label_text": "WIN", "label_color": "#FFD700",
///      "chip_color": "#FFD700", "chip_text_color": "#8B0000",
///      "chip_text_size": 14, "pro_color": "#6A1B9A",
///      "duration_ms": 4000},
///     ... 200, 300, 400, 500, 750, 1000, 1250, 1500, 2000
///   ]
/// }
/// "tiers" map bhi chalega: {"100": {...}, "2000": {...}}.
/// Jo field server na de, wahan bundled fallback rahega.
const List<int> luckyBannerTierStarts = [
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
];

int luckyBannerTierFor(int? multiplier) {
  if (multiplier == null || multiplier < 100 || multiplier > 2000) {
    return -1;
  }
  var tier = 0;
  for (var i = 0; i < luckyBannerTierStarts.length; i++) {
    if (multiplier >= luckyBannerTierStarts[i]) tier = i;
  }
  return tier;
}

class LuckyBannerTierDesign {
  const LuckyBannerTierDesign({
    required this.gradient,
    required this.borderColor,
    required this.borderWidth,
    required this.glowBlur,
    required this.glowAlpha,
    required this.wingFeathers,
    required this.wingAlpha,
    this.wingImageUrl,
    this.backgroundImageUrl,
    required this.sparkleSize,
    required this.textColor,
    required this.textSize,
    required this.textWeight,
    required this.labelText,
    required this.labelColor,
    required this.chipColor,
    required this.chipTextColor,
    required this.chipTextSize,
    required this.proColor,
    required this.durationMs,
  });

  final List<Color> gradient;
  final Color borderColor;
  final double borderWidth;
  final double glowBlur;
  final double glowAlpha;
  final int wingFeathers;
  final double wingAlpha;
  final String? wingImageUrl;
  final String? backgroundImageUrl;
  final double sparkleSize;
  final Color textColor;
  final double textSize;
  final FontWeight textWeight;
  final String labelText;
  final Color labelColor;
  final Color chipColor;
  final Color chipTextColor;
  final double chipTextSize;
  final Color proColor;
  final int durationMs;

  Duration get duration => Duration(milliseconds: durationMs);
}

Color? parseBannerColor(Object? value) {
  if (value is int) return Color(value);
  if (value is! String) return null;
  var hex = value.trim().replaceFirst('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final parsed = int.tryParse(hex, radix: 16);
  return parsed == null ? null : Color(parsed);
}

double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');

double _clampNum(Object? v, double fallback, double lo, double hi) {
  final n = _num(v);
  if (n == null || n.isNaN) return fallback;
  return n.clamp(lo, hi).toDouble();
}

String? _imageUrl(Object? v) {
  final url = v?.toString().trim() ?? '';
  if (url.startsWith('https://') || url.startsWith('http://')) return url;
  return null;
}

FontWeight _weight(Object? v, FontWeight fallback) {
  final n = _num(v)?.round();
  if (n == null) return fallback;
  return FontWeight.values[(n ~/ 100 - 1).clamp(0, 8)];
}

/// Bundled fallback: har tier pehle se zyada luxury, 2000 sabse.
LuckyBannerTierDesign bundledLuckyTierDesign(int tier) {
  const gradients = <List<Color>>[
    [Color(0xFFFFC94D), Color(0xFFE65100)],
    [Color(0xFFFFB300), Color(0xFFF4511E)],
    [Color(0xFFFF8F00), Color(0xFFE91E63)],
    [Color(0xFFE91E63), Color(0xFFAD1457)],
    [Color(0xFFD32F2F), Color(0xFFFF8F00)],
    [Color(0xFFC2185B), Color(0xFF7B2FF7)],
    [Color(0xFF7B2FF7), Color(0xFFFFB300)],
    [Color(0xFF6A1B9A), Color(0xFFFFD700)],
    [Color(0xFF4527A0), Color(0xFFE91E63)],
    [Color(0xFF311B92), Color(0xFFD32F2F), Color(0xFFFFD700)],
  ];
  final t = tier.clamp(0, 9);
  return LuckyBannerTierDesign(
    gradient: gradients[t],
    borderColor: t >= 8
        ? const Color(0xFFFFF3C4)
        : t >= 6
        ? const Color(0xFFFFE082)
        : const Color(0xFFFFD700),
    borderWidth: 2.0 + t * 0.25,
    glowBlur: 6.0 + t * 2.0,
    glowAlpha: 0.3 + t * 0.05,
    wingFeathers: 3 + t,
    wingAlpha: 0.35 + t * 0.05,
    sparkleSize: 12.0 + t,
    textColor: Colors.white,
    textSize: 11,
    textWeight: FontWeight.w700,
    labelText: 'WIN',
    labelColor: const Color(0xFFFFD700),
    chipColor: const Color(0xFFFFD700),
    chipTextColor: const Color(0xFF8B0000),
    chipTextSize: 14.0 + t * 0.5,
    proColor: const Color(0xFF6A1B9A),
    durationMs: 4000,
  );
}

class LuckyBannerDesignConfig {
  const LuckyBannerDesignConfig({
    this.version = 0,
    this.durationMs,
    this.tierOverrides = const {},
  });

  final int version;
  final int? durationMs;

  /// min_multiplier -> server ke diye hue fields (raw map).
  final Map<int, Map<String, dynamic>> tierOverrides;

  bool get isEmpty => tierOverrides.isEmpty && durationMs == null;

  /// Galat/missing config par null — caller fallback rakhega.
  static LuckyBannerDesignConfig? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    // Kuch server {"design": {...}} lapet kar bhejte hain.
    final inner = map['design'] ?? map['banner_design'] ?? map['config'];
    if (inner is Map && map['tiers'] == null) {
      return fromJson(inner);
    }
    final overrides = <int, Map<String, dynamic>>{};
    final tiers = map['tiers'];
    if (tiers is List) {
      for (final row in tiers.whereType<Map>()) {
        final min = _num(row['min_multiplier'] ?? row['multiplier']);
        if (min == null) continue;
        overrides[min.round()] = Map<String, dynamic>.from(row);
      }
    } else if (tiers is Map) {
      tiers.forEach((key, value) {
        final min = int.tryParse('$key');
        if (min != null && value is Map) {
          overrides[min] = Map<String, dynamic>.from(value);
        }
      });
    }
    final duration = _num(map['duration_ms']);
    if (overrides.isEmpty && duration == null) return null;
    return LuckyBannerDesignConfig(
      version: _num(map['version'])?.round() ?? 0,
      durationMs: duration?.round().clamp(1000, 15000),
      tierOverrides: overrides,
    );
  }

  /// Multiplier ka final design: bundled fallback par server ke
  /// diye fields chadhte hain; baki sab fallback se.
  LuckyBannerTierDesign resolve(int? multiplier) {
    final tier = luckyBannerTierFor(multiplier);
    final base = bundledLuckyTierDesign(tier < 0 ? 0 : tier);
    if (tier < 0) return base;
    // Sabse bada tier-start jo multiplier se chhota/barabar ho aur
    // jiska server override ho; na ho to is tier ka apna start.
    Map<String, dynamic>? row;
    int? rowStart;
    for (final start in luckyBannerTierStarts) {
      if (start <= multiplier! && tierOverrides.containsKey(start)) {
        row = tierOverrides[start];
        rowStart = start;
      }
    }
    if (row == null && durationMs == null) return base;
    row ??= const {};
    final gradientRaw = row['gradient'] ?? row['colors'];
    final gradient = gradientRaw is List
        ? gradientRaw.map(parseBannerColor).whereType<Color>().toList()
        : const <Color>[];
    return LuckyBannerTierDesign(
      gradient: gradient.length >= 2 ? gradient : base.gradient,
      borderColor: parseBannerColor(row['border_color']) ?? base.borderColor,
      borderWidth: _clampNum(row['border_width'], base.borderWidth, 0, 8),
      glowBlur: _clampNum(row['glow_blur'], base.glowBlur, 0, 40),
      glowAlpha: _clampNum(row['glow_alpha'], base.glowAlpha, 0, 1),
      wingFeathers: _clampNum(
        row['wing_feathers'],
        base.wingFeathers.toDouble(),
        0,
        16,
      ).round(),
      wingAlpha: _clampNum(row['wing_alpha'], base.wingAlpha, 0, 1),
      wingImageUrl: _imageUrl(row['wing_image_url']),
      backgroundImageUrl: _imageUrl(row['background_image_url']),
      sparkleSize: _clampNum(row['sparkle_size'], base.sparkleSize, 0, 40),
      textColor: parseBannerColor(row['text_color']) ?? base.textColor,
      textSize: _clampNum(row['text_size'], base.textSize, 8, 24),
      textWeight: _weight(row['text_weight'], base.textWeight),
      labelText: (row['label_text']?.toString().trim().isNotEmpty == true)
          ? row['label_text'].toString().trim()
          : base.labelText,
      labelColor: parseBannerColor(row['label_color']) ?? base.labelColor,
      chipColor: parseBannerColor(row['chip_color']) ?? base.chipColor,
      chipTextColor:
          parseBannerColor(row['chip_text_color']) ?? base.chipTextColor,
      chipTextSize: _clampNum(row['chip_text_size'], base.chipTextSize, 8, 28),
      proColor: parseBannerColor(row['pro_color']) ?? base.proColor,
      // Tier ki apni duration sirf usi tier par; upar wale tier
      // par global duration, warna fallback.
      durationMs: _clampNum(
        (rowStart == luckyBannerTierStarts[tier] ? row['duration_ms'] : null) ??
            durationMs,
        base.durationMs.toDouble(),
        1000,
        15000,
      ).round(),
    );
  }
}

/// Chal raha design + cache. Server design aate hi badal jayega;
/// app dobara khulne par cache wala design turant chalega, fir
/// refresh se naya aa jayega. Cache bhi galat ho to fallback.
class LuckyBannerDesignStore {
  static const String cacheKey = 'tinni.lucky_banner_design.v1';

  static LuckyBannerDesignConfig current = const LuckyBannerDesignConfig();

  static LuckyBannerTierDesign resolve(int? multiplier) =>
      current.resolve(multiplier);

  static int get currentVersion => current.version;

  static bool get hasServerDesign => !current.isEmpty;

  /// Naya version aaye tabhi update (Mr. Wrong, 2026-12-18:
  /// "Aise rakh" — ek baar save, baar-baar download nahi).
  /// Version wahi/purana ho to dobara download/apply nahi.
  static bool shouldUpdate(int? serverVersion) {
    if (serverVersion == null) return !hasServerDesign;
    if (!hasServerDesign) return true;
    return serverVersion > currentVersion;
  }

  /// Server JSON lagao; sahi ho to true. Galat ho to purana
  /// design (ya fallback) hi rahega, banner khali nahi hoga.
  static bool applyServerJson(Object? raw, {bool fromCache = false}) {
    final parsed = LuckyBannerDesignConfig.fromJson(raw);
    if (parsed == null || parsed.isEmpty) return false;
    // Wahi/purana version dobara apply nahi (cache load chhod kar).
    if (!fromCache && hasServerDesign && parsed.version <= currentVersion) {
      return false;
    }
    current = parsed;
    return true;
  }

  static Future<void> loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(cacheKey);
      if (saved == null || saved.isEmpty) return;
      applyServerJson(jsonDecode(saved), fromCache: true);
    } catch (_) {
      // Cache galat hai — bundled fallback chalega.
    }
  }

  static Future<void> saveCache(Object? raw) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(cacheKey, jsonEncode(raw));
    } catch (_) {}
  }

  static void resetForTest() {
    current = const LuckyBannerDesignConfig();
  }
}
