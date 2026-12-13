import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('profile Room chip hides stale presence (90s TTL guard)', () {
    final profile = File('lib/screens/profile_screen.dart').readAsStringSync();

    // Chip still exists and opens the room.
    expect(profile, contains("Key('public-profile-room-online')"));
    expect(profile, contains('onTap: _openCurrentRoom'));

    // Stale presence must not show the chip: server sends
    // presence_last_seen + server_now, app hides when older than 90s.
    expect(profile, contains("row['presence_last_seen']"));
    expect(profile, contains("row['server_now']"));
    expect(profile, contains('serverNow - presenceLastSeen > 90000'));
  });
}
