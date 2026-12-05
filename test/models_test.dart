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
  test('normalizeCode trims, removes spaces and uppercases', () {
    expect(normalizeCode(' cc 12 '), 'CC12');
    expect(normalizeCode('Ab-3'), 'AB-3');
  });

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

  test('isManager only for manager', () {
    expect(const AppUser(uid: 'u', name: 'n', role: 'manager').isManager, true);
    expect(
      const AppUser(uid: 'u', name: 'n', role: 'supervisor').isManager,
      false,
    );
    expect(const AppUser(uid: 'u', name: 'n', role: 'x').isManager, false);
  });

  test('managerStatus', () {
    expect(managerStatus(null), 'Absent');
    expect(
      managerStatus(
        AttendanceDay(
          id: 'a',
          employeeId: 'e',
          date: 'd',
          inAt: DateTime(2026, 1, 1, 9, 42),
        ),
      ),
      'Present · In 9:42 AM',
    );
    expect(
      managerStatus(
        AttendanceDay(
          id: 'a',
          employeeId: 'e',
          date: 'd',
          inAt: DateTime(2026, 1, 1, 9, 42),
          outAt: DateTime(2026, 1, 1, 18, 5),
        ),
      ),
      'Present · In 9:42 AM · Out 6:05 PM',
    );
  });
}
