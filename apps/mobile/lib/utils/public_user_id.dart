/// Public, user-facing IDs are 1–9 digits across the app (Mr. Wrong,
/// 2026-11-24: the owner can set even a single-digit ID). IDs show
/// exactly as they are — the inside ID is what shows, never a
/// zero-padded form (Mr. Wrong, 2026-12-08: "Andar ki id jaisi hi
/// dikhni chahiye").
String formatPublicUserId(dynamic value, {String fallback = '—'}) {
  final raw = value?.toString().trim() ?? '';
  if (raw == 'Hidden') return raw;
  // Any owner-set ID, 1–9 digits, shows as it is. A padded value
  // ("09100001") shows as the internal ID ("9100001") — never with
  // a leading zero.
  if (RegExp(r'^\d{1,9}$').hasMatch(raw) && (int.tryParse(raw) ?? 0) >= 1) {
    return raw.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  }
  return fallback;
}

/// The ID a user types when blocking by ID: digits only, so "ID 07654001",
/// "0765 4001" and "7654001" all resolve to the same lookup.
String normalizePublicIdInput(String value) {
  // Audit fix 2026-12-06 (§5.2 #17): strip leading zeros — "07654001"
  // must resolve to the stored "7654001", not keep a leading 0 that
  // matches nothing.
  final digits = value.replaceAll(RegExp(r'\D'), '');
  return digits.replaceFirst(RegExp(r'^0+'), '');
}
