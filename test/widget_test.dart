import 'package:attendance_app/models.dart';
import 'package:attendance_app/ui/common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dateKey round-trips and pads', () {
    final d = DateTime(2026, 3, 7, 22, 15);
    expect(dateKey(d), '2026-03-07');
    expect(parseDateKey('2026-03-07'), DateTime(2026, 3, 7));
  });

  test('worked duration and formatting', () {
    final r = AttendanceRecord(
      id: 'u_2026-03-07',
      uid: 'u',
      name: 'Asha',
      date: '2026-03-07',
      checkIn: DateTime(2026, 3, 7, 9, 5),
      checkOut: DateTime(2026, 3, 7, 18, 0),
    );
    expect(r.isCheckedIn, isFalse);
    expect(formatDuration(r.worked), '8h 55m');
    expect(formatTime(DateTime(2026, 1, 1, 0, 7)), '12:07 AM');
    expect(formatTime(DateTime(2026, 1, 1, 13, 30)), '1:30 PM');
    expect(formatDate(DateTime(2026, 11, 29)), 'Sun, 29 Nov 2026');
  });
}
