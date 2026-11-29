import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

final _illegalXml = RegExp('[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\uFFFE\\uFFFF]');

String _esc(String s) => s
    .replaceAll(_illegalXml, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _col(int i) => String.fromCharCode(0x41 + i); // A..Z is enough here

String _cell(int col, int row, String text, {bool bold = false}) {
  final preserve = text != text.trim() ? ' xml:space="preserve"' : '';
  final style = bold ? ' s="1"' : '';
  return '<c r="${_col(col)}$row"$style t="inlineStr">'
      '<is><t$preserve>${_esc(text)}</t></is></c>';
}

const _xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

/// Minimal single-sheet .xlsx: bold header row, inline-string cells.
Uint8List buildXlsx({
  required String sheetName,
  required List<String> header,
  required List<List<String>> rows,
  List<double>? columnWidths,
}) {
  final sheet = StringBuffer(
    '$_xmlHead<worksheet xmlns="http://schemas.openxmlformats.org/'
    'spreadsheetml/2006/main"><cols>',
  );
  for (var i = 0; i < header.length; i++) {
    final w = columnWidths != null && i < columnWidths.length
        ? columnWidths[i]
        : 18.0;
    sheet.write(
      '<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"/>',
    );
  }
  sheet.write('</cols><sheetData>');
  sheet.write('<row r="1">');
  for (var c = 0; c < header.length; c++) {
    sheet.write(_cell(c, 1, header[c], bold: true));
  }
  sheet.write('</row>');
  for (var r = 0; r < rows.length; r++) {
    final n = r + 2;
    sheet.write('<row r="$n">');
    for (var c = 0; c < rows[r].length; c++) {
      sheet.write(_cell(c, n, rows[r][c]));
    }
    sheet.write('</row>');
  }
  sheet.write('</sheetData></worksheet>');

  final files = <String, String>{
    '[Content_Types].xml':
        '$_xmlHead<Types xmlns="http://schemas.openxmlformats.org/package/'
        '2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-'
        'package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.'
        'openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="'
        'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet'
        '+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.'
        'openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>',
    '_rels/.rels':
        '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/'
        'package/2006/relationships"><Relationship Id="rId1" Type="http://'
        'schemas.openxmlformats.org/officeDocument/2006/relationships/'
        'officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml':
        '$_xmlHead<workbook xmlns="http://schemas.openxmlformats.org/'
        'spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/'
        'officeDocument/2006/relationships"><sheets><sheet name='
        '"${_esc(sheetName)}" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
        '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/'
        'package/2006/relationships"><Relationship Id="rId1" Type="http://'
        'schemas.openxmlformats.org/officeDocument/2006/relationships/'
        'worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/'
        'relationships/styles" Target="styles.xml"/></Relationships>',
    'xl/styles.xml':
        '$_xmlHead<styleSheet xmlns="http://schemas.openxmlformats.org/'
        'spreadsheetml/2006/main">'
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/>'
        '</border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" '
        'borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" '
        'borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" '
        'borderId="0" xfId="0" applyFont="1"/></cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" '
        'builtinId="0"/></cellStyles></styleSheet>',
    'xl/worksheets/sheet1.xml': sheet.toString(),
  };

  final archive = Archive();
  files.forEach((name, content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}
