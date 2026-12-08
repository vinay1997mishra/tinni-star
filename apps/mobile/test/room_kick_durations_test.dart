// Kick popup + global Block scope (Mr. Wrong, 2026-12-08):
// - Seat-card Kick offers 2hrs / 24hrs / 7days / Permanent.
// - A Permanent kick is room-only (Block list unblock still exists).
// - A globally blocked user's room messages, gifts and entries never
//   show; the Block state reads back from the server.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/utils/room_kick_durations.dart';

void main() {
  test('kick popup offers 2hrs / 24hrs / 7days / Permanent, in order', () {
    expect(
      roomKickDurationOptions.map((option) => option.label).toList(),
      const ['2hrs', '24hrs', '7days', 'Permanent'],
    );
  });

  test(
    'kick durations are 2h / 24h / 7d in milliseconds, Permanent is null',
    () {
      expect(roomKickDurationOptions[0].durationMs, 2 * 60 * 60 * 1000);
      expect(roomKickDurationOptions[1].durationMs, 24 * 60 * 60 * 1000);
      expect(roomKickDurationOptions[2].durationMs, 7 * 24 * 60 * 60 * 1000);
      expect(roomKickDurationOptions[3].durationMs, isNull);
    },
  );

  test('the backend kicks through /room-presence/kick with duration_ms', () {
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    expect(api, contains('Future<bool> kickRoomMember('));
    expect(api, contains("'/room-presence/kick'"));
    expect(api, contains("'duration_ms': durationMs"));
  });

  test('blockedUsers reads the server string rows back as user_id maps', () {
    final api = File('lib/infra/backend_api.dart').readAsStringSync();
    final start = api.indexOf(
      'Future<List<Map<String, dynamic>>> blockedUsers(',
    );
    expect(start, isNot(-1));
    final method = api.substring(
      start,
      api.indexOf('/// Look a user up by the public ID', start),
    );
    expect(method, contains("'user_id': row.toString()"));
  });

  test('the seat-card Kick opens the duration popup, not a direct remove', () {
    final source = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(source, contains('_showKickDurationPicker(userId, name)'));
    expect(source, contains('roomKickDurationOptions'));
    expect(source, contains('Future<void> _showKickDurationPicker('));
    expect(source, contains('kickRoomMember('));
    // The seat-card Kick tile no longer removes directly.
    final kickTile = source.indexOf("title: const Text('Kick'),");
    expect(kickTile, isNot(-1));
    final tileBlock = source.substring(kickTile, kickTile + 400);
    expect(tileBlock, isNot(contains('_removeRoomMember')));
  });

  test('blocked users are hidden from room chat, gifts and entries', () {
    final source = File('lib/screens/room_screen.dart').readAsStringSync();
    // The blocked list loads on room entry and refreshes on resume.
    expect(source, contains('_loadBlockedUserIds()'));
    expect(source, contains('_blockedUserIds'));
    // Chat: incoming rows filtered, and already-shown rows vanish on
    // the next poll when their sender is blocked mid-room.
    expect(
      source,
      contains("!_isBlockedUser(row['user_id']?.toString() ?? '')"),
    );
    // Gifts: a blocked sender is skipped before charm + playback.
    expect(
      source,
      contains(
        "if (_isBlockedUser(event['sender_user_id']?.toString() ?? '')) continue;",
      ),
    );
    // Entry: a blocked arrival plays no effect and no banner.
    expect(
      source,
      contains(
        "if (_isBlockedUser(member['user_id']?.toString() ?? '')) return;",
      ),
    );
  });

  test('a permanent kick stays room-only: Block list unblock still exists', () {
    final source = File('lib/screens/room_screen.dart').readAsStringSync();
    expect(source, contains('_showRoomBlockList()'));
    expect(source, contains('unblockRoomMember('));
    expect(source, contains('ban: true'));
  });
}
