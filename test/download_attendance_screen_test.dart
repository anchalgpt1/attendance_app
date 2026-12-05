import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:attendance_app/models.dart';
import 'package:attendance_app/report/excel_saver.dart';
import 'package:attendance_app/repository.dart';
import 'package:attendance_app/ui/download_attendance_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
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
  Future<List<AttendanceDay>> fetchSiteAttendance(
    String siteId,
    String fromKey,
    String toKey,
  ) async => throw Exception('offline');
}

class CodeRepository extends Repository {
  CodeRepository(super.db, this.error);
  final Object error;
  @override
  Future<List<AttendanceDay>> fetchSiteAttendance(
    String siteId,
    String fromKey,
    String toKey,
  ) async => throw error;
}

/// The employees cache is empty, as on a phone that never listed workers;
/// only the server has their codes.
class EmptyCacheRepository extends Repository {
  EmptyCacheRepository(super.db);
  int serverFetches = 0;

  @override
  Stream<List<Employee>> watchAllEmployees() => Stream.value(const []);

  @override
  Future<List<Employee>> fetchAllEmployees() {
    serverFetches++;
    return super.fetchAllEmployees();
  }
}

late FakeExcelSaver saver;

Future<FakeFirebaseFirestore> pump(
  WidgetTester t, {
  Site? forSite = site,
  DateTime? now,
  bool canSave = false,
}) async {
  saver = FakeExcelSaver()..canSaveToDownloads = canSave;
  ExcelSaver.instance = saver;
  return pumpApp(
    t,
    DownloadAttendanceScreen(site: forSite, now: () => now ?? now29Nov),
  );
}

Map<String, Object?> rec(
  String emp,
  String name,
  String siteId,
  String siteName, {
  Map<String, Object?> extra = const {},
}) => {
  'employeeId': emp,
  'employeeName': name,
  'siteId': siteId,
  'siteName': siteName,
  'date': '2026-11-28',
  'inAt': Timestamp.fromDate(DateTime(2026, 11, 28, 9, 42)),
  'inByName': 'Sup',
  ...extra,
};

Future<void> seed(WidgetTester t, FakeFirebaseFirestore fake) =>
    t.runAsync(() async {
      await fake.collection('ATTENDANCE_employees').doc('e1').set({
        'name': 'Ramesh',
        'employeeCode': 'R1',
      });
      final a = fake.collection('ATTENDANCE_attendance');
      await a
          .doc('e1_2026-11-28')
          .set(
            rec(
              'e1',
              'Ramesh',
              's1',
              'Lodha Park',
              extra: {
                'inMethod': 'code',
                'outAt': Timestamp.fromDate(DateTime(2026, 11, 28, 18, 5)),
                'outByName': 'Sup2',
                'outMethod': 'code',
                'refreshments': 12.5,
                'dailyExpense': 50,
                'advance': 100,
              },
            ),
          );
      await a.doc('e2_2026-11-28').set(rec('e2', 'Suresh', 's1', 'Lodha Park'));
      await a.doc('e3_2026-11-28').set(rec('e3', 'Other', 's2', 'Elsewhere'));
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
    expect(find.text('Lodha Park'), findsOneWidget);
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
    expect(s, isNot(contains('Other')));
  });

  testWidgets('all sites download uses every site', (t) async {
    final fake = await pump(t, forSite: null);
    expect(find.text('All sites'), findsOneWidget);
    await seed(t, fake);
    await tapDownload(t);
    final (name, bytes) = saver.shared.single;
    expect(name, 'All sites attendance 28-Nov-2026 to 28-Nov-2026.xlsx');
    final s = sheet(bytes);
    expect('<row '.allMatches(s).length, 4);
    expect(s, contains('Elsewhere'));
    expect(s, contains('Lodha Park'));
  });

  testWidgets('shows offline hint', (t) async {
    await pump(t);
    expect(
      find.text(
        "Attendance marked offline appears after the supervisor's phone is back online.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('row has report columns in order', (t) async {
    final fake = await pump(t);
    await seed(t, fake);
    await tapDownload(t);
    final s = sheet(saver.shared.single.$2);
    String cell(String ref) =>
        RegExp('<c r="$ref"[^>]*><is><t[^>]*>([^<]*)</t>').firstMatch(s)?[1] ??
        '';
    expect(cell('A2'), '28 Nov 2026');
    expect(cell('B2'), 'Lodha Park');
    expect(cell('C2'), 'R1');
    expect(cell('D2'), 'Ramesh');
    expect(cell('E2'), '9:42 AM');
    expect(cell('F2'), 'Sup');
    expect(cell('G2'), 'code');
    expect(cell('H2'), '6:05 PM');
    expect(cell('I2'), 'Sup2');
    expect(cell('J2'), 'code');
    expect(cell('K2'), '12.5');
    expect(cell('L2'), '50');
    expect(cell('M2'), '100');
    // Suresh: legacy record with no code on file, no out.
    expect(cell('C3'), '');
    expect(cell('D3'), 'Suresh');
    expect(cell('G3'), 'photo');
    expect(cell('H3'), '');
    expect(cell('J3'), '');
    expect(cell('K3'), '0');
  });

  testWidgets('firestore error shows its code', (t) async {
    await pump(t);
    Repository.instance = CodeRepository(
      FakeFirebaseFirestore(),
      FirebaseException(plugin: 'cloud_firestore', code: 'failed-precondition'),
    );
    await tapDownload(t);
    expect(
      find.text('Could not download attendance: failed-precondition'),
      findsOneWidget,
    );
  });

  testWidgets('firestore unavailable shows connection message', (t) async {
    await pump(t);
    Repository.instance = CodeRepository(
      FakeFirebaseFirestore(),
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
    );
    await tapDownload(t);
    expect(
      find.text('Connect to the internet to download attendance'),
      findsOneWidget,
    );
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

  testWidgets('no attendance', (t) async {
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

  testWidgets('employee codes come from the server, not the cache', (t) async {
    final fake = await pump(t);
    await seed(t, fake);
    final repo = EmptyCacheRepository(fake);
    Repository.instance = repo;
    await tapDownload(t);
    final s = sheet(saver.shared.single.$2);
    expect(RegExp(r'<c r="C2"[^>]*><is><t[^>]*>R1</t>').hasMatch(s), isTrue);
    expect(repo.serverFetches, 1);
  });
}
