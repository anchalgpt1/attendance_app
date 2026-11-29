import 'dart:typed_data';

import '../models.dart';
import '../ui/common.dart';
import 'xlsx_writer.dart';

class AttendanceRow {
  const AttendanceRow({
    required this.employeeName,
    required this.date,
    required this.present,
    this.inAt,
    this.outAt,
  });

  final String employeeName;
  final DateTime date;
  final bool present;
  final DateTime? inAt;
  final DateTime? outAt;
}

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

/// One row per worker per day from the earlier of `max(from, registration)`
/// and the worker's earliest record in range, to `to`; sorted by
/// name (case-insensitive) then date.
List<AttendanceRow> buildAttendanceRows({
  required List<Employee> employees,
  required List<AttendanceDay> records,
  required DateTime from,
  required DateTime to,
}) {
  final start = _d(from);
  final end = _d(to);
  final byKey = <String, AttendanceDay>{
    for (final r in records) '${r.employeeId}|${r.date}': r,
  };
  final sorted = [...employees]
    ..sort((a, b) {
      final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return c != 0 ? c : a.name.compareTo(b.name);
    });
  final rows = <AttendanceRow>[];
  for (final e in sorted) {
    var first = start;
    final created = e.createdAt;
    if (created != null && _d(created).isAfter(first)) first = _d(created);
    final startKey = dateKey(start);
    final endKey = dateKey(end);
    String? earliestKey;
    for (final r in records) {
      if (r.employeeId != e.id) continue;
      if (r.date.compareTo(startKey) < 0 || r.date.compareTo(endKey) > 0) {
        continue;
      }
      if (earliestKey == null || r.date.compareTo(earliestKey) < 0) {
        earliestKey = r.date;
      }
    }
    if (earliestKey != null) {
      final p = earliestKey.split('-').map(int.parse).toList();
      final rd = DateTime(p[0], p[1], p[2]);
      if (rd.isBefore(first)) first = rd;
    }
    for (
      var d = first;
      !d.isAfter(end);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      final rec = byKey['${e.id}|${dateKey(d)}'];
      final present = rec?.inAt != null;
      rows.add(
        AttendanceRow(
          employeeName: e.name,
          date: d,
          present: present,
          inAt: present ? rec!.inAt : null,
          outAt: present ? rec!.outAt : null,
        ),
      );
    }
  }
  return rows;
}

const attendanceHeader = [
  'Employee name',
  'Date',
  'Attendance',
  'In time',
  'Out time',
];

String _time(DateTime? t) => t == null ? '' : formatTime(t);

Uint8List buildAttendanceXlsx(List<AttendanceRow> rows) => buildXlsx(
  sheetName: 'Attendance',
  header: attendanceHeader,
  columnWidths: const [28, 14, 12, 12, 12],
  rows: [
    for (final r in rows)
      [
        r.employeeName,
        formatDayMonthYear(r.date),
        r.present ? 'Present' : 'Absent',
        _time(r.inAt),
        _time(r.outAt),
      ],
  ],
);

String _clean(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();

String _fileDate(DateTime d) => formatDayMonthYear(d).replaceAll(' ', '-');

String attendanceFileName({
  required String siteName,
  String? employeeName,
  required DateTime from,
  required DateTime to,
}) {
  final parts = [
    _clean(siteName),
    if (employeeName != null) _clean(employeeName),
  ].where((s) => s.isNotEmpty).join(' ');
  return '$parts attendance ${_fileDate(from)} to ${_fileDate(to)}.xlsx';
}
