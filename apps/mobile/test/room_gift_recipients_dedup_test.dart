// Gift Box duplicate recipient (Mr. Wrong, 2026-12-08): in a room with
// only Mr. Wrong in it, the To: row showed his name twice ("Vinay Mishra,
// Vinay Mishra"). The members list can hold him under one spelling of his
// ID while the receiver/self inserts use another, so the exact-match insert
// checks miss and he is added a second time. The picker now dedupes the
// recipients list by user_id, so one user shows once, whichever path added
// them and whichever spelling of the ID each path used.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/utils/gift_recipients.dart';

void main() {
  test('members row plus self insert under another ID spelling adds you once',
      () {
    // The bug: the members list holds you as "09100001" (display-padded
    // public ID) while your own ID is "9100001", so the exact-match self
    // check misses and the self insert adds you a second time.
    final recipients = <Map<String, dynamic>>[
      {'user_id': '09100001', 'display_name': 'Vinay Mishra'},
    ];
    const selfId = '9100001';
    if (!recipients.any(
      (row) => row['user_id']?.toString() == selfId,
    )) {
      recipients.insert(0, <String, dynamic>{
        'user_id': selfId,
        'display_name': 'Vinay Mishra',
        'seat_index': 0,
      });
    }
    expect(recipients.length, 2, reason: 'exact-match check misses the other spelling');
    final deduped = dedupeGiftRecipients(recipients);
    expect(deduped.length, 1);
    expect(deduped.first['display_name'], 'Vinay Mishra');
  });

  test('the two inserts cannot both fire for the same ID spelling', () {
    // The insert checks run in sequence on the same list, so the second
    // one sees the first one's row. (This pins the behaviour the first
    // test relies on: a duplicate needs two different ID spellings.)
    final recipients = <Map<String, dynamic>>[];
    const receiverId = '9100001';
    const selfId = '9100001';
    if (receiverId.trim().isNotEmpty &&
        !recipients.any(
          (row) => row['user_id']?.toString() == receiverId,
        )) {
      recipients.insert(0, <String, dynamic>{
        'user_id': receiverId,
        'display_name': 'Vinay Mishra',
      });
    }
    if (!recipients.any(
      (row) => row['user_id']?.toString() == selfId,
    )) {
      recipients.insert(0, <String, dynamic>{
        'user_id': selfId,
        'display_name': 'Vinay Mishra',
        'seat_index': 0,
      });
    }
    expect(recipients.length, 1);
    expect(dedupeGiftRecipients(recipients).length, 1);
  });

  test('a members list that already contains a user twice shows them once',
      () {
    final deduped = dedupeGiftRecipients(<Map<String, dynamic>>[
      {'user_id': '9100001', 'display_name': 'Vinay Mishra'},
      {'user_id': '20202020', 'display_name': 'Other User'},
      {'user_id': '9100001', 'display_name': 'Vinay Mishra'},
    ]);
    expect(
      deduped.map((row) => row['user_id']).toList(),
      ['9100001', '20202020'],
    );
  });

  test('leading-zero and whitespace variants of the same id collapse to one',
      () {
    final deduped = dedupeGiftRecipients(<Map<String, dynamic>>[
      {'user_id': '09100001', 'display_name': 'Vinay Mishra'},
      {'user_id': ' 9100001 ', 'display_name': 'Vinay Mishra'},
      {'user_id': '9100001', 'display_name': 'Vinay Mishra'},
    ]);
    expect(deduped.length, 1);
    expect(giftRecipientIdKey('09100001'), '9100001');
    expect(giftRecipientIdKey(' 9100001 '), '9100001');
    expect(giftRecipientIdKey('91000001'), '91000001');
  });

  test('different users are kept, in first-seen order', () {
    final deduped = dedupeGiftRecipients(<Map<String, dynamic>>[
      {'user_id': '111', 'display_name': 'A'},
      {'user_id': '222', 'display_name': 'B'},
      {'user_id': '333', 'display_name': 'C'},
    ]);
    expect(
      deduped.map((row) => row['user_id']).toList(),
      ['111', '222', '333'],
    );
  });

  test('rows without a user_id are kept (the picker skips them when rendering)',
      () {
    final deduped = dedupeGiftRecipients(<Map<String, dynamic>>[
      {'display_name': 'No id row'},
      {'user_id': '111', 'display_name': 'A'},
    ]);
    expect(deduped.length, 2);
  });

  test('room_screen dedupes the gift recipients after the two inserts', () {
    final source = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(source, contains("import '../utils/gift_recipients.dart';"));
    final pickerStart =
        source.indexOf('Future<void> _sendGiftToSeatUser(String receiverId)');
    expect(pickerStart, greaterThanOrEqualTo(0));
    final pickerEnd =
        source.indexOf('Future<void> _showSeatMemberProfile', pickerStart);
    expect(pickerEnd, greaterThan(pickerStart));
    final picker = source.substring(pickerStart, pickerEnd);
    final dedupCall =
        picker.indexOf('recipients = dedupeGiftRecipients(recipients);');
    expect(dedupCall, greaterThanOrEqualTo(0));
    // The call runs after the self insert, so both inserts are covered.
    final selfInsert = picker.indexOf("'seat_index': mySeat,");
    expect(selfInsert, greaterThanOrEqualTo(0));
    expect(dedupCall, greaterThan(selfInsert));
  });
}
