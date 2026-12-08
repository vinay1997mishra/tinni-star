/// Room kick durations (Mr. Wrong, 2026-12-08): the seat-card Kick
/// popup offers 2hrs / 24hrs / 7days / Permanent. [durationMs] is what
/// the server takes on POST /room-presence/kick; null means a
/// Permanent kick — a room_kicks row with no expiry, removed only from
/// the room Block list. A timed kick expires on its own.
class RoomKickDuration {
  const RoomKickDuration(this.label, this.durationMs);

  /// Label shown in the Kick popup, exactly as ordered.
  final String label;

  /// Kick length in milliseconds, or null for Permanent.
  final int? durationMs;
}

/// Kick durations in popup order.
const List<RoomKickDuration> roomKickDurationOptions = <RoomKickDuration>[
  RoomKickDuration('2hrs', 2 * 60 * 60 * 1000),
  RoomKickDuration('24hrs', 24 * 60 * 60 * 1000),
  RoomKickDuration('7days', 7 * 24 * 60 * 60 * 1000),
  RoomKickDuration('Permanent', null),
];
