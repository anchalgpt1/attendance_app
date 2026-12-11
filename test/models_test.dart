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

  test('isValidCode allows only letters, numbers, - and _', () {
    for (final ok in ['CC5', 'AB-3', 'A_1', '045']) {
      expect(isValidCode(ok), isTrue, reason: ok);
    }
    for (final bad in ['CC/045', '.', '..', '__X__', 'CC.5', 'Ç5', '']) {
      expect(isValidCode(bad), isFalse, reason: bad);
    }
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

  test('parseAmount: required, up to 2 decimals, never negative', () {
    expect(parseAmount(''), isNull);
    expect(parseAmount('  '), isNull);
    expect(parseAmount('0'), 0);
    expect(parseAmount('50'), 50);
    expect(parseAmount(' 12.5 '), 12.5);
    expect(parseAmount('0.25'), 0.25);
    for (final bad in ['abc', '-5', '1.234', '1.', '.5', '1e3', '1,000']) {
      expect(parseAmount(bad), isNull, reason: bad);
    }
  });

  test('Employee.isRegistered follows faceEmbedding', () {
    const partly = Employee(
      id: 'e',
      name: 'n',
      faceEmbedding: [],
      embeddingModel: '',
    );
    const full = Employee(
      id: 'e',
      name: 'n',
      faceEmbedding: [0.1],
      embeddingModel: 'm',
    );
    expect(partly.isRegistered, isFalse);
    expect(full.isRegistered, isTrue);
  });
}
