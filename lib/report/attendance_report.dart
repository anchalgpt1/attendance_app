import 'dart:typed_data';

import '../models.dart';
import '../ui/common.dart';
import 'xlsx_writer.dart';

class AttendanceRow {
  const AttendanceRow({
    required this.date,
    required this.siteName,
    required this.employeeCode,
    required this.employeeName,
    this.inAt,
    this.inBy = '',
    this.inMethod = 'photo',
    this.outAt,
    this.outBy = '',
    this.outMethod = '',
    this.refreshments = 0,
    this.dailyExpense = 0,
    this.advance = 0,
  });

  final DateTime date;
  final String siteName;
  final String employeeCode;
  final String employeeName;
  final DateTime? inAt;
  final String inBy;
  final String inMethod;
  final DateTime? outAt;
  final String outBy;

  /// Blank when there is no out time.
  final String outMethod;
  final double refreshments;
  final double dailyExpense;
  final double advance;
}

DateTime _parseKey(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

int _ci(String a, String b) {
  final c = a.toLowerCase().compareTo(b.toLowerCase());
  return c != 0 ? c : a.compareTo(b);
}

/// One row per attendance record (no rows for absent workers), sorted by
/// date, then site name, then employee name (case-insensitive).
List<AttendanceRow> buildAttendanceRows({
  required List<AttendanceDay> records,
  required Map<String, String> codesByEmployeeId,
}) {
  final rows = [
    for (final r in records)
      AttendanceRow(
        date: _parseKey(r.date),
        siteName: r.siteName,
        employeeCode: codesByEmployeeId[r.employeeId] ?? '',
        employeeName: r.employeeName,
        inAt: r.inAt,
        inBy: r.inByName,
        inMethod: r.inMethod ?? 'photo',
        outAt: r.outAt,
        outBy: r.outAt == null ? '' : r.outByName,
        outMethod: r.outAt == null ? '' : r.outMethod ?? 'photo',
        refreshments: r.refreshments,
        dailyExpense: r.dailyExpense,
        advance: r.advance,
      ),
  ];
  rows.sort((a, b) {
    final d = a.date.compareTo(b.date);
    if (d != 0) return d;
    final s = _ci(a.siteName, b.siteName);
    return s != 0 ? s : _ci(a.employeeName, b.employeeName);
  });
  return rows;
}

const attendanceHeader = [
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
];

String _time(DateTime? t) => t == null ? '' : formatTime(t);

/// 50.0 -> "50", 12.5 -> "12.5".
String _amount(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

Uint8List buildAttendanceXlsx(List<AttendanceRow> rows) => buildXlsx(
  sheetName: 'Attendance',
  header: attendanceHeader,
  columnWidths: const [14, 22, 14, 28, 12, 20, 11, 12, 20, 11, 13, 13, 11],
  rows: [
    for (final r in rows)
      [
        formatDayMonthYear(r.date),
        r.siteName,
        r.employeeCode,
        r.employeeName,
        _time(r.inAt),
        r.inBy,
        r.inMethod,
        _time(r.outAt),
        r.outBy,
        r.outMethod,
        _amount(r.refreshments),
        _amount(r.dailyExpense),
        _amount(r.advance),
      ],
  ],
);

String _clean(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();

String _fileDate(DateTime d) => formatDayMonthYear(d).replaceAll(' ', '-');

String attendanceFileName({
  String? siteName,
  required DateTime from,
  required DateTime to,
}) {
  final parts = siteName == null ? 'All sites' : _clean(siteName);
  return '$parts attendance ${_fileDate(from)} to ${_fileDate(to)}.xlsx';
}
