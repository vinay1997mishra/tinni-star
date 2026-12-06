// Family rules (Tinni scale $1 = 50,000 coins, /160 from the
// 8,000,000-coin scale): every coin/EXP amount below is the old value
// / 160, so the same $ effort reaches the same level/reward. Pure Dart
// mirror of the Tinni worker's family_rules.js — keep the two in sync.
// The create cost 562,500 is already final and is NOT scaled again here.
//
// Observed points (exact after x1.5, old 8,000,000-coin scale; /160 =
// Tinni scale): Lv.4 needs 3,240,000,000 EXP (= 20,250,000 here),
// Lv.17 needs 157,125,000,000 EXP (= 982,031,250 here). The rest of the
// fit through those two points (x1.3479 per level). Member/deputy limits,
// vault rewards and weekly rewards come from the Family
// Rules video tables and the Family Weekly Rewards video; the 510M-tier
// leader coins (37,875,000) and the top6-top15 weekly steps are
// interpolated, NOT observed — see family_rules.js.

/// Total family EXP needed to BE at each level (index = level - 1).
const List<int> familyLevelExp = <int>[
  0,
  11143750,
  15025000,
  20250000,
  27293750,
  36793750,
  49593750,
  66850000,
  90112500,
  121462500,
  163725000,
  220687500,
  297475000,
  400975000,
  540487500,
  728543750,
  982031250,
  1323712500,
  1784281250,
  2405100000,
  3241918750,
  4369900000,
  5890343750,
  7939806250,
  10702356250,
  14426087500,
  19445437500,
  26211212500,
  35331031250,
  47623968750,
  64194062500,
  86529481250,
  116636187500,
  157218118750,
  211919956250,
  285654531250,
  385043993750,
  519021512500,
  699597231250,
  943014437500,
  1271122375000,
  1713391531250,
  2309542025000,
  3113114693750,
  4196279175000,
  5656315506250,
  7624350943750,
  10277136637500,
  13852921812500,
  18672851156250,
];

const int familyMaxLevel = 50;

({int level, int? nextExp}) familyLevelForExp(num experience) {
  final exp = experience < 0 ? 0 : experience.floor();
  var level = 1;
  for (var i = 1; i < familyLevelExp.length; i++) {
    if (exp >= familyLevelExp[i]) {
      level = i + 1;
    } else {
      break;
    }
  }
  return (
    level: level,
    nextExp: level < familyMaxLevel ? familyLevelExp[level] : null,
  );
}

/// Member limit per level (other app x1.5): Lv.1 60 ... Lv.50 495.
int familyMemberLimit(int level) {
  final l = level.clamp(1, familyMaxLevel);
  final base = l <= 41 ? 35 + 5 * l : 240 + 10 * (l - 41);
  return (base * 1.5 + 0.5).floor();
}

/// Manager / Admin caps per family level — settled by Mr. Wrong
/// (2026-12-06, Family Manager system). Mirror of the worker's
/// FAMILY_ROLE_CAPS / familyRoleCaps in family_rules.js — keep the two
/// exactly in sync. Levels between the listed anchors use the LOWER
/// anchor's caps (floor).
const List<({int level, int managers, int admins})> familyRoleCapsTable =
    <({int level, int managers, int admins})>[
      (level: 1, managers: 0, admins: 1),
      (level: 2, managers: 1, admins: 3),
      (level: 5, managers: 2, admins: 5),
      (level: 10, managers: 3, admins: 10),
      (level: 15, managers: 3, admins: 12),
      (level: 20, managers: 4, admins: 14),
      (level: 30, managers: 5, admins: 18),
      (level: 40, managers: 5, admins: 21),
      (level: 50, managers: 10, admins: 30),
    ];

/// Manager + Admin caps for [level] (lower-anchor rule between anchors).
({int level, int managers, int admins}) familyRoleCaps(int level) {
  final l = level.clamp(1, familyMaxLevel);
  var caps = familyRoleCapsTable.first;
  for (final anchor in familyRoleCapsTable) {
    if (l >= anchor.level) {
      caps = anchor;
    } else {
      break;
    }
  }
  return (level: l, managers: caps.managers, admins: caps.admins);
}

/// Manager limit per level (settled Dec-6 table): Lv.1: 0, Lv.2: 1,
/// Lv.5: 2, Lv.10: 3, Lv.15: 3, Lv.20: 4, Lv.30: 5, Lv.40: 5, Lv.50: 10.
int familyManagerLimit(int level) => familyRoleCaps(level).managers;

/// Deputy (admin) limit per level (settled Dec-6 table): Lv.1: 1,
/// Lv.2: 3, Lv.5: 5, Lv.10: 10, Lv.15: 12, Lv.20: 14, Lv.30: 18,
/// Lv.40: 21, Lv.50: 30. (Old table was Lv.1-5: 3 ... Lv.30+: 18.)
int familyDeputyLimit(int level) => familyRoleCaps(level).admins;

/// Vault coins the family vault receives on reaching [level].
int familyUpgradeVaultReward(int level) {
  if (level <= 1) return 0;
  if (level == 2) return 37969;
  if (level == 3) return 50625;
  if (level == 4) return 63281;
  if (level == 5) return 75938;
  if (level <= 10) return 84375;
  if (level <= 15) return 105469;
  if (level <= 20) return 126562;
  if (level <= 25) return 177188;
  if (level <= 30) return 253125;
  if (level <= 35) return 354375;
  if (level <= 40) return 506250;
  if (level <= 45) return 632812;
  return 759375;
}

/// Monthly vault coins for the top-10 families of the month.
int familyMonthlyVaultReward(int rank) {
  if (rank == 1) return 253125;
  if (rank == 2) return 151875;
  if (rank == 3) return 101250;
  if (rank >= 4 && rank <= 6) return 50625;
  if (rank >= 7 && rank <= 10) return 25312;
  return 0;
}

/// Gift EXP: 1 coin = 1 EXP; x2 when giver and receiver are in the same
/// family; only 10% counts for Lucky gifts.
int familyGiftExp(num coins, bool sameFamily, String giftCategory) {
  final base = coins < 0 ? 0 : coins.floor();
  final factor = giftCategory == 'lucky' || giftCategory == 'rebate'
      ? 0.1
      : 1.0;
  return (base * (sameFamily ? 2 : 1) * factor).floor();
}

/// Games: 100 coins bet = 1 EXP.
int familyGameExp(num coins) => (coins < 0 ? 0 : coins.floor()) ~/ 100;

// ---------------------------------------------------------------------------
// Family Weekly Rewards (Mr. Wrong, 2026-11-24): "Send gifts and win
// rewards!" Week = Monday 00:00 to Sunday 23:59 UTC+3.
// ---------------------------------------------------------------------------

/// A member's weekly gifts must be over this to receive a top reward.
const int familyWeeklyEligibilityCoins = 45000;

/// Weekly tiers: threshold (weekly gift coins) + leader coins.
const List<({int threshold, int leaderCoins})> familyWeeklyTiers =
    <({int threshold, int leaderCoins})>[
      (threshold: 928125, leaderCoins: 42188),
      (threshold: 1968750, leaderCoins: 94688),
      (threshold: 4781250, leaderCoins: 236719),
    ];

/// Weekly top-15 coins (other app x1.5).
int familyWeeklyTopCoins(int rank) {
  if (rank == 1) return 15000;
  if (rank == 2) return 11250;
  if (rank == 3) return 6656;
  if (rank >= 4 && rank <= 15) {
    return ((243750 - (rank - 4) * (159375 / 11)) / 1000).round() * 10;
  }
  return 0;
}

/// Family Rank ladder, by the family's EXP this month. The Silver III ->
/// Silver II band width (11,070,000,000) is the one observed band
/// (7,380,000,000 x1.5); the other bands follow the same doubling shape.
const List<({String name, int threshold})> familyRankLadder =
    <({String name, int threshold})>[
      (name: 'Iron III', threshold: 0),
      (name: 'Iron II', threshold: 1406250),
      (name: 'Iron I', threshold: 2812500),
      (name: 'Bronze III', threshold: 5625000),
      (name: 'Bronze II', threshold: 11250000),
      (name: 'Bronze I', threshold: 22500000),
      (name: 'Silver III', threshold: 45000000),
      (name: 'Silver II', threshold: 114187500),
      (name: 'Silver I', threshold: 183375000),
      (name: 'Gold III', threshold: 281250000),
      (name: 'Gold II', threshold: 421875000),
      (name: 'Gold I', threshold: 631250000),
      (name: 'Platinum III', threshold: 950000000),
      (name: 'Platinum II', threshold: 1425000000),
      (name: 'Platinum I', threshold: 2137500000),
      (name: 'Diamond III', threshold: 3206250000),
      (name: 'Diamond II', threshold: 4812500000),
      (name: 'Diamond I', threshold: 7218750000),
    ];

({String rank, int progress, int need, String? nextRank})
familyRankForMonthlyExp(num monthlyExp) {
  final exp = monthlyExp < 0 ? 0 : monthlyExp.floor();
  var index = 0;
  for (var i = 1; i < familyRankLadder.length; i++) {
    if (exp >= familyRankLadder[i].threshold) {
      index = i;
    } else {
      break;
    }
  }
  final current = familyRankLadder[index];
  final next = index + 1 < familyRankLadder.length
      ? familyRankLadder[index + 1]
      : null;
  return (
    rank: current.name,
    progress: exp - current.threshold,
    need: next != null ? next.threshold - current.threshold : 0,
    nextRank: next?.name,
  );
}

/// Format a big coin/EXP number like the other app: 58876.59M, 185.85M,
/// 9.09M, 710.00K, 1.60M.
String formatFamilyCoins(num value) {
  final v = value.toDouble();
  if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(2)}M';
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(2)}K';
  return v.toStringAsFixed(v == v.truncateToDouble() ? 0 : 2);
}

// ---------------------------------------------------------------------------
// Family Rules text (the "?" button, Mr. Wrong 2026-11-24). The full set
// from the other app's Family Rules, with our numbers (90M create cost,
// x1.5 levels/rewards). Shared by TopFamiliesScreen (PR #218) and the
// family pages so they all show the same rules.
// ---------------------------------------------------------------------------

const List<({String title, String body})>
familyRulesSections = <({String title, String body})>[
  (
    title: 'What is family?',
    body:
        'A family is an organization that connects users. After joining '
        'a family, you will have a common identity and goal, and work '
        'together for the family. Each user can only join one family.',
  ),
  (
    title: 'How to create a family?',
    body:
        'Users who do not have a family yet can click \'Create\' at the '
        'bottom of the monthly ranking to create a family. Users whose '
        'wealth level is ≥30, or whose VIP level is VIP 6, can create it '
        'for free. Other users need to pay 562,500 coins to create.',
  ),
  (
    title: 'What is family experience?',
    body:
        'After joining a family, users can gain experience points by '
        'giving gifts, receiving gifts, playing '
        'games or participating in special family events. Giving gifts '
        'gains experience points at a 1:1 ratio (giving gifts to the '
        'family gains experience points x2), and receiving gifts gains '
        'experience points at a 1:1 ratio (receiving gifts to the family '
        'gains experience points x2). If the gift giver and the gift '
        'receiver are in the same family, the experience points will be '
        'calculated. Please note that only 10% of the experience points '
        'for the rebate gifts and the Lucky gifts are counted.',
  ),
  (
    title: 'What is the identity of the family?',
    body:
        'Family Leader can: remove members, review the joining '
        'application, edit basic family information, edit family '
        'declaration, appoint management, edit family notice.\n'
        'Deputy Family Leader can: remove members, review the joining '
        'application, edit family notice.',
  ),
  (
    title: 'How many levels are there in the family?',
    body:
        'There are currently 50 levels of families. High-level families '
        'have more gorgeous level logos, higher number limit of members, '
        'and more management appointments.\n'
        '• Lv.1: 60 members, 0 managers, 1 admin\n'
        '• Lv.5: 90 members, 2 managers, 5 admins\n'
        '• Lv.10: 128 members, 3 managers, 10 admins\n'
        '• Lv.20: 203 members, 4 managers, 14 admins\n'
        '• Lv.30: 278 members, 5 managers, 18 admins\n'
        '• Lv.50: 495 members, 10 managers, 30 admins',
  ),
  (
    title: 'What is a family member ranking list?',
    body:
        'This month\'s Charm Star is ranked based on the family member\'s '
        'contribution to receiving gifts this month, and this month\'s '
        'Wealth Star is ranked based on the family member\'s contribution '
        'to giving gifts this month. This month\'s Active Star is ranked '
        'based on the number of minutes the family members are active in '
        'the family room. On the 1st of every month, the top three '
        'families in the Charm, Wealth, and Active Star rankings will '
        'receive avatar frame rewards.',
  ),
  (
    title: 'What are the benefits of the family?',
    body:
        '1. Family tag: the family tag will be shown on the room '
        'profile card, room comments, personal homepage and other places.\n'
        '2. Send family gifts in the room with the family\'s special logo.\n'
        '3. The monthly list will be settled on the 1st of each month, '
        'and the monthly list will be ranked according to the family\'s '
        'experience value this month. Families in the top 3 of the '
        'monthly list will receive family vault rewards. The coins '
        'rewarded by the family vault are at the disposal of the family '
        'leader.\n'
        'Monthly vault: No.1 253,125; No.2 151,875; No.3 101,250; '
        'No.4-6 50,625; No.7-10 25,312.\n'
        '4. Family upgrade rewards: the family vault receives coins when '
        'the family levels up — Lv.2 37,969 up to Lv.46-50 759,375.',
  ),
  (
    title: 'How to quit the family?',
    body:
        'Click on the upper right corner of the family homepage to exit '
        'the family. The family leader can only withdraw when there is '
        'only one person left in the family. After leaving the family, '
        'the family will disappear from the monthly ranking, and your '
        'personal family EXP will be cleared.',
  ),
  (
    title: 'Family Weekly Rewards',
    body:
        'Send gifts and win rewards! Every week (Monday 00:00 to Sunday '
        '23:59, UTC+3) the family\'s gift total unlocks tier rewards.\n'
        '• Tier 1 (928,125 weekly gifts): Leader 42,188 coins + '
        'Super Leader medal + Bronze Family frame + Tag-Bronze Family (7 days)\n'
        '• Tier 2 (1,968,750): Leader 94,688 coins + the same items\n'
        '• Tier 3 (4,781,250): Leader 236,719 coins + the same items\n'
        '• All members get the Bronze Family frame + Tag-Bronze Family (7 days) when a tier is reached.\n'
        '• Weekly top 1-15 (each member\'s weekly gifts must be over '
        '45,000): Top1 15,000 coins, Top2 11,250, Top3 6,656, '
        'Top4-15 2,440 down to 840 — plus the Super Sponsor medal '
        'and Blue star vehicle (7 days).',
  ),
  (
    title: 'Family rules',
    body:
        '• Family names can only be changed once a month, please '
        'consider carefully.\n'
        '• Family tags can only be revised once a month, please consider '
        'carefully.\n'
        '• After creating a family, if you do not log in for 15 days, the '
        'position of family leader will automatically transfer.',
  ),
];
