import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:attendance_app/report/attendance_report.dart';
import 'package:attendance_app/report/xlsx_writer.dart';
import 'package:flutter_test/flutter_test.dart';

String _file(Archive a, String name) =>
    utf8.decode(a.findFile(name)!.content as List<int>);

void main() {
  test('contains all parts, bold header, escaped inline strings', () {
    final bytes = buildXlsx(
      sheetName: 'Sheet',
      header: ['H1', 'H2'],
      rows: [
        ['A & <B> "C" \'D\'', 'x'],
        ['  padded ', ''],
      ],
    );
    final a = ZipDecoder().decodeBytes(bytes);
    for (final n in [
      '[Content_Types].xml',
      '_rels/.rels',
      'xl/workbook.xml',
      'xl/_rels/workbook.xml.rels',
      'xl/styles.xml',
      'xl/worksheets/sheet1.xml',
    ]) {
      expect(a.findFile(n), isNotNull, reason: n);
    }
    final s = _file(a, 'xl/worksheets/sheet1.xml');
    expect(s, contains('<c r="A1" s="1" t="inlineStr">'));
    expect(s, contains('<c r="B1" s="1" t="inlineStr">'));
    expect('<row '.allMatches(s).length, 3);
    expect(s, contains('A &amp; &lt;B&gt; &quot;C&quot; &apos;D&apos;'));
    expect(s, contains('xml:space="preserve">  padded </t>'));
    expect(_file(a, 'xl/workbook.xml'), contains('name="Sheet"'));
  });

  test('attendance workbook: sheet name and header order', () {
    final a = ZipDecoder().decodeBytes(buildAttendanceXlsx([]));
    expect(_file(a, 'xl/workbook.xml'), contains('name="Attendance"'));
    final s = _file(a, 'xl/worksheets/sheet1.xml');
    final headers = [
      'Employee name',
      'Date',
      'Attendance',
      'In time',
      'Out time',
    ];
    var pos = 0;
    for (final h in headers) {
      final i = s.indexOf('>$h</t>', pos);
      expect(i, greaterThanOrEqualTo(0), reason: h);
      pos = i;
    }
  });

  test('strips XML-illegal characters and keeps Hindi text', () {
    final bytes = buildXlsx(
      sheetName: 'S',
      header: ['H'],
      rows: [
        ['Ra\u000Bm\u0000\uFFFE'],
        ['रमेश कुमार'],
      ],
    );
    final s = _file(
      ZipDecoder().decodeBytes(bytes),
      'xl/worksheets/sheet1.xml',
    );
    expect(s, contains('>Ram</t>'));
    expect(s, contains('>रमेश कुमार</t>'));
  });
}
