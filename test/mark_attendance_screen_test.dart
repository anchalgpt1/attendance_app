import 'dart:async';
import 'dart:typed_data';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/models.dart';
import 'package:attendance_app/photo.dart';
import 'package:attendance_app/repository.dart';
import 'package:attendance_app/ui/mark_attendance_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'fakes.dart';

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

const matchFace = FaceFound([1.0, 0.0]);
const otherFace = FaceFound([0.0, 1.0]);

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

/// Lets real async work (photo prep, fake Firestore) and route transitions
/// finish.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 2; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await t.pump(const Duration(milliseconds: 400));
  }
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

class _ThrowingFaceMatcher extends FakeFaceMatcher {
  @override
  Future<FaceResult> analyze(Uint8List preparedJpeg) async =>
      throw StateError('model failed');
}

const offlinePhotoNotice =
    'Registered photo not available offline — confirm name and code with the worker';

late SpyRepository spy;

Future<FakeFirebaseFirestore> pumpMark(
  WidgetTester t, {
  Site site = siteA,
  List<FaceResult> faces = const [],
  Employee worker = employee,
  Map<String, dynamic>? todayDoc,
  bool failAttendance = false,
  bool noPhoto = false,
  DateTime Function()? now,
}) async {
  // Tall enough that the amount boxes and buttons are all built.
  t.view.physicalSize = const Size(800, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  Camera.instance = FakeCamera([for (final _ in faces) validPhoto()]);
  FaceMatcher.instance = FakeFaceMatcher([...faces]);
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
  // A root route underneath, so a finished mark can be seen to pop.
  await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('root'))));
  unawaited(
    t
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (_) => MarkAttendanceScreen(
              user: user,
              site: site,
              employee: worker,
              now: now ?? DateTime.now,
            ),
          ),
        ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  await settle(t);
  return fake;
}

Finder btn(String label) => find.widgetWithText(FilledButton, label);
Finder field(String label) => find.widgetWithText(TextField, label);
Finder codeField() => field('CC employee code');

bool enabled(WidgetTester t, String label) =>
    t.widget<FilledButton>(btn(label)).onPressed != null;

Future<void> tap(WidgetTester t, String label) async {
  await t.tap(find.text(label));
  await t.pump();
  await settle(t);
}

/// Takes a photo that fails to match, opens Mark by code and types [code].
Future<void> markByCode(WidgetTester t, String code) async {
  await tap(t, 'Take photo');
  await tap(t, 'Mark by code');
  await t.enterText(codeField(), code);
  await t.pump();
}

Future<Map<String, dynamic>?> doc(WidgetTester t, FakeFirebaseFirestore f) =>
    t.runAsync<Map<String, dynamic>?>(() async {
      final d = await f
          .collection('ATTENDANCE_attendance')
          .doc('e1_$today')
          .get();
      return d.data();
    });

Future<List<Map<String, dynamic>>> mismatches(
  WidgetTester t,
  FakeFirebaseFirestore f,
) async =>
    (await t.runAsync(() => f.collection('ATTENDANCE_photoMismatches').get()))!
        .docs
        .map((d) => d.data())
        .toList();

void main() {
  testWidgets('shows name, code, today and Take photo; Mark In disabled', (
    t,
  ) async {
    await pumpMark(t);
    expect(find.text('Ramesh'), findsWidgets);
    expect(find.text('CC5'), findsOneWidget);
    expect(find.text('In: —    Out: —'), findsOneWidget);
    expect(find.text('Take photo'), findsOneWidget);
    expect(enabled(t, 'Mark In'), isFalse);
    expect(find.text('Mark by code'), findsNothing);
    expect(find.text('Not the correct user'), findsNothing);
    expect(field('Advance'), findsNothing);
  });

  testWidgets('matched photo: Mark In records photo and score, pops', (
    t,
  ) async {
    final f = await pumpMark(t, faces: [matchFace]);
    await tap(t, 'Take photo');
    expect(find.text('Retake photo'), findsOneWidget);
    expect(enabled(t, 'Mark In'), isTrue);
    await tap(t, 'Mark In');
    final d = (await doc(t, f))!;
    expect(d['inMethod'], 'photo');
    expect(d['inScore'], 1.0);
    expect(d['siteId'], 'sA');
    expect(find.byType(MarkAttendanceScreen), findsNothing);
  });

  testWidgets('non-matching photo records a mismatch and offers code', (
    t,
  ) async {
    final f = await pumpMark(t, faces: [otherFace]);
    await tap(t, 'Take photo');
    expect(find.text('Photo does not match'), findsOneWidget);
    expect(find.text('Retake photo'), findsOneWidget);
    expect(enabled(t, 'Mark In'), isFalse);
    expect(find.text('Mark by code'), findsOneWidget);
    final m = (await mismatches(t, f)).single;
    expect(m['action'], 'in');
    expect(m['employeeId'], 'e1');
    expect(m['siteId'], 'sA');
    expect(m['score'], 0.0);
    expect(m['photo'], isNotNull);
    expect(await doc(t, f), isNull);
  });

  testWidgets('non-matching photo at Mark Out records action out', (t) async {
    final f = await pumpMark(t, faces: [otherFace], todayDoc: markedIn());
    await tap(t, 'Take photo');
    expect((await mismatches(t, f)).single['action'], 'out');
    expect(enabled(t, 'Mark Out'), isFalse);
  });

  testWidgets('incompatible model: re-register message and Mark by code', (
    t,
  ) async {
    final f = await pumpMark(
      t,
      faces: [
        const FaceFound([1.0, 0.0, 0.0]),
      ],
    );
    await tap(t, 'Take photo');
    expect(
      find.text("This worker's photo needs to be registered again"),
      findsOneWidget,
    );
    expect(find.text('Mark by code'), findsOneWidget);
    expect(enabled(t, 'Mark In'), isFalse);
    expect(await mismatches(t, f), isEmpty);
  });

  testWidgets('no face and more than one face keep their messages', (t) async {
    final f = await pumpMark(t, faces: [const NoFace(), const MultipleFaces()]);
    await tap(t, 'Take photo');
    expect(find.text('No face found'), findsOneWidget);
    await tap(t, 'Retake photo');
    expect(find.text('More than one face'), findsOneWidget);
    expect(find.text('Mark by code'), findsNothing);
    expect(enabled(t, 'Mark In'), isFalse);
    expect(await mismatches(t, f), isEmpty);
  });

  testWidgets('could not read photo: Mark by code works with the right code', (
    t,
  ) async {
    final f = await pumpMark(t, faces: [matchFace]);
    FaceMatcher.instance = _ThrowingFaceMatcher();
    await tap(t, 'Take photo');
    expect(find.text('Could not read photo, please retake'), findsOneWidget);
    expect(enabled(t, 'Mark In'), isFalse);
    await tap(t, 'Mark by code');
    await t.enterText(codeField(), 'CC6');
    await t.pump();
    expect(find.text('Code does not match this worker'), findsOneWidget);
    expect(enabled(t, 'Mark In'), isFalse);
    await t.enterText(codeField(), 'cc5');
    await t.pump();
    expect(enabled(t, 'Mark In'), isTrue);
    await tap(t, 'Mark In');
    expect((await doc(t, f))!['inMethod'], 'code');
    expect(await mismatches(t, f), isEmpty);
  });

  testWidgets('camera cancelled does nothing', (t) async {
    await pumpMark(t);
    Camera.instance = FakeCamera([null]);
    await tap(t, 'Take photo');
    expect(find.text('Take photo'), findsOneWidget);
    expect(enabled(t, 'Mark In'), isFalse);
  });

  testWidgets('Mark by code with the right code (lowercase) records code', (
    t,
  ) async {
    final f = await pumpMark(t, faces: [otherFace]);
    await markByCode(t, ' cc5 ');
    expect(find.text('Code does not match this worker'), findsNothing);
    expect(enabled(t, 'Mark In'), isTrue);
    await tap(t, 'Mark In');
    final d = (await doc(t, f))!;
    expect(d['inMethod'], 'code');
    expect(d.containsKey('inScore'), isFalse);
    expect(find.byType(MarkAttendanceScreen), findsNothing);
  });

  for (final (name, code) in [
    ('a wrong code', 'CC6'),
    ("another worker's code", 'CC12'),
  ]) {
    testWidgets('Mark by code with $name writes nothing', (t) async {
      final f = await pumpMark(t, faces: [otherFace]);
      await markByCode(t, code);
      expect(find.text('Code does not match this worker'), findsOneWidget);
      expect(enabled(t, 'Mark In'), isFalse);
      await t.tap(btn('Mark In'));
      await settle(t);
      expect(spy.markIns, 0);
      expect(await doc(t, f), isNull);
    });
  }

  testWidgets('a worker with no code cannot be marked by an empty code', (
    t,
  ) async {
    await pumpMark(
      t,
      faces: [otherFace],
      worker: const Employee(
        id: 'e1',
        name: 'Ramesh',
        employeeCode: '',
        faceEmbedding: [1.0, 0.0],
        embeddingModel: 'fake-v1',
      ),
    );
    await markByCode(t, '  ');
    expect(enabled(t, 'Mark In'), isFalse);
  });

  testWidgets('matched photo after 3 minutes expires and writes nothing', (
    t,
  ) async {
    var clock = DateTime.now();
    final f = await pumpMark(t, faces: [matchFace], now: () => clock);
    await tap(t, 'Take photo');
    clock = clock.add(const Duration(minutes: 3));
    await tap(t, 'Mark In');
    expect(find.text('Photo expired, please take a new photo'), findsOneWidget);
    expect(spy.markIns, 0);
    expect(await doc(t, f), isNull);
    expect(enabled(t, 'Mark In'), isFalse);
  });

  testWidgets('match just inside the lifetime still writes', (t) async {
    var clock = DateTime.now();
    await pumpMark(t, faces: [matchFace], now: () => clock);
    await tap(t, 'Take photo');
    clock = clock.add(const Duration(minutes: 1, seconds: 50));
    await tap(t, 'Mark In');
    expect(spy.markIns, 1);
  });

  testWidgets('going to background clears the photo match', (t) async {
    final f = await pumpMark(t, faces: [matchFace]);
    await tap(t, 'Take photo');
    expect(enabled(t, 'Mark In'), isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(enabled(t, 'Mark In'), isFalse);
    expect(await doc(t, f), isNull);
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
      final f = await pumpMark(t, faces: [matchFace], todayDoc: markedIn());
      await tap(t, 'Take photo');
      await t.enterText(field('Advance'), bad);
      await tap(t, 'Mark Out');
      expect(find.text('Enter a valid amount'), findsOneWidget);
      expect(spy.markOuts, 0);
      expect((await doc(t, f))!['outAt'], isNull);
    });
  }

  testWidgets('amount boxes start at 0', (t) async {
    await pumpMark(t, todayDoc: markedIn());
    for (final label in ['Refreshments', 'Daily expense', 'Advance']) {
      expect(t.widget<TextField>(field(label)).controller!.text, '0');
    }
  });

  testWidgets('a cleared amount is required and blocks Mark Out', (t) async {
    final f = await pumpMark(t, faces: [matchFace], todayDoc: markedIn());
    await tap(t, 'Take photo');
    await t.enterText(field('Daily expense'), '');
    await tap(t, 'Mark Out');
    expect(find.text('Enter an amount'), findsOneWidget);
    expect(spy.markOuts, 0);
    expect((await doc(t, f))!['outAt'], isNull);
  });

  testWidgets('code Mark Out with default amounts saves 0.0', (t) async {
    final f = await pumpMark(t, faces: [otherFace], todayDoc: markedIn());
    await markByCode(t, 'cc5');
    await tap(t, 'Mark Out');
    final d = (await doc(t, f))!;
    expect(d['outAt'], isNotNull);
    expect(d['outMethod'], 'code');
    expect(d.containsKey('outScore'), isFalse);
    expect(d['refreshments'], 0.0);
    expect(d['dailyExpense'], 0.0);
    expect(d['advance'], 0.0);
  });

  testWidgets('photo Mark Out saves amounts, method and score', (t) async {
    final f = await pumpMark(t, faces: [matchFace], todayDoc: markedIn());
    await tap(t, 'Take photo');
    await t.enterText(field('Refreshments'), '50');
    await t.enterText(field('Daily expense'), ' 12.5 ');
    await t.enterText(field('Advance'), '100.25');
    await tap(t, 'Mark Out');
    final d = (await doc(t, f))!;
    expect(d['outMethod'], 'photo');
    expect(d['outScore'], 1.0);
    expect(d['refreshments'], 50.0);
    expect(d['dailyExpense'], 12.5);
    expect(d['advance'], 100.25);
  });

  testWidgets('complete day says so; no photo or mark button', (t) async {
    await pumpMark(
      t,
      todayDoc: {...markedIn(), 'outAt': Timestamp.fromDate(at(18))},
    );
    expect(find.text('Attendance complete for today'), findsOneWidget);
    expect(btn('Mark In'), findsNothing);
    expect(btn('Mark Out'), findsNothing);
    expect(find.text('Take photo'), findsNothing);
    expect(field('Advance'), findsNothing);
  });

  testWidgets('marked in at another site: shows it, Mark Out updates it', (
    t,
  ) async {
    final f = await pumpMark(
      t,
      site: siteB,
      faces: [matchFace],
      todayDoc: markedIn(),
    );
    expect(find.text('Marked in at Site A'), findsOneWidget);
    await tap(t, 'Take photo');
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
    await pumpMark(t, faces: [matchFace]);
    await tap(t, 'Take photo');
    final onPressed = t.widget<FilledButton>(btn('Mark In')).onPressed!;
    onPressed();
    onPressed();
    await t.pump();
    await settle(t);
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
    expect(find.text('Take photo'), findsNothing);
  });

  testWidgets('registered photo unavailable shows a notice', (t) async {
    await pumpMark(t, noPhoto: true);
    expect(find.text(offlinePhotoNotice), findsOneWidget);
    expect(find.text('Take photo'), findsOneWidget);
  });

  testWidgets('registered photo shown: no offline notice', (t) async {
    await pumpMark(t);
    expect(find.text(offlinePhotoNotice), findsNothing);
  });
}
