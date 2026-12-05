import 'dart:typed_data';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/models.dart';
import 'package:attendance_app/photo.dart';
import 'package:attendance_app/repository.dart';
import 'package:attendance_app/ui/common.dart';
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
  quotationNumber: 'Q1',
  city: 'M',
);

Employee employee({String model = 'fake-v1'}) => Employee(
  id: 'e1',
  name: 'Ramesh',
  faceEmbedding: const [1.0, 0.0],
  embeddingModel: model,
);

Uint8List validPhoto() {
  final src = img.Image(width: 40, height: 40);
  img.fill(src, color: img.ColorRgb8(10, 120, 200));
  return Uint8List.fromList(img.encodePng(src));
}

String get today => dateKey(DateTime.now());
DateTime at(int h, [int dayOffset = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + dayOffset, h);
}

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

late SpyRepository spy;

Future<FakeFirebaseFirestore> pumpMark(
  WidgetTester t, {
  required List<FaceResult> faces,
  List<Uint8List?>? photos,
  Employee? emp,
  Map<String, Map<String, dynamic>> attendance = const {},
  DateTime Function()? now,
  bool failAttendance = false,
}) async {
  Camera.instance = FakeCamera(photos ?? [for (final _ in faces) validPhoto()]);
  FaceMatcher.instance = FakeFaceMatcher(faces);
  final e = emp ?? employee();
  final fake = FakeFirebaseFirestore();
  await t.runAsync(() async {
    await fake.collection('ATTENDANCE_employeePhotos').doc('e1').set({
      'photo': Blob(validPhoto()),
    });
    for (final entry in attendance.entries) {
      await fake
          .collection('ATTENDANCE_attendance')
          .doc(entry.key)
          .set(entry.value);
    }
  });
  spy = failAttendance
      ? FailingAttendanceRepository(fake)
      : SpyRepository(fake);
  Repository.instance = spy;
  await t.pumpWidget(
    MaterialApp(
      home: MarkAttendanceScreen(
        user: user,
        site: site,
        employee: e,
        now: now ?? DateTime.now,
      ),
    ),
  );
  await t.pump();
  await settle(t);
  return fake;
}

Future<void> take(WidgetTester t, [String label = 'Take photo']) async {
  await t.tap(find.text(label));
  await t.pump();
  await settle(t);
}

Finder btn(String label) => find.widgetWithText(FilledButton, label);
bool enabled(WidgetTester t, String label) =>
    t.widget<FilledButton>(btn(label)).onPressed != null;

Future<Map<String, dynamic>?> doc(
  WidgetTester t,
  FakeFirebaseFirestore f,
  String id,
) => t.runAsync<Map<String, dynamic>?>(() async {
  final d = await f.collection('ATTENDANCE_attendance').doc(id).get();
  return d.data();
});

Future<int> mismatchCount(WidgetTester t, FakeFirebaseFirestore f) async =>
    (await t.runAsync(() => f.collection('ATTENDANCE_photoMismatches').get()))!
        .docs
        .length;

const matchFace = FaceFound([1.0, 0.0]);
const otherFace = FaceFound([0.0, 1.0]);

void main() {
  testWidgets('mark in on match', (t) async {
    final f = await pumpMark(t, faces: [matchFace]);
    expect(find.text('In: —    Out: —'), findsOneWidget);
    expect(enabled(t, 'Mark in'), isFalse);
    await take(t);
    expect(find.text('Photo matched'), findsOneWidget);
    final matchedNow = DateTime.now();
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.data != null &&
            w.data!.startsWith(formatDate(matchedNow)) &&
            !w.data!.startsWith('Today'),
      ),
      findsOneWidget,
    );
    expect(enabled(t, 'Mark in'), isTrue);
    await t.tap(btn('Mark in'));
    await t.pump();
    await settle(t);
    final d = await doc(t, f, 'e1_$today');
    expect(d!['inAt'], isNotNull);
    expect(d['inScore'], 1.0);
    expect(btn('Mark out'), findsOneWidget);
    expect(enabled(t, 'Mark out'), isFalse);
    expect(find.text('Photo matched'), findsNothing);
    expect(find.textContaining('In: —'), findsNothing);
  });

  testWidgets('mark out', (t) async {
    final f = await pumpMark(
      t,
      faces: [matchFace],
      attendance: {
        'e1_$today': {
          'employeeId': 'e1',
          'siteId': 's1',
          'date': today,
          'inAt': Timestamp.fromDate(at(9)),
        },
      },
    );
    expect(btn('Mark out'), findsOneWidget);
    await take(t);
    await t.tap(btn('Mark out'));
    await t.pump();
    await settle(t);
    expect((await doc(t, f, 'e1_$today'))!['outAt'], isNotNull);
    expect(find.text('Attendance complete for today'), findsOneWidget);
    expect(find.text('Take photo'), findsNothing);
  });

  testWidgets('mismatch recorded once, retake works', (t) async {
    final f = await pumpMark(t, faces: [otherFace, matchFace]);
    await take(t);
    expect(find.text('User photo does not match'), findsOneWidget);
    expect(enabled(t, 'Mark in'), isFalse);
    expect(await mismatchCount(t, f), 1);
    final m = (await t.runAsync(
      () => f.collection('ATTENDANCE_photoMismatches').get(),
    ))!.docs.single.data();
    expect(m['action'], 'in');
    expect(m['employeeName'], 'Ramesh');
    expect(m['supervisorName'], 'Sup');
    expect(m['photo'], isNotNull);
    await t.pump();
    await t.pump();
    expect(await mismatchCount(t, f), 1);
    await take(t, 'Retake photo');
    expect(find.text('Photo matched'), findsOneWidget);
    expect(find.text('User photo does not match'), findsNothing);
    expect(enabled(t, 'Mark in'), isTrue);
    expect(await mismatchCount(t, f), 1);
  });

  testWidgets('Take photo and hint sit above Mark in', (t) async {
    await pumpMark(t, faces: []);
    const hint = 'Please click user photo to mark their attendance';
    expect(find.text(hint), findsOneWidget);
    final photoY = t.getTopLeft(find.text('Take photo')).dy;
    final hintY = t.getTopLeft(find.text(hint)).dy;
    final markY = t.getTopLeft(find.text('Mark in')).dy;
    expect(photoY, lessThan(hintY));
    expect(hintY, lessThan(markY));
  });

  testWidgets('camera cancelled', (t) async {
    final f = await pumpMark(t, faces: [], photos: [null]);
    await take(t);
    expect(find.text('Photo matched'), findsNothing);
    expect(find.text('User photo does not match'), findsNothing);
    expect(find.textContaining('Could not'), findsNothing);
    expect(await mismatchCount(t, f), 0);
  });

  testWidgets('no face', (t) async {
    final f = await pumpMark(t, faces: [const NoFace()]);
    await take(t);
    expect(find.text('No face found'), findsOneWidget);
    expect(await mismatchCount(t, f), 0);
  });

  testWidgets('unreadable photo', (t) async {
    final f = await pumpMark(
      t,
      faces: [],
      photos: [
        Uint8List.fromList([1, 2, 3]),
      ],
    );
    await take(t);
    expect(find.text('Could not read photo, please retake'), findsOneWidget);
    expect(await mismatchCount(t, f), 0);
  });

  testWidgets('incompatible model', (t) async {
    final f = await pumpMark(
      t,
      faces: [matchFace],
      emp: employee(model: 'old-v0'),
    );
    await take(t);
    expect(
      find.text("This worker's photo needs to be registered again"),
      findsOneWidget,
    );
    expect(await mismatchCount(t, f), 0);
    expect(enabled(t, 'Mark in'), isFalse);
  });

  testWidgets('yesterday open', (t) async {
    final y = dateKey(at(9, -1));
    final yDoc = {
      'employeeId': 'e1',
      'siteId': 's1',
      'date': y,
      'inAt': Timestamp.fromDate(at(9, -1)),
    };
    final f = await pumpMark(
      t,
      faces: [matchFace],
      attendance: {'e1_$y': yDoc},
    );
    expect(find.text('In: —    Out: —'), findsOneWidget);
    await take(t);
    await t.tap(btn('Mark in'));
    await t.pump();
    await settle(t);
    expect((await doc(t, f, 'e1_$today'))!['inAt'], isNotNull);
    final after = await doc(t, f, 'e1_$y');
    expect(after!.keys.toSet(), yDoc.keys.toSet());
    expect(after['inAt'], yDoc['inAt']);
  });

  testWidgets('double tap writes once', (t) async {
    final f = await pumpMark(t, faces: [matchFace]);
    await take(t);
    final onPressed = t.widget<FilledButton>(btn('Mark in')).onPressed!;
    onPressed();
    onPressed();
    await t.pump();
    await settle(t);
    expect(spy.markIns, 1);
    expect(spy.markOuts, 0);
    expect((await doc(t, f, 'e1_$today'))!['inAt'], isNotNull);
    expect(enabled(t, 'Mark out'), isFalse);
  });

  testWidgets('two mismatches record two docs', (t) async {
    final f = await pumpMark(t, faces: [otherFace, otherFace]);
    await take(t);
    await take(t, 'Retake photo');
    expect(find.text('User photo does not match'), findsOneWidget);
    expect(await mismatchCount(t, f), 2);
  });

  testWidgets('multiple faces', (t) async {
    final f = await pumpMark(t, faces: [const MultipleFaces()]);
    await take(t);
    expect(find.text('More than one face'), findsOneWidget);
    expect(await mismatchCount(t, f), 0);
  });

  testWidgets('double tap Take photo opens camera once', (t) async {
    await pumpMark(t, faces: [matchFace]);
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
  });

  testWidgets('expired match does not write', (t) async {
    var clock = DateTime.now();
    final f = await pumpMark(t, faces: [matchFace], now: () => clock);
    await take(t);
    expect(enabled(t, 'Mark in'), isTrue);
    clock = clock.add(const Duration(minutes: 2, seconds: 1));
    await t.tap(btn('Mark in'));
    await t.pump();
    await settle(t);
    expect(spy.markIns, 0);
    expect(await doc(t, f, 'e1_$today'), isNull);
    expect(find.text('Photo expired, please take a new photo'), findsOneWidget);
    expect(find.text('Photo matched'), findsNothing);
    expect(enabled(t, 'Mark in'), isFalse);
  });

  testWidgets('match just inside the lifetime still writes', (t) async {
    var clock = DateTime.now();
    await pumpMark(t, faces: [matchFace], now: () => clock);
    await take(t);
    clock = clock.add(const Duration(minutes: 1, seconds: 59));
    await t.tap(btn('Mark in'));
    await t.pump();
    await settle(t);
    expect(spy.markIns, 1);
  });

  testWidgets('going to background clears the match', (t) async {
    await pumpMark(t, faces: [matchFace]);
    await take(t);
    expect(enabled(t, 'Mark in'), isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(find.text('Photo matched'), findsNothing);
    expect(enabled(t, 'Mark in'), isFalse);
    expect(spy.markIns, 0);
  });

  testWidgets('attendance stream error shows an error, not a spinner', (
    t,
  ) async {
    await pumpMark(t, faces: [matchFace], failAttendance: true);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.text('Could not load attendance. Check your connection.'),
      findsOneWidget,
    );
    expect(find.text('Take photo'), findsNothing);
  });
}
