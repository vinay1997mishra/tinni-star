import 'package:flutter_test/flutter_test.dart';
import 'package:tinnistar/utils/seat_error_message.dart';

void main() {
  group('seatTakeErrorMessage', () {
    test('maps the plain-sentence room-not-found error', () {
      expect(
        seatTakeErrorMessage('Room not found', 0),
        'This room no longer exists on the server. Please create a new room.',
      );
    });

    test('maps the locked seat error in both forms', () {
      expect(seatTakeErrorMessage('Seat is locked', 2), 'This seat is locked.');
      expect(seatTakeErrorMessage('seat_locked', 2), 'This seat is locked.');
    });

    test('maps the approval error in both forms', () {
      expect(
        seatTakeErrorMessage(
          'Apply for mic and wait for owner/admin approval',
          0,
        ),
        'Please apply for the mic and wait for the owner/admin approval.',
      );
      expect(
        seatTakeErrorMessage('seat_request_required', 0),
        'Please apply for the mic and wait for the owner/admin approval.',
      );
    });

    test('names the occupied seat (1-based)', () {
      expect(
        seatTakeErrorMessage('Seat is already occupied', 4),
        'Seat 5 is occupied.',
      );
    });

    test('maps the leave-current-seat and not-in-room errors', () {
      expect(
        seatTakeErrorMessage('Leave your current seat first', 0),
        'Leave your current seat first.',
      );
      expect(
        seatTakeErrorMessage('User is not in the room', 0),
        'Could not join this room. Please leave and re-enter the room.',
      );
    });

    test('falls back to the generic message for unknown errors', () {
      expect(seatTakeErrorMessage('Seat is outside the current room seat range', 0), 'Seat is not available.');
      expect(seatTakeErrorMessage('', 0), 'Seat is not available.');
    });
  });
}
