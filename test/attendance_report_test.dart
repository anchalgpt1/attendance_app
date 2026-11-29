import 'package:attendance_app/models.dart';
import 'package:attendance_app/report/attendance_report.dart';
import 'package:flutter_test/flutter_test.dart';

Employee emp(String id, String name, [DateTime? createdAt]) => Employee(
  id: id,
  siteId: 's',
  name: name,
  faceEmbedding: const [],
  embeddingModel: 'm',
  createdAt: createdAt,
);

AttendanceDay day(
  String id,
  String empId,
  DateTime d,
  DateTime? i,
  DateTime? o,
) => AttendanceDay(
  id: id,
  employeeId: empId,
  date: dateKey(d),
  inAt: i,
  outAt: o,
);

void main() {
  final from = DateTime(2026, 11, 1);
  final to = DateTime(2026, 11, 3);

  test('sorted case-insensitively, absent/present rows', () {
    final rows = buildAttendanceRows(
      employees: [emp('z', 'Zoe'), emp('a', 'amit')],
      records: [
        day(
          '1',
          'a',
          DateTime(2026, 11, 2),
          DateTime(2026, 11, 2, 9, 42),
          DateTime(2026, 11, 2, 18, 5),
        ),
      ],
      from: from,
      to: to,
    );
    expect(rows.length, 6);
    expect(rows.take(3).map((r) => r.employeeName), everyElement('amit'));
    expect(rows.skip(3).map((r) => r.employeeName), everyElement('Zoe'));
    expect(rows.take(3).map((r) => r.present), [false, true, false]);
    expect(rows[1].date, DateTime(2026, 11, 2));
    expect(rows[1].inAt, DateTime(2026, 11, 2, 9, 42));
    expect(rows[1].outAt, DateTime(2026, 11, 2, 18, 5));
    expect(rows[0].inAt, isNull);
  });

  test('in-only doc is present with no out', () {
    final rows = buildAttendanceRows(
      employees: [emp('a', 'amit')],
      records: [
        day('1', 'a', DateTime(2026, 11, 1), DateTime(2026, 11, 1, 9), null),
      ],
      from: from,
      to: from,
    );
    expect(rows.single.present, isTrue);
    expect(rows.single.outAt, isNull);
  });

  test('registration date limits rows', () {
    final rows = buildAttendanceRows(
      employees: [
        emp('a', 'amit', DateTime(2026, 11, 2, 15)),
        emp('b', 'Ben', DateTime(2026, 11, 4)),
        emp('c', 'Cat'),
      ],
      records: [],
      from: from,
      to: to,
    );
    expect(rows.where((r) => r.employeeName == 'amit').map((r) => r.date), [
      DateTime(2026, 11, 2),
      DateTime(2026, 11, 3),
    ]);
    expect(rows.where((r) => r.employeeName == 'Ben'), isEmpty);
    expect(rows.where((r) => r.employeeName == 'Cat').length, 3);
  });

  test('a day with a record is never dropped', () {
    final rows = buildAttendanceRows(
      employees: [emp('a', 'Amit', DateTime(2026, 11, 3))],
      records: [
        day('a_1', 'a', DateTime(2026, 11, 2), DateTime(2026, 11, 2, 9), null),
      ],
      from: DateTime(2026, 11, 1),
      to: DateTime(2026, 11, 4),
    );
    expect(rows.map((r) => r.date), [
      DateTime(2026, 11, 2),
      DateTime(2026, 11, 3),
      DateTime(2026, 11, 4),
    ]);
    expect(rows.first.present, isTrue);
  });

  test('records for other employees ignored', () {
    final rows = buildAttendanceRows(
      employees: [emp('a', 'amit')],
      records: [
        day('1', 'zzz', DateTime(2026, 11, 1), DateTime(2026, 11, 1, 9), null),
      ],
      from: from,
      to: from,
    );
    expect(rows.single.present, isFalse);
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
        siteName: 'Lodha/Park',
        employeeName: 'Ramesh',
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 28),
      ),
      'LodhaPark Ramesh attendance 01-Nov-2026 to 28-Nov-2026.xlsx',
    );
  });
}
