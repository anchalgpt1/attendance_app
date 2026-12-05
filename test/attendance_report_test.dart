import 'package:attendance_app/models.dart';
import 'package:attendance_app/report/attendance_report.dart';
import 'package:flutter_test/flutter_test.dart';

AttendanceDay day(
  String empId,
  String name,
  DateTime d, {
  String site = 'Lodha Park',
  DateTime? outAt,
  String? inMethod,
  String? outMethod,
  double refreshments = 0,
  double dailyExpense = 0,
  double advance = 0,
}) => AttendanceDay(
  id: '${empId}_${dateKey(d)}',
  employeeId: empId,
  employeeName: name,
  siteName: site,
  date: dateKey(d),
  inAt: DateTime(d.year, d.month, d.day, 9),
  outAt: outAt,
  inByName: 'Sup',
  outByName: 'Sup2',
  inMethod: inMethod,
  outMethod: outMethod,
  refreshments: refreshments,
  dailyExpense: dailyExpense,
  advance: advance,
);

void main() {
  test('header order', () {
    expect(attendanceHeader, [
      'Date',
      'Site',
      'Employee code',
      'Employee name',
      'In time',
      'In by',
      'In method',
      'Out time',
      'Out by',
      'Out method',
      'Refreshments',
      'Daily expense',
      'Advance',
    ]);
  });

  test('code and legacy records map to rows, sorted by date', () {
    final rows = buildAttendanceRows(
      records: [
        day(
          'b',
          'Ben',
          DateTime(2026, 11, 3),
          inMethod: 'code',
          outAt: DateTime(2026, 11, 3, 18),
          outMethod: 'code',
          refreshments: 12.5,
          dailyExpense: 50,
          advance: 100,
        ),
        day('a', 'Amit', DateTime(2026, 11, 2)),
      ],
      codesByEmployeeId: {'a': 'A1', 'b': 'B2'},
    );
    expect(rows.map((r) => r.date), [
      DateTime(2026, 11, 2),
      DateTime(2026, 11, 3),
    ]);
    final legacy = rows[0];
    expect(legacy.inMethod, 'photo');
    expect(legacy.outAt, isNull);
    expect(legacy.outMethod, '');
    expect(legacy.outBy, '');
    expect(legacy.employeeCode, 'A1');
    final coded = rows[1];
    expect(coded.inMethod, 'code');
    expect(coded.outMethod, 'code');
    expect(coded.outBy, 'Sup2');
    expect(coded.employeeCode, 'B2');
    expect(coded.refreshments, 12.5);
    expect(coded.dailyExpense, 50);
    expect(coded.advance, 100);
  });

  test('out without method reads as photo; unknown code is blank', () {
    final rows = buildAttendanceRows(
      records: [
        day(
          'a',
          'Amit',
          DateTime(2026, 11, 2),
          outAt: DateTime(2026, 11, 2, 17),
        ),
      ],
      codesByEmployeeId: {},
    );
    expect(rows.single.outMethod, 'photo');
    expect(rows.single.employeeCode, '');
  });

  test('sorted by date, site, name; one row per record only', () {
    final d = DateTime(2026, 11, 2);
    final rows = buildAttendanceRows(
      records: [
        day('z', 'Zoe', d, site: 'A site'),
        day('x', 'amit', d, site: 'B site'),
        day('y', 'Bob', d, site: 'A site'),
        day('w', 'Early', DateTime(2026, 11, 1), site: 'Z site'),
      ],
      codesByEmployeeId: {'q': 'Q9'},
    );
    expect(rows.map((r) => r.employeeName), ['Early', 'Bob', 'Zoe', 'amit']);
  });

  test('file name', () {
    expect(
      attendanceFileName(
        siteName: 'Lodha/Park',
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 28),
      ),
      'LodhaPark attendance 01-Nov-2026 to 28-Nov-2026.xlsx',
    );
    expect(
      attendanceFileName(
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 28),
      ),
      'All sites attendance 01-Nov-2026 to 28-Nov-2026.xlsx',
    );
  });
}
