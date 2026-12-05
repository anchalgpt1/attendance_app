import 'package:attendance_app/models.dart';
import 'package:attendance_app/ui/download_attendance_screen.dart';
import 'package:attendance_app/ui/site_attendance_screen.dart';
import 'package:attendance_app/ui/sites_screens.dart';
import 'package:attendance_app/report/excel_saver.dart';
import 'package:attendance_app/repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

late FakeExcelSaver saver;

const user = AppUser(uid: 'u1', name: 'Sup', role: 'supervisor');

Future<void> enterFields(WidgetTester t, List<String> v) async {
  final f = find.byType(TextField);
  for (var i = 0; i < 3; i++) {
    await t.enterText(f.at(i), v[i]);
  }
  await t.pump();
}

class FailingRepo extends Repository {
  FailingRepo(super.db);

  @override
  ({String id, Future<void> saved}) createSite({
    required AppUser by,
    required String name,
    required String quotationNumber,
    required String city,
  }) => (id: 'x', saved: Future<void>.error('boom'));
}

void main() {
  testWidgets('failed write shows snack bar', (t) async {
    final fake = await pumpApp(t, const SitesScreen(user: user));
    Repository.instance = FailingRepo(fake);
    await t.tap(find.byTooltip('Register site'));
    await t.pumpAndSettle();
    await enterFields(t, ['A', 'Q', 'C']);
    await t.tap(find.widgetWithText(FilledButton, 'Submit'));
    await t.pumpAndSettle();
    expect(find.byType(SitesScreen), findsOneWidget);
    expect(find.textContaining('Could not save site'), findsOneWidget);
  });

  testWidgets('double tap Submit creates one site', (t) async {
    final fake = await pumpApp(t, const SitesScreen(user: user));
    await t.tap(find.byTooltip('Register site'));
    await t.pumpAndSettle();
    await enterFields(t, ['A', 'Q', 'C']);
    final submit = find.widgetWithText(FilledButton, 'Submit');
    final onPressed = t.widget<FilledButton>(submit).onPressed!;
    onPressed();
    onPressed();
    await t.pumpAndSettle();
    expect(find.byType(SitesScreen), findsOneWidget);
    expect(find.byType(RegisterSiteScreen), findsNothing);
    late QuerySnapshot<Map<String, dynamic>> q;
    await t.runAsync(() async {
      q = await fake.collection('ATTENDANCE_sites').get();
    });
    expect(q.docs.length, 1);
  });

  testWidgets('empty state', (t) async {
    await pumpApp(t, const SitesScreen(user: user));
    expect(find.text('No sites yet'), findsOneWidget);
    expect(find.text('Register a new site'), findsOneWidget);
  });

  testWidgets('list row', (t) async {
    final fake = await pumpApp(t, const SitesScreen(user: user));
    await t.runAsync(() async {
      await fake.collection('ATTENDANCE_sites').add({
        'name': 'Lodha Park',
        'quotationNumber': 'Q-1042',
        'city': 'Mumbai',
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    expect(find.text('Lodha Park'), findsOneWidget);
    expect(find.textContaining('Q-1042'), findsOneWidget);
  });

  testWidgets('app bar add action', (t) async {
    await pumpApp(t, const SitesScreen(user: user));
    await t.tap(find.byTooltip('Register site'));
    await t.pumpAndSettle();
    expect(find.byType(RegisterSiteScreen), findsOneWidget);
  });

  testWidgets('submit disabled for blanks', (t) async {
    await pumpApp(t, const RegisterSiteScreen(user: user));
    await enterFields(t, ['  ', 'Q-1', 'Pune']);
    final b = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Submit'),
    );
    expect(b.onPressed, isNull);
  });

  testWidgets('submit saves trimmed and returns', (t) async {
    final fake = await pumpApp(t, const SitesScreen(user: user));
    await t.tap(find.byTooltip('Register site'));
    await t.pumpAndSettle();
    await enterFields(t, [' Lodha Park ', 'Q-1042', 'Mumbai']);
    await t.tap(find.widgetWithText(FilledButton, 'Submit'));
    await t.pumpAndSettle();
    final docs = await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return (await fake.collection('ATTENDANCE_sites').get()).docs;
    });
    await t.pump();
    expect(find.byType(SitesScreen), findsOneWidget);
    expect(find.text('Lodha Park'), findsOneWidget);
    expect(docs!.single['name'], 'Lodha Park');
    expect(docs.single['createdByUid'], 'u1');
  });

  group('manager', () {
    const manager = AppUser(uid: 'm1', name: 'Mgr', role: 'manager');

    testWidgets('empty state has no register actions', (t) async {
      await pumpApp(t, const SitesScreen(user: manager));
      expect(find.text('No sites yet'), findsOneWidget);
      expect(find.text('Register a new site'), findsNothing);
      expect(find.byTooltip('Register site'), findsNothing);
    });

    testWidgets('lists sites and opens the site screen', (t) async {
      final fake = await pumpApp(t, const SitesScreen(user: manager));
      await t.runAsync(() async {
        await fake.collection('ATTENDANCE_sites').add({
          'name': 'Lodha Park',
          'quotationNumber': 'Q1',
          'city': 'Mumbai',
        });
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pump();
      await t.pump();
      expect(find.byTooltip('Register site'), findsNothing);
      await t.tap(find.text('Lodha Park'));
      await t.pumpAndSettle();
      expect(find.byType(SiteAttendanceScreen), findsOneWidget);
    });

    testWidgets('Download all sites opens the all-sites download', (t) async {
      final fake = await pumpApp(t, const SitesScreen(user: manager));
      expect(find.byTooltip('Register site'), findsNothing);
      expect(find.byTooltip('Download all sites'), findsOneWidget);
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      await t.runAsync(() async {
        await fake.collection('ATTENDANCE_attendance').doc('e1_x').set({
          'employeeId': 'e1',
          'employeeName': 'Ramesh',
          'siteId': 's1',
          'siteName': 'Lodha Park',
          'date': dateKey(yesterday),
          'inAt': Timestamp.fromDate(yesterday),
        });
      });
      saver = FakeExcelSaver()..canSaveToDownloads = false;
      ExcelSaver.instance = saver;
      await t.tap(find.byTooltip('Download all sites'));
      await t.pumpAndSettle();
      final screen = t.widget<DownloadAttendanceScreen>(
        find.byType(DownloadAttendanceScreen),
      );
      expect(screen.site, isNull);
      expect(find.text('All sites'), findsOneWidget);
      await t.tap(find.text('Download Excel'));
      await t.pump();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await t.pump();
      await t.pump();
      expect(find.textContaining('Could not'), findsNothing);
      expect(find.textContaining('No attendance'), findsNothing);
      expect(find.textContaining('Connect'), findsNothing);
      expect(saver.shared.single.$1, startsWith('All sites attendance'));
    });
  });
}
