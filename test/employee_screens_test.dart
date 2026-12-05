import 'package:attendance_app/models.dart';
import 'package:attendance_app/ui/download_attendance_screen.dart';
import 'package:attendance_app/ui/employee_screens.dart';
import 'package:attendance_app/ui/mark_attendance_screen.dart';
import 'package:attendance_app/ui/register_user_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const user = AppUser(uid: 'u1', name: 'Sup', role: 'supervisor');
const site = Site(
  id: 's1',
  name: 'Lodha Park',
  quotationNumber: 'Q',
  city: 'M',
);

void main() {
  testWidgets('empty state', (t) async {
    await pumpApp(t, const EmployeesScreen(user: user, site: site));
    expect(find.text('No employees yet'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Add employee'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Lodha Park'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('list shows today status', (t) async {
    final fake = await pumpApp(
      t,
      const EmployeesScreen(user: user, site: site),
    );
    final today = dateKey(DateTime.now());
    await t.runAsync(() async {
      final e = fake.collection('ATTENDANCE_employees');
      final r = await e.add({'siteId': 's1', 'name': 'Ramesh'});
      await e.add({'siteId': 's1', 'name': 'Suresh'});
      final n = DateTime.now();
      await fake.collection('ATTENDANCE_attendance').doc('${r.id}_$today').set({
        'employeeId': r.id,
        'siteId': 's1',
        'date': today,
        'inAt': Timestamp.fromDate(DateTime(n.year, n.month, n.day, 9, 42)),
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    await t.pump();
    expect(find.text('Ramesh'), findsOneWidget);
    expect(find.text('In 9:42 AM'), findsOneWidget);
    expect(find.text('Not marked'), findsOneWidget);
  });

  testWidgets('Add employee opens Register user', (t) async {
    await pumpApp(t, const EmployeesScreen(user: user, site: site));
    await t.tap(find.byTooltip('Add employee'));
    await t.pumpAndSettle();
    expect(find.byType(RegisterUserScreen), findsOneWidget);
  });

  group('manager', () {
    const manager = AppUser(uid: 'm1', name: 'Mgr', role: 'manager');

    testWidgets('empty state has no add actions', (t) async {
      await pumpApp(t, const EmployeesScreen(user: manager, site: site));
      expect(find.text('No employees yet'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Add employee'), findsNothing);
      expect(find.byTooltip('Add employee'), findsNothing);
    });

    testWidgets('download action opens all-workers download', (t) async {
      await pumpApp(t, const EmployeesScreen(user: manager, site: site));
      await t.tap(find.byTooltip('Download attendance'));
      await t.pumpAndSettle();
      expect(find.byType(DownloadAttendanceScreen), findsOneWidget);
      expect(find.text('Lodha Park · All workers'), findsOneWidget);
    });

    testWidgets('statuses and row tap opens worker download', (t) async {
      final fake = await pumpApp(
        t,
        const EmployeesScreen(user: manager, site: site),
      );
      final today = dateKey(DateTime.now());
      final n = DateTime.now();
      await t.runAsync(() async {
        final e = fake.collection('ATTENDANCE_employees');
        final a = await e.add({'siteId': 's1', 'name': 'Asha'});
        final b = await e.add({'siteId': 's1', 'name': 'Bina'});
        await e.add({'siteId': 's1', 'name': 'Chitra'});
        final att = fake.collection('ATTENDANCE_attendance');
        await att.doc('${a.id}_$today').set({
          'employeeId': a.id,
          'siteId': 's1',
          'date': today,
          'inAt': Timestamp.fromDate(DateTime(n.year, n.month, n.day, 9, 42)),
          'outAt': Timestamp.fromDate(DateTime(n.year, n.month, n.day, 18, 5)),
        });
        await att.doc('${b.id}_$today').set({
          'employeeId': b.id,
          'siteId': 's1',
          'date': today,
          'inAt': Timestamp.fromDate(DateTime(n.year, n.month, n.day, 9, 42)),
        });
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pump();
      await t.pump();
      expect(find.text('Present · In 9:42 AM · Out 6:05 PM'), findsOneWidget);
      expect(find.text('Present · In 9:42 AM'), findsOneWidget);
      expect(find.text('Absent'), findsOneWidget);
      await t.tap(find.text('Asha'));
      await t.pumpAndSettle();
      expect(find.byType(MarkAttendanceScreen), findsNothing);
      expect(find.byType(DownloadAttendanceScreen), findsOneWidget);
      expect(find.text('Lodha Park · Asha'), findsOneWidget);
    });
  });
}
