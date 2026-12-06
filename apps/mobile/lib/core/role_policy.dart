enum TinniStarRole {
  user,
  roomOwner,
  roomAdmin,
  moderator,
  coinSeller,
  merchant,
  platformOwner,
}

class RolePolicy {
  const RolePolicy._();

  static const Set<String> blockedLegacyRoles = {
    'host',
    'agency',
    'bd',
  };

  static TinniStarRole parse(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();

    if (blockedLegacyRoles.contains(normalized)) {
      throw StateError('Legacy hierarchy role is not supported by Tinni Star.');
    }

    return switch (normalized) {
      'room_owner' => TinniStarRole.roomOwner,
      'room_admin' => TinniStarRole.roomAdmin,
      'moderator' => TinniStarRole.moderator,
      'coin_seller' => TinniStarRole.coinSeller,
      'merchant' => TinniStarRole.merchant,
      'platform_owner' => TinniStarRole.platformOwner,
      _ => TinniStarRole.user,
    };
  }
}
