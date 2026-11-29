import 'package:attendance_app/models.dart';
import 'package:attendance_app/ui/common.dart';
import 'package:flutter_test/flutter_test.dart';

AttendanceDay day({DateTime? inAt, DateTime? outAt}) => AttendanceDay(
  id: 'e1_2026-11-29',
  employeeId: 'e1',
  date: '2026-11-29',
  inAt: inAt,
  outAt: outAt,
);

DateTime t(int h, int m) => DateTime(2026, 11, 29, h, m);

void main() {
  test('nextAction', () {
    expect(nextAction(null), AttendanceAction.markIn);
    expect(nextAction(day(inAt: t(9, 42))), AttendanceAction.markOut);
    expect(
      nextAction(day(inAt: t(9, 42), outAt: t(18, 5))),
      AttendanceAction.complete,
    );
  });

  test('todayStatus', () {
    expect(todayStatus(null), 'Not marked');
    expect(todayStatus(day(inAt: t(9, 42))), 'In 9:42 AM');
    expect(
      todayStatus(day(inAt: t(9, 42), outAt: t(18, 5))),
      'In 9:42 AM · Out 6:05 PM',
    );
  });

  test('dateKey pads', () {
    expect(dateKey(DateTime(2026, 3, 7, 23, 59)), '2026-03-07');
  });
}
