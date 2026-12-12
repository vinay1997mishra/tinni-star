import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/app/app_state.dart';

// Room pin + Party list order (Mr. Wrong, 2026-12-12): pinned room
// stays at its fixed number, unpinned rooms rank by gifting + online,
// only completely empty rooms are hidden.
void main() {
  RoomSummary room(
    String id, {
    int online = 1,
    int giftExp = 0,
    int? pinPosition,
  }) {
    return RoomSummary(
      id: id,
      name: 'Room $id',
      ownerName: 'Owner $id',
      ownerUserId: 'owner-$id',
      online: online,
      giftExp: giftExp,
      pinPosition: pinPosition,
    );
  }

  List<String> ids(List<RoomSummary> rooms) =>
      rooms.map((room) => room.id).toList();

  test('pinned room stays at #3 whether users are few or many', () {
    final few = orderPartyRooms([
      room('a', online: 10),
      room('b', online: 8),
      room('c', online: 1, pinPosition: 3),
      room('d', online: 6),
      room('e', online: 4),
    ]);
    expect(ids(few), ['a', 'b', 'c', 'd', 'e']);

    final many = orderPartyRooms([
      room('a', online: 10),
      room('b', online: 8),
      room('c', online: 50, pinPosition: 3),
      room('d', online: 6),
      room('e', online: 4),
    ]);
    expect(ids(many), ['a', 'b', 'c', 'd', 'e']);
  });

  test('heavy gifting with fewer people outranks a busier room; pin slot does not move', () {
    final ordered = orderPartyRooms([
      room('a', online: 10),
      room('b', online: 8),
      room('c', online: 1, pinPosition: 3),
      room('d', online: 6),
      // 2 people but 100k gifting: score 104000 > a's 20000.
      room('e', online: 2, giftExp: 100000),
    ]);
    expect(ids(ordered), ['e', 'a', 'c', 'b', 'd']);
  });

  test('only completely empty rooms are hidden, pinned or not; ordinary users only still shows', () {
    final ordered = orderPartyRooms([
      room('a', online: 10),
      room('b', online: 8),
      // Empty pinned room: hidden.
      room('c', online: 0, pinPosition: 3),
      // Ordinary users inside (owner/admin presence is not a
      // condition): shows.
      room('d', online: 6),
      room('e', online: 4),
      // Empty unpinned room: hidden.
      room('f', online: 0),
    ]);
    expect(ids(ordered), ['a', 'b', 'd', 'e']);
  });

  test('pinned room returns at its number when people come back', () {
    final ordered = orderPartyRooms([
      room('a', online: 10),
      room('b', online: 8),
      room('c', online: 2, pinPosition: 3),
      room('d', online: 6),
      room('e', online: 4),
    ]);
    expect(ids(ordered), ['a', 'b', 'c', 'd', 'e']);
  });

  test('own empty room is hidden from Party (Popular and New) but stays in Mine data', () {
    // Emulator check 2026-12-12: the signed-in user's own 0-online
    // room showed in the Party list through the own-room exception.
    // Final rule: completely empty = hidden from Party, own or not;
    // Mine/My room reads state.rooms directly, so it still shows.
    const ownEmpty = RoomSummary(
      id: 'own',
      name: 'My Empty Room',
      ownerName: 'Me',
      ownerUserId: 'me',
      online: 0,
    );
    final rooms = [ownEmpty, room('a', online: 5)];
    expect(ids(orderPartyRooms(rooms)), ['a']);
    expect(ids(orderPartyRooms(rooms, newest: true)), ['a']);
    // Mine section source (ownerUserId == userId over state.rooms)
    // is untouched by the Party ordering helper.
    final mine = rooms.where((room) => room.ownerUserId == 'me').toList();
    expect(ids(mine), ['own']);
  });

  test('newest mode keeps pin slot and hides empty rooms', () {
    final ordered = orderPartyRooms(
      [
        room('1', online: 10),
        room('2', online: 8),
        room('3', online: 1, pinPosition: 2),
        room('4', online: 0),
        room('5', online: 4),
      ],
      newest: true,
    );
    expect(ids(ordered), ['5', '3', '2', '1']);
  });
}
