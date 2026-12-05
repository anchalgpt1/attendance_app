import 'package:attendance_app/models.dart';
import 'package:attendance_app/ui/download_attendance_screen.dart';
import 'package:attendance_app/ui/identify_worker_screen.dart';
import 'package:attendance_app/ui/site_attendance_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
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
  testWidgets('lists only today at this site, sorted by name', (t) async {
    await seed(t, supervisor);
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

  testWidgets('supervisor sees Add user attendance above the list', (t) async {
    await seed(t, supervisor);
    final add = find.text('Add user attendance');
    expect(add, findsOneWidget);
    expect(
      t.getTopLeft(add).dy,
      lessThan(t.getTopLeft(find.textContaining('Ramesh')).dy),
    );
    await t.tap(add);
    await t.pumpAndSettle();
    expect(find.byType(IdentifyWorkerScreen), findsOneWidget);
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
    await pumpApp(t, const SiteAttendanceScreen(user: supervisor, site: site));
    await t.pump();
    expect(find.text('No attendance marked today'), findsOneWidget);
    expect(find.text('Add user attendance'), findsOneWidget);
  });
}
