/// Gift Box recipients (Mr. Wrong, 2026-12-08): one user shows once in the
/// To: row, whichever path added them. When the box is opened, the members
/// list can hold you under one spelling of your ID while the receiver/self
/// inserts use another (your ID exists in more than one spelling across the
/// app — internal, public and display-padded forms), so the exact-match
/// insert checks miss and your name showed twice ("Vinay Mishra,
/// Vinay Mishra") in a room with only you in it. The first row wins; later
/// rows for the same user are dropped. Rows without a user_id are kept
/// as-is — the picker already skips them when rendering.
///
/// The key two user_id spellings compare equal under: trimmed, and for
/// digit-only ids leading zeros are stripped, so "09100001" and "9100001"
/// are the same user — the same rule the app already uses to look a user
/// up by typed ID (see normalizePublicIdInput). Non-numeric ids compare
/// as their trimmed spelling.
String giftRecipientIdKey(dynamic value) {
  final raw = value?.toString().trim() ?? '';
  if (raw.isEmpty) return '';
  if (RegExp(r'^\d+$').hasMatch(raw)) {
    final stripped = raw.replaceFirst(RegExp(r'^0+'), '');
    return stripped.isEmpty ? raw : stripped;
  }
  return raw;
}

List<Map<String, dynamic>> dedupeGiftRecipients(
  List<Map<String, dynamic>> recipients,
) {
  final seen = <String>{};
  return recipients.where((row) {
    final key = giftRecipientIdKey(row['user_id']);
    if (key.isEmpty) return true;
    return seen.add(key);
  }).toList(growable: false);
}
