import 'dart:typed_data';

import 'package:attendance_app/models.dart';
import 'package:attendance_app/repository.dart';
import 'package:attendance_app/ui/mark_attendance_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const user = AppUser(uid: 'u1', name: 'Sup', role: 'supervisor');
const siteA = Site(id: 'sA', name: 'Site A', quotationNumber: 'QA', city: 'M');
const siteB = Site(id: 'sB', name: 'Site B', quotationNumber: 'QB', city: 'M');

const employee = Employee(
  id: 'e1',
  name: 'Ramesh',
  employeeCode: 'CC5',
  faceEmbedding: [1.0, 0.0],
  embeddingModel: 'fake-v1',
);

Uint8List validPhoto() {
  final src = img.Image(width: 40, height: 40);
  img.fill(src, color: img.ColorRgb8(10, 120, 200));
  return Uint8List.fromList(img.encodePng(src));
}

String get today => dateKey(DateTime.now());
DateTime at(int h) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day, h);
}

Map<String, dynamic> markedIn({
  String siteId = 'sA',
  String siteName = 'Site A',
}) => {
  'employeeId': 'e1',
  'employeeName': 'Ramesh',
  'siteId': siteId,
  'siteName': siteName,
  'date': today,
  'inAt': Timestamp.fromDate(at(9)),
};

Future<void> settle(WidgetTester t) async {
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await t.pump();
}

class SpyRepository extends Repository {
  SpyRepository(super.db);
  int markIns = 0;
  int markOuts = 0;

  @override
  Future<void> markIn({
    required AppUser by,
    required Site site,
    required Employee employee,
    required DateTime at,
    required MarkMethod method,
    double? score,
  }) {
    markIns++;
    return super.markIn(
      by: by,
      site: site,
      employee: employee,
      at: at,
      method: method,
      score: score,
    );
  }

  @override
  Future<void> markOut({
    required AppUser by,
    required Site site,
    required Employee employee,
    required DateTime at,
    required MarkMethod method,
    double? score,
    required Amounts amounts,
  }) {
    markOuts++;
    return super.markOut(
      by: by,
      site: site,
      employee: employee,
      at: at,
      method: method,
      score: score,
      amounts: amounts,
    );
  }
}

class FailingAttendanceRepository extends SpyRepository {
  FailingAttendanceRepository(super.db);

  @override
  Stream<AttendanceDay?> watchAttendance(String employeeId, String date) =>
      Stream<AttendanceDay?>.error(Exception('offline'));
}

class NoPhotoRepository extends SpyRepository {
  NoPhotoRepository(super.db);

  @override
  Future<Uint8List?> getEmployeePhoto(String employeeId) async =>
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
}

const offlinePhotoNotice =
    'Registered photo not available offline — confirm name and code with the worker';

late SpyRepository spy;

Future<FakeFirebaseFirestore> pumpMark(
  WidgetTester t, {
  Site site = siteA,
  MarkMethod method = MarkMethod.code,
  PhotoMatch? match,
  Map<String, dynamic>? todayDoc,
  bool failAttendance = false,
  bool noPhoto = false,
}) async {
  // Tall enough that the amount boxes and buttons are all built.
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final fake = FakeFirebaseFirestore();
  await t.runAsync(() async {
    await fake.collection('ATTENDANCE_employeePhotos').doc('e1').set({
      'photo': Blob(validPhoto()),
    });
    if (todayDoc != null) {
      await fake
          .collection('ATTENDANCE_attendance')
          .doc('e1_$today')
          .set(todayDoc);
    }
  });
  spy = failAttendance
      ? FailingAttendanceRepository(fake)
      : noPhoto
      ? NoPhotoRepository(fake)
      : SpyRepository(fake);
  Repository.instance = spy;
  await t.pumpWidget(
    MaterialApp(
      home: MarkAttendanceScreen(
        user: user,
        site: site,
        employee: employee,
        method: method,
        match: match,
      ),
    ),
  );
  await t.pump();
  await settle(t);
  return fake;
}

Finder btn(String label) => find.widgetWithText(FilledButton, label);
Finder field(String label) => find.widgetWithText(TextField, label);

Future<void> tap(WidgetTester t, String label) async {
  await t.tap(btn(label));
  await t.pump();
  await settle(t);
}

Future<Map<String, dynamic>?> doc(WidgetTester t, FakeFirebaseFirestore f) =>
    t.runAsync<Map<String, dynamic>?>(() async {
      final d = await f
          .collection('ATTENDANCE_attendance')
          .doc('e1_$today')
          .get();
      return d.data();
    });

void main() {
  testWidgets('shows name, code and today, no Take photo', (t) async {
    await pumpMark(t);
    expect(find.text('Ramesh'), findsWidgets);
    expect(find.text('CC5'), findsOneWidget);
    expect(find.text('In: —    Out: —'), findsOneWidget);
    expect(find.text('Take photo'), findsNothing);
    expect(btn('Mark In'), findsOneWidget);
    expect(find.text('Not the correct user'), findsNothing);
    expect(field('Advance'), findsNothing);
  });

  testWidgets('Mark Out shows the three amount boxes', (t) async {
    await pumpMark(t, todayDoc: markedIn());
    expect(btn('Mark Out'), findsOneWidget);
    for (final label in ['Refreshments', 'Daily expense', 'Advance']) {
      expect(field(label), findsOneWidget);
      expect(
        t.widget<TextField>(field(label)).keyboardType,
        const TextInputType.numberWithOptions(decimal: true),
      );
    }
  });

  for (final bad in ['abc', '-5', '1.234']) {
    testWidgets('invalid advance "$bad" blocks Mark Out', (t) async {
      final f = await pumpMark(t, todayDoc: markedIn());
      await t.enterText(field('Advance'), bad);
      await tap(t, 'Mark Out');
      expect(find.text('Enter a valid amount'), findsOneWidget);
      expect(spy.markOuts, 0);
      expect((await doc(t, f))!['outAt'], isNull);
    });
  }

  testWidgets('blank amounts save 0.0', (t) async {
    final f = await pumpMark(t, todayDoc: markedIn());
    await tap(t, 'Mark Out');
    final d = (await doc(t, f))!;
    expect(d['outAt'], isNotNull);
    expect(d['outMethod'], 'code');
    expect(d.containsKey('outScore'), isFalse);
    expect(d['refreshments'], 0.0);
    expect(d['dailyExpense'], 0.0);
    expect(d['advance'], 0.0);
  });

  testWidgets('amounts save as numbers', (t) async {
    final f = await pumpMark(t, todayDoc: markedIn());
    await t.enterText(field('Refreshments'), '50');
    await t.enterText(field('Daily expense'), ' 12.5 ');
    await t.enterText(field('Advance'), '100.25');
    await tap(t, 'Mark Out');
    final d = (await doc(t, f))!;
    expect(d['refreshments'], 50.0);
    expect(d['dailyExpense'], 12.5);
    expect(d['advance'], 100.25);
  });

  testWidgets('photo Mark Out records method and score', (t) async {
    final f = await pumpMark(
      t,
      todayDoc: markedIn(),
      method: MarkMethod.photo,
      match: PhotoMatch(score: 0.8, at: DateTime.now(), photo: validPhoto()),
    );
    await tap(t, 'Mark Out');
    final d = (await doc(t, f))!;
    expect(d['outMethod'], 'photo');
    expect(d['outScore'], 0.8);
  });

  testWidgets('complete day says so and has no mark button', (t) async {
    await pumpMark(
      t,
      todayDoc: {...markedIn(), 'outAt': Timestamp.fromDate(at(18))},
    );
    expect(find.text('Attendance complete for today'), findsOneWidget);
    expect(btn('Mark In'), findsNothing);
    expect(btn('Mark Out'), findsNothing);
    expect(field('Advance'), findsNothing);
  });

  testWidgets('marked in at another site: shows it, Mark Out updates it', (
    t,
  ) async {
    final f = await pumpMark(t, site: siteB, todayDoc: markedIn());
    expect(find.text('Marked in at Site A'), findsOneWidget);
    await tap(t, 'Mark Out');
    final d = (await doc(t, f))!;
    expect(d['outAt'], isNotNull);
    expect(d['siteId'], 'sA');
    expect(d['siteName'], 'Site A');
  });

  testWidgets('same site: no "Marked in at"', (t) async {
    await pumpMark(t, todayDoc: markedIn());
    expect(find.textContaining('Marked in at'), findsNothing);
  });

  testWidgets('double tap writes once', (t) async {
    await pumpMark(t);
    final onPressed = t.widget<FilledButton>(btn('Mark In')).onPressed!;
    onPressed();
    onPressed();
    await t.pump();
    await settle(t);
    expect(spy.markIns, 1);
  });

  testWidgets('going to background clears the photo match', (t) async {
    final f = await pumpMark(
      t,
      method: MarkMethod.photo,
      match: PhotoMatch(score: 0.9, at: DateTime.now(), photo: validPhoto()),
    );
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await tap(t, 'Mark In');
    expect(spy.markIns, 0);
    expect(await doc(t, f), isNull);
    expect(find.text('Photo expired, please take a new photo'), findsOneWidget);
  });

  testWidgets('match just inside the lifetime still writes', (t) async {
    await pumpMark(
      t,
      method: MarkMethod.photo,
      match: PhotoMatch(
        score: 0.9,
        at: DateTime.now().subtract(const Duration(minutes: 1, seconds: 50)),
        photo: validPhoto(),
      ),
    );
    await tap(t, 'Mark In');
    expect(spy.markIns, 1);
  });

  testWidgets('attendance stream error shows an error, not a spinner', (
    t,
  ) async {
    await pumpMark(t, failAttendance: true);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.text('Could not load attendance. Check your connection.'),
      findsOneWidget,
    );
    expect(btn('Mark In'), findsNothing);
  });

  testWidgets('registered photo unavailable shows a notice', (t) async {
    await pumpMark(t, noPhoto: true);
    expect(find.text(offlinePhotoNotice), findsOneWidget);
    expect(btn('Mark In'), findsOneWidget);
  });

  testWidgets('registered photo shown: no offline notice', (t) async {
    await pumpMark(t);
    expect(find.text(offlinePhotoNotice), findsNothing);
  });
}
