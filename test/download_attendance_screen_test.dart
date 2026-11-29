import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:attendance_app/models.dart';
import 'package:attendance_app/report/excel_saver.dart';
import 'package:attendance_app/repository.dart';
import 'package:attendance_app/ui/download_attendance_screen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const site = Site(
  id: 's1',
  name: 'Lodha Park',
  quotationNumber: 'Q',
  city: 'M',
);
final now29Nov = DateTime(2026, 11, 29, 10);

class FailingRepository extends Repository {
  FailingRepository(super.db);
  @override
  Future<List<Employee>> fetchEmployeesForReport(String siteId) async =>
      throw Exception('offline');
}

late FakeExcelSaver saver;

Future<FakeFirebaseFirestore> pump(
  WidgetTester t, {
  Employee? employee,
  DateTime? now,
  bool canSave = false,
}) async {
  saver = FakeExcelSaver()..canSaveToDownloads = canSave;
  ExcelSaver.instance = saver;
  return pumpApp(
    t,
    DownloadAttendanceScreen(
      site: site,
      employee: employee,
      now: () => now ?? now29Nov,
    ),
  );
}

Future<void> seed(WidgetTester t, FakeFirebaseFirestore fake) =>
    t.runAsync(() async {
      final e = fake.collection('ATTENDANCE_employees');
      await e.doc('e1').set({'siteId': 's1', 'name': 'Ramesh'});
      await e.doc('e2').set({'siteId': 's1', 'name': 'Suresh'});
    });

Future<void> tapDownload(WidgetTester t) async {
  await t.tap(find.text('Download Excel'));
  await t.pump();
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await t.pump();
  await t.pump();
}

String sheet(Uint8List bytes) {
  final a = ZipDecoder().decodeBytes(bytes);
  final f = a.findFile('xl/worksheets/sheet1.xml')!;
  return utf8.decode(f.content as List<int>);
}

bool selected(WidgetTester t, String label) =>
    t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label)).selected;

void main() {
  testWidgets('defaults to yesterday', (t) async {
    await pump(t);
    expect(selected(t, 'Yesterday'), isTrue);
    expect(selected(t, 'Last month'), isFalse);
    expect(find.text('28 Nov 2026'), findsNWidgets(2));
    expect(find.text('Lodha Park · All workers'), findsOneWidget);
  });

  testWidgets('last month preset', (t) async {
    await pump(t);
    await t.tap(find.text('Last month'));
    await t.pump();
    expect(selected(t, 'Last month'), isTrue);
    expect(find.text('01 Oct 2026'), findsOneWidget);
    expect(find.text('31 Oct 2026'), findsOneWidget);
  });

  testWidgets('this month disabled on the 1st', (t) async {
    await pump(t, now: DateTime(2026, 12, 1, 10));
    expect(
      t
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'This month'))
          .onSelected,
      isNull,
    );
  });

  testWidgets('site download via share', (t) async {
    final fake = await pump(t);
    await seed(t, fake);
    await tapDownload(t);
    expect(saver.shared, hasLength(1));
    final (name, bytes) = saver.shared.single;
    expect(name, 'Lodha Park attendance 28-Nov-2026 to 28-Nov-2026.xlsx');
    final s = sheet(bytes);
    expect('<row '.allMatches(s).length, 3);
    expect(s, contains('Ramesh'));
    expect(s, contains('Suresh'));
  });

  testWidgets('android save to downloads', (t) async {
    final fake = await pump(t, canSave: true);
    await seed(t, fake);
    await t.tap(find.text('Download Excel'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Share'), findsOneWidget);
    await t.tap(find.text('Save to Downloads'));
    await t.pump();
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await t.pump();
    await t.pump();
    expect(saver.saved, hasLength(1));
    expect(find.textContaining('Saved to Downloads: '), findsOneWidget);
  });

  testWidgets('dismissed sheet does nothing and re-enables', (t) async {
    final fake = await pump(t, canSave: true);
    await seed(t, fake);
    await t.tap(find.text('Download Excel'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tapAt(const Offset(10, 10));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(saver.saved, isEmpty);
    expect(saver.shared, isEmpty);
    expect(
      t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });

  testWidgets('worker download', (t) async {
    final fake = await pump(
      t,
      employee: const Employee(
        id: 'e1',
        siteId: 's1',
        name: 'Ramesh',
        faceEmbedding: [],
        embeddingModel: 'm',
      ),
    );
    await seed(t, fake);
    expect(find.text('Lodha Park · Ramesh'), findsOneWidget);
    await tapDownload(t);
    final (name, bytes) = saver.shared.single;
    expect(
      name,
      'Lodha Park Ramesh attendance 28-Nov-2026 to 28-Nov-2026.xlsx',
    );
    final s = sheet(bytes);
    expect('<row '.allMatches(s).length, 2);
    expect(s, contains('Ramesh'));
    expect(s, isNot(contains('Suresh')));
  });

  testWidgets('no workers', (t) async {
    await pump(t);
    await tapDownload(t);
    expect(
      find.text('No attendance to download for this range'),
      findsOneWidget,
    );
    expect(saver.shared, isEmpty);
    expect(saver.saved, isEmpty);
  });

  testWidgets('fetch failure', (t) async {
    await pump(t);
    Repository.instance = FailingRepository(FakeFirebaseFirestore());
    await tapDownload(t);
    expect(
      find.text('Connect to the internet to download attendance'),
      findsOneWidget,
    );
    expect(saver.shared, isEmpty);
  });

  testWidgets('save error is not a connection error', (t) async {
    final fake = await pump(t);
    await seed(t, fake);
    saver.throwError = 'disk full';
    await tapDownload(t);
    expect(
      find.text('Could not download attendance: disk full'),
      findsOneWidget,
    );
  });

  testWidgets('double invoke saves once', (t) async {
    final fake = await pump(t);
    await seed(t, fake);
    final press = t.widget<FilledButton>(find.byType(FilledButton)).onPressed!;
    press();
    press();
    await t.pump();
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await t.pump();
    await t.pump();
    expect(saver.shared, hasLength(1));
  });
}
