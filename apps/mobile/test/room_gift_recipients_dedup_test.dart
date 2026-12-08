// Gift Box duplicate recipient (Mr. Wrong, 2026-12-08): in a room with
// only Mr. Wrong in it, the To: row showed his name twice ("Vinay Mishra,
// Vinay Mishra"). When the box is opened for your own ID while you are
// absent from the members list, the receiver insert and the self insert
// both add you — the picker now dedupes the recipients list by user_id,
// so one user shows once, whichever path added them.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/utils/gift_recipients.dart';

void main() {
  test('opening the box for your own ID while absent from members adds you once',
      () {
    // The exact bug: members list has no self row, receiverId is your own
    // ID, so both inserts add you.
    final recipients = <Map<String, dynamic>>[];
    const receiverId = '10121724';
    const selfId = '10121724';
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
    expect(recipients.length, 2, reason: 'both inserts fire without dedup');
    final deduped = dedupeGiftRecipients(recipients);
    expect(deduped.length, 1);
    expect(deduped.first['user_id'], '10121724');
    expect(deduped.first['display_name'], 'Vinay Mishra');
  });

  test('a members list that already contains a user twice shows them once',
      () {
    final deduped = dedupeGiftRecipients(<Map<String, dynamic>>[
      {'user_id': '10121724', 'display_name': 'Vinay Mishra'},
      {'user_id': '20202020', 'display_name': 'Other User'},
      {'user_id': '10121724', 'display_name': 'Vinay Mishra'},
    ]);
    expect(
      deduped.map((row) => row['user_id']).toList(),
      ['10121724', '20202020'],
    );
  });

  test('whitespace-padded duplicates of the same id collapse to one', () {
    final deduped = dedupeGiftRecipients(<Map<String, dynamic>>[
      {'user_id': '10121724', 'display_name': 'Vinay Mishra'},
      {'user_id': ' 10121724 ', 'display_name': 'Vinay Mishra'},
    ]);
    expect(deduped.length, 1);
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
