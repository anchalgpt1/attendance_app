import 'dart:typed_data';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/models.dart';
import 'package:attendance_app/photo.dart';
import 'package:attendance_app/ui/download_attendance_screen.dart';
import 'package:attendance_app/ui/employee_screens.dart';
import 'package:attendance_app/ui/mark_attendance_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'fakes.dart';

const user = AppUser(uid: 'u1', name: 'Sup', role: 'supervisor');
const site = Site(
  id: 's1',
  name: 'Lodha Park',
  quotationNumber: 'Q',
  city: 'M',
);
const consentText =
    'Worker has agreed to their photo being used for attendance';

Uint8List validPhoto() {
  final src = img.Image(width: 40, height: 40);
  img.fill(src, color: img.ColorRgb8(10, 120, 200));
  return Uint8List.fromList(img.encodePng(src));
}

Future<void> settle(WidgetTester t) async {
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await t.pump();
}

Future<void> takePhoto(WidgetTester t) async {
  await t.tap(find.text('Take photo'));
  await t.pump();
  await settle(t);
}

bool submitEnabled(WidgetTester t) =>
    t
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Submit'))
        .onPressed !=
    null;

Future<FakeFirebaseFirestore> pumpAdd(
  WidgetTester t,
  List<Uint8List?> photos,
  List<FaceResult> faces,
) async {
  Camera.instance = FakeCamera(photos);
  FaceMatcher.instance = FakeFaceMatcher(faces);
  return pumpApp(t, const AddEmployeeScreen(user: user, site: site));
}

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

  testWidgets('camera cancelled', (t) async {
    await pumpAdd(t, [null], []);
    await takePhoto(t);
    expect(find.byType(Image), findsNothing);
    expect(find.text('No face found'), findsNothing);
    expect(find.textContaining('Could not read'), findsNothing);
    expect(submitEnabled(t), isFalse);
  });

  testWidgets('no face', (t) async {
    await pumpAdd(t, [validPhoto()], [const NoFace()]);
    await takePhoto(t);
    expect(find.text('No face found'), findsOneWidget);
    expect(submitEnabled(t), isFalse);
  });

  testWidgets('multiple faces', (t) async {
    await pumpAdd(t, [validPhoto()], [const MultipleFaces()]);
    await takePhoto(t);
    expect(find.text('More than one face'), findsOneWidget);
  });

  testWidgets('unreadable photo shows message', (t) async {
    await pumpAdd(t, [
      Uint8List.fromList([1, 2, 3]),
    ], []);
    await takePhoto(t);
    expect(find.text('Could not read photo, please retake'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('retake clears earlier error', (t) async {
    await pumpAdd(
      t,
      [validPhoto(), validPhoto()],
      [
        const NoFace(),
        const FaceFound([1.0]),
      ],
    );
    await takePhoto(t);
    expect(find.text('No face found'), findsOneWidget);
    await t.tap(find.text('Take photo'));
    await t.pump();
    await settle(t);
    expect(find.text('No face found'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('submit requires consent', (t) async {
    await pumpAdd(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 2.0]),
      ],
    );
    await t.enterText(find.byType(TextField), 'Ramesh');
    await takePhoto(t);
    expect(submitEnabled(t), isFalse);
    await t.tap(find.text(consentText));
    await t.pump();
    expect(submitEnabled(t), isTrue);
  });

  testWidgets('whitespace name', (t) async {
    await pumpAdd(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    await t.enterText(find.byType(TextField), '   ');
    await takePhoto(t);
    await t.tap(find.text(consentText));
    await t.pump();
    expect(submitEnabled(t), isFalse);
  });

  testWidgets('submit saves', (t) async {
    Camera.instance = FakeCamera([validPhoto()]);
    FaceMatcher.instance = FakeFaceMatcher([
      const FaceFound([1.0, 2.0]),
    ]);
    final fake = await pumpApp(
      t,
      const EmployeesScreen(user: user, site: site),
    );
    await t.tap(find.byTooltip('Add employee'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), ' Ramesh ');
    await takePhoto(t);
    await t.tap(find.text(consentText));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Submit'));
    await t.pumpAndSettle();
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pump();
    expect(find.byType(EmployeesScreen), findsOneWidget);
    expect(find.text('Ramesh'), findsOneWidget);
    late QuerySnapshot<Map<String, dynamic>> q;
    late QuerySnapshot<Map<String, dynamic>> ph;
    await t.runAsync(() async {
      q = await fake.collection('ATTENDANCE_employees').get();
      ph = await fake.collection('ATTENDANCE_employeePhotos').get();
    });
    final d = q.docs.single.data();
    expect(d['name'], 'Ramesh');
    expect(d['faceEmbedding'], [1.0, 2.0]);
    expect(d['embeddingModel'], 'fake-v1');
    expect(d['consentGiven'], true);
    expect(d['siteId'], 's1');
    expect(ph.docs.single.id, q.docs.single.id);
  });

  testWidgets('double tap Submit creates one employee', (t) async {
    Camera.instance = FakeCamera([validPhoto()]);
    FaceMatcher.instance = FakeFaceMatcher([
      const FaceFound([1.0]),
    ]);
    final fake = await pumpApp(
      t,
      const EmployeesScreen(user: user, site: site),
    );
    await t.tap(find.byTooltip('Add employee'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Ramesh');
    await takePhoto(t);
    await t.tap(find.text(consentText));
    await t.pump();
    final submit = find.widgetWithText(FilledButton, 'Submit');
    final onPressed = t.widget<FilledButton>(submit).onPressed!;
    onPressed();
    onPressed();
    await t.pumpAndSettle();
    expect(find.byType(EmployeesScreen), findsOneWidget);
    expect(find.byType(AddEmployeeScreen), findsNothing);
    late QuerySnapshot<Map<String, dynamic>> q;
    await t.runAsync(() async {
      q = await fake.collection('ATTENDANCE_employees').get();
    });
    expect(q.docs.length, 1);
  });

  testWidgets('camera throwing shows message', (t) async {
    Camera.instance = ThrowingCamera();
    FaceMatcher.instance = FakeFaceMatcher();
    await pumpApp(t, const AddEmployeeScreen(user: user, site: site));
    await t.tap(find.text('Take photo'));
    await t.pump();
    await settle(t);
    expect(find.text('Could not read photo, please retake'), findsOneWidget);
    expect(submitEnabled(t), isFalse);
  });

  testWidgets('double tap Take photo opens camera once', (t) async {
    await pumpAdd(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    final onPressed = t
        .widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Take photo'),
        )
        .onPressed!;
    onPressed();
    onPressed();
    await t.pump();
    await settle(t);
    expect((Camera.instance as FakeCamera).calls, 1);
    expect(find.text('Retake photo'), findsOneWidget);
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

class ThrowingCamera implements Camera {
  @override
  Future<Uint8List?> takePhoto() async => throw StateError('no permission');
}
