/// Gift Box recipients (Mr. Wrong, 2026-12-08): one user shows once in the
/// To: row, whichever path added them. When the box is opened for your own
/// ID while you are absent from the members list, the receiver insert and
/// the self insert both add you, so your name showed twice ("Vinay Mishra,
/// Vinay Mishra") in a room with only you in it. The first row wins; later
/// rows with the same (trimmed) user_id are dropped. Rows without a user_id
/// are kept as-is — the picker already skips them when rendering.
List<Map<String, dynamic>> dedupeGiftRecipients(
  List<Map<String, dynamic>> recipients,
) {
  final seen = <String>{};
  return recipients.where((row) {
    final id = row['user_id']?.toString().trim() ?? '';
    if (id.isEmpty) return true;
    return seen.add(id);
  }).toList(growable: false);
}
