import 'package:attendance_app/models.dart';
import 'package:attendance_app/repository.dart';
import 'package:attendance_app/ui/download_attendance_screen.dart';
import 'package:attendance_app/ui/mark_attendance_screen.dart';
import 'package:attendance_app/ui/site_attendance_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const supervisor = AppUser(uid: 'u1', name: 'Sup', role: 'supervisor');
const manager = AppUser(uid: 'm1', name: 'Mgr', role: 'manager');
const site = Site(
  id: 's1',
  name: 'Lodha Park',
  quotationNumber: 'Q',
  city: 'M',
);

DateTime at(int h, int m, [int dayOffset = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + dayOffset, h, m);
}

Future<void> seed(WidgetTester t, AppUser user) async {
  final fake = await pumpApp(t, SiteAttendanceScreen(user: user, site: site));
  final today = dateKey(DateTime.now());
  final yesterday = dateKey(at(9, 0, -1));
  await t.runAsync(() async {
    final col = fake.collection('ATTENDANCE_attendance');
    await col.doc('e2_$today').set({
      'employeeId': 'e2',
      'employeeName': 'Suresh',
      'siteId': 's1',
      'date': today,
      'inAt': Timestamp.fromDate(at(9, 2)),
      'outAt': Timestamp.fromDate(at(18, 10)),
    });
    await col.doc('e1_$today').set({
      'employeeId': 'e1',
      'employeeName': 'Ramesh',
      'siteId': 's1',
      'date': today,
      'inAt': Timestamp.fromDate(at(8, 30)),
    });
    await col.doc('e3_$today').set({
      'employeeId': 'e3',
      'employeeName': 'Other site',
      'siteId': 's2',
      'date': today,
      'inAt': Timestamp.fromDate(at(9, 0)),
    });
    await col.doc('e4_$yesterday').set({
      'employeeId': 'e4',
      'employeeName': 'Yesterday',
      'siteId': 's1',
      'date': yesterday,
      'inAt': Timestamp.fromDate(at(9, 0, -1)),
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await t.pump();
  await t.pump();
}

void main() {
  testWidgets('manager lists only today at this site, by name', (t) async {
    await seed(t, manager);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Lodha Park'),
      ),
      findsOneWidget,
    );
    final ramesh = find.text('Ramesh · In 8:30 AM');
    final suresh = find.text('Suresh · In 9:02 AM · Out 6:10 PM');
    expect(ramesh, findsOneWidget);
    expect(suresh, findsOneWidget);
    expect(t.getTopLeft(ramesh).dy, lessThan(t.getTopLeft(suresh).dy));
    expect(find.textContaining('Other site'), findsNothing);
    expect(find.textContaining('Yesterday'), findsNothing);
  });

  testWidgets('manager sees the list without Add user attendance', (t) async {
    await seed(t, manager);
    expect(find.text('Add user attendance'), findsNothing);
    expect(find.text('Ramesh · In 8:30 AM'), findsOneWidget);
  });

  testWidgets('manager Download previous days opens site download', (t) async {
    await pumpApp(t, const SiteAttendanceScreen(user: manager, site: site));
    await t.tap(find.text('Download previous days'));
    await t.pumpAndSettle();
    final screen = t.widget<DownloadAttendanceScreen>(
      find.byType(DownloadAttendanceScreen),
    );
    expect(screen.site?.id, 's1');
  });

  testWidgets('supervisor has no Download previous days', (t) async {
    await pumpApp(t, const SiteAttendanceScreen(user: supervisor, site: site));
    expect(find.text('Download previous days'), findsNothing);
  });

  testWidgets('empty day', (t) async {
    await pumpApp(t, const SiteAttendanceScreen(user: manager, site: site));
    await t.pump();
    expect(find.text('No attendance marked today'), findsOneWidget);
  });

  testWidgets('manager sees no search field', (t) async {
    await seed(t, manager);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Add to site'), findsNothing);
  });

  group('supervisor', () {
    late FakeFirebaseFirestore fake;

    Future<void> seedWorkers(WidgetTester t) async {
      fake = await pumpApp(
        t,
        const SiteAttendanceScreen(user: supervisor, site: site),
      );
      final today = dateKey(DateTime.now());
      await t.runAsync(() async {
        final emp = fake.collection('ATTENDANCE_employees');
        await emp.doc('e1').set({
          'name': 'Ravi',
          'employeeCode': 'RV01',
          'faceEmbedding': [0.1],
        });
        await emp.doc('e2').set({
          'name': 'Suresh',
          'employeeCode': 'CC12',
          'faceEmbedding': [0.1],
        });
        await emp.doc('e3').set({
          'name': 'Ramesh K',
          'employeeCode': 'RM03',
          'faceEmbedding': [0.1],
        });
        await emp.doc('e4').set({
          'name': 'Anil',
          'employeeCode': 'AN04',
          'faceEmbedding': [0.1],
        });
        final sw = fake.collection('ATTENDANCE_siteWorkers');
        // Re-registered since being added: the list shows the new name.
        // Partly registered: no photo yet, so never offered.
        await emp.doc('e5').set({
          'name': 'Ravindra',
          'employeeCode': 'RV05',
          'faceEmbedding': <double>[],
        });
        await sw.doc('s1_e3').set({
          'siteId': 's1',
          'employeeId': 'e3',
          'employeeName': 'Ramesh',
          'employeeCode': 'RM03',
        });
        await sw.doc('s1_e4').set({
          'siteId': 's1',
          'employeeId': 'e4',
          'employeeName': 'Anil',
          'employeeCode': 'AN04',
        });
        // Added elsewhere: not on this site.
        await sw.doc('s2_e1').set({'siteId': 's2', 'employeeId': 'e1'});
        // Employee deleted: skipped.
        await sw.doc('s1_gone').set({'siteId': 's1', 'employeeId': 'gone'});
        await fake.collection('ATTENDANCE_attendance').doc('e3_$today').set({
          'employeeId': 'e3',
          'employeeName': 'Ramesh',
          'siteId': 's1',
          'date': today,
          'inAt': Timestamp.fromDate(at(9, 2)),
          'outAt': Timestamp.fromDate(at(18, 10)),
        });
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pump();
      await t.pump();
    }

    Future<void> type(WidgetTester t, String text) async {
      await t.enterText(find.byType(TextField), text);
      await t.pump();
    }

    testWidgets('lists site workers sorted by name with status', (t) async {
      await seedWorkers(t);
      expect(
        find.widgetWithText(TextField, 'Search name or code'),
        findsOneWidget,
      );
      final anil = find.text('Anil · AN04 · Not marked');
      final ramesh = find.text('Ramesh K · RM03 · In 9:02 AM · Out 6:10 PM');
      expect(anil, findsOneWidget);
      expect(ramesh, findsOneWidget);
      expect(t.getTopLeft(anil).dy, lessThan(t.getTopLeft(ramesh).dy));
      expect(find.textContaining('Ravi'), findsNothing);
      expect(find.textContaining('Suresh'), findsNothing);
      expect(find.textContaining('gone'), findsNothing);
    });

    testWidgets('typing part of a name offers the worker', (t) async {
      await seedWorkers(t);
      await type(t, 'rav');
      expect(find.text('Ravi · RV01'), findsOneWidget);
      expect(find.textContaining('Suresh'), findsNothing);
    });

    testWidgets('typing a code with spaces offers the worker', (t) async {
      await seedWorkers(t);
      await type(t, 'cc 12');
      expect(find.text('Suresh · CC12'), findsOneWidget);
      expect(find.textContaining('Ravi'), findsNothing);
    });

    testWidgets('a partly registered worker is not offered', (t) async {
      await seedWorkers(t);
      await type(t, 'ravin');
      expect(find.text('Ravindra · RV05'), findsNothing);
      await type(t, 'rv05');
      expect(find.text('Ravindra · RV05'), findsNothing);
      expect(find.text('Ravi · RV01'), findsNothing);
    });

    testWidgets('a worker already on the site is not offered', (t) async {
      await seedWorkers(t);
      await type(t, 'ram');
      expect(find.text('Ramesh K · RM03'), findsNothing);
      await type(t, 'an04');
      expect(find.text('Anil · AN04'), findsNothing);
    });

    testWidgets('Add to site adds the worker as Not marked', (t) async {
      await seedWorkers(t);
      await type(t, 'rav');
      await t.tap(find.text('Ravi · RV01'));
      await t.pump();
      await t.tap(find.text('Add to site'));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump();
      await t.pump();
      final d = await t.runAsync(
        () => fake.collection('ATTENDANCE_siteWorkers').doc('s1_e1').get(),
      );
      expect(d!.exists, isTrue);
      expect(d['addedByUid'], 'u1');
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isEmpty);
      expect(find.text('Ravi · RV01 · Not marked'), findsOneWidget);
    });

    testWidgets('Add to site does nothing until a worker is picked', (t) async {
      await seedWorkers(t);
      await type(t, 'rav');
      await t.tap(find.text('Add to site'));
      await t.pump();
      final q = await t.runAsync(
        () => fake.collection('ATTENDANCE_siteWorkers').get(),
      );
      expect(q!.docs.where((d) => d.id == 's1_e1'), isEmpty);
    });

    testWidgets('a failed add shows a snack', (t) async {
      await seedWorkers(t);
      final original = Repository.instance;
      addTearDown(() => Repository.instance = original);
      Repository.instance = _FailingAddRepository(fake);
      await type(t, 'rav');
      await t.tap(find.text('Ravi · RV01'));
      await t.pump();
      await t.tap(find.text('Add to site'));
      await t.pump();
      await t.pump();
      expect(
        find.text('Could not add worker: Bad state: denied'),
        findsOneWidget,
      );
    });

    testWidgets("today's attendance failing shows an error, not Not marked", (
      t,
    ) async {
      await seedWorkers(t);
      Repository.instance = _FailingDayRepository(fake);
      // A fresh screen so it subscribes through the failing repository.
      await t.pumpWidget(
        const MaterialApp(
          home: SiteAttendanceScreen(
            key: ValueKey('again'),
            user: supervisor,
            site: site,
          ),
        ),
      );
      await t.pump();
      await t.pump();
      expect(find.text("Could not load today's attendance"), findsOneWidget);
      expect(find.textContaining('Not marked'), findsNothing);
      expect(find.text('Anil · AN04'), findsOneWidget);
    });

    testWidgets('an open keyboard on a short screen does not overflow', (
      t,
    ) async {
      t.view.physicalSize = const Size(360, 480);
      t.view.devicePixelRatio = 1;
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(t.view.reset);
      await seedWorkers(t);
      await type(t, 'r');
      expect(t.takeException(), isNull);
      expect(find.text('Ravi · RV01'), findsOneWidget);
    });

    testWidgets('a worker marked in at another site shows that site', (
      t,
    ) async {
      await seedWorkers(t);
      final today = dateKey(DateTime.now());
      await t.runAsync(() async {
        await fake.collection('ATTENDANCE_attendance').doc('e4_$today').set({
          'employeeId': 'e4',
          'employeeName': 'Anil',
          'siteId': 's2',
          'siteName': 'Andheri',
          'date': today,
          'inAt': Timestamp.fromDate(at(9, 2)),
        });
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pump();
      await t.pump();
      expect(find.text('Anil · AN04 · In 9:02 AM at Andheri'), findsOneWidget);
      expect(find.textContaining('Not marked'), findsNothing);
    });

    testWidgets('a worker marked in at this site shows plain In', (t) async {
      await seedWorkers(t);
      expect(
        find.text('Ramesh K · RM03 · In 9:02 AM · Out 6:10 PM'),
        findsOneWidget,
      );
      expect(find.textContaining(' at '), findsNothing);
    });

    testWidgets('tapping a worker opens marking', (t) async {
      await seedWorkers(t);
      await t.tap(find.text('Anil · AN04 · Not marked'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      final screen = t.widget<MarkAttendanceScreen>(
        find.byType(MarkAttendanceScreen),
      );
      expect(screen.employee.id, 'e4');
      expect(screen.site.id, 's1');
      expect(screen.user.uid, 'u1');
    });
  });
}

class _FailingDayRepository extends Repository {
  _FailingDayRepository(super.db);

  @override
  Stream<Map<String, AttendanceDay>> watchDay(String date) =>
      Stream.error(StateError('offline'));
}

class _FailingAddRepository extends Repository {
  _FailingAddRepository(super.db);

  @override
  Future<void> addWorkerToSite({
    required AppUser by,
    required Site site,
    required Employee employee,
  }) async => throw StateError('denied');
}
