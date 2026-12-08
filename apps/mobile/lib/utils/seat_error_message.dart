// Maps the real server seat-take error to the message the user should see.
//
// The server never sends the short codes ('seat_request_required',
// 'seat_locked') the room screen used to check for, it throws plain
// sentences instead ("Seat is locked", "Room not found", ...). Every
// failure therefore fell through to the generic 'Seat is not available'
// and hid the real cause. This mapper knows both forms.
String seatTakeErrorMessage(String error, int seat) {
  final value = error.trim();
  if (value == 'seat_request_required' ||
      value == 'Apply for mic and wait for owner/admin approval') {
    return 'Please apply for the mic and wait for the owner/admin approval.';
  }
  if (value == 'seat_locked' || value == 'Seat is locked') {
    return 'This seat is locked.';
  }
  if (value == 'Room not found') {
    return 'This room no longer exists on the server. Please create a new room.';
  }
  if (value == 'Seat is already occupied') {
    return 'Seat ${seat + 1} is occupied.';
  }
  if (value == 'Leave your current seat first') {
    return 'Leave your current seat first.';
  }
  if (value == 'User is not in the room') {
    return 'Could not join this room. Please leave and re-enter the room.';
  }
  return 'Seat is not available.';
}
