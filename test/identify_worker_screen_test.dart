import 'dart:async';
import 'dart:typed_data';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/models.dart';
import 'package:attendance_app/photo.dart';
import 'package:attendance_app/repository.dart';
import 'package:attendance_app/ui/identify_worker_screen.dart';
import 'package:attendance_app/ui/mark_attendance_screen.dart';
import 'package:attendance_app/ui/register_user_screen.dart';
import 'package:attendance_app/ui/site_attendance_screen.dart';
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

Uint8List validPhoto() {
  final src = img.Image(width: 40, height: 40);
  img.fill(src, color: img.ColorRgb8(10, 120, 200));
  return Uint8List.fromList(img.encodePng(src));
}

String get today => dateKey(DateTime.now());

/// Lets real async work (photo prep, fake Firestore) and route transitions
/// finish.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 3; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pump(const Duration(milliseconds: 400));
  }
}

const matchFace = FaceFound([1.0, 0.0]);
const otherFace = FaceFound([0.0, 1.0]);

/// Site screen as the root, with worker CC5 "Ramesh" registered, then opens
/// the identify screen via Add user attendance.
Future<FakeFirebaseFirestore> pumpIdentify(
  WidgetTester t, {
  List<FaceResult> faces = const [],
  List<Uint8List?>? photos,
  DateTime Function()? now,
}) async {
  Camera.instance = FakeCamera(photos ?? [for (final _ in faces) validPhoto()]);
  FaceMatcher.instance = FakeFaceMatcher([...faces]);
  final fake = FakeFirebaseFirestore();
  await t.runAsync(() async {
    await fake.collection('ATTENDANCE_employees').doc('e1').set({
      'name': 'Ramesh',
      'employeeCode': 'CC5',
      'faceEmbedding': [1.0, 0.0],
      'embeddingModel': 'fake-v1',
    });
    await fake.collection('ATTENDANCE_employeeCodes').doc('CC5').set({
      'employeeId': 'e1',
    });
    await fake.collection('ATTENDANCE_employeePhotos').doc('e1').set({
      'photo': Blob(validPhoto()),
    });
  });
  Repository.instance = Repository(fake);
  await t.pumpWidget(
    MaterialApp(
      home: SiteAttendanceScreen(
        user: user,
        site: site,
        now: now ?? DateTime.now,
      ),
    ),
  );
  await settle(t);
  // The site screen no longer links here; push it over the site screen so
  // finishing still pops back to it.
  unawaited(
    t
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (_) => IdentifyWorkerScreen(
              user: user,
              site: site,
              now: now ?? DateTime.now,
            ),
          ),
        ),
  );
  await settle(t);
  expect(find.byType(IdentifyWorkerScreen), findsOneWidget);
  return fake;
}

Future<void> tapText(WidgetTester t, String label) async {
  await t.tap(find.text(label));
  await settle(t);
}

Future<void> enterCode(WidgetTester t, String code) async {
  await t.enterText(find.widgetWithText(TextField, 'CC employee code'), code);
  await t.pump();
  await tapText(t, 'Find');
}

Future<Map<String, dynamic>?> attendance(
  WidgetTester t,
  FakeFirebaseFirestore f,
) => t.runAsync<Map<String, dynamic>?>(() async {
  final d = await f.collection('ATTENDANCE_attendance').doc('e1_$today').get();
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

class LookupFailingRepository extends Repository {
  LookupFailingRepository(super.db, this.error);
  final Object error;

  @override
  Future<Employee?> findEmployeeByCode(String code) async => throw error;
}

void main() {
  testWidgets('photo match opens mark screen; Mark In records photo', (
    t,
  ) async {
    final f = await pumpIdentify(t, faces: [matchFace]);
    await tapText(t, 'Take photo');
    expect(find.byType(MarkAttendanceScreen), findsOneWidget);
    expect(find.text('Ramesh'), findsWidgets);
    expect(find.text('Not the correct user'), findsOneWidget);
    expect(find.text('Take photo'), findsNothing);
    await tapText(t, 'Mark In');
    final d = await attendance(t, f);
    expect(d!['inMethod'], 'photo');
    expect(d['inScore'], 1.0);
    expect(d['siteId'], 's1');
    // Back on the site screen.
    expect(find.byType(MarkAttendanceScreen), findsNothing);
    expect(find.byType(IdentifyWorkerScreen), findsNothing);
    expect(find.byType(SiteAttendanceScreen), findsOneWidget);
  });

  testWidgets('no photo match records noMatch and opens code entry', (t) async {
    final f = await pumpIdentify(t, faces: [otherFace]);
    await tapText(t, 'Take photo');
    expect(find.byType(MarkAttendanceScreen), findsNothing);
    expect(
      find.text('No match found. Enter the employee code.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextField, 'CC employee code'), findsOneWidget);
    final m = (await mismatches(t, f)).single;
    expect(m['action'], 'identify');
    expect(m['reason'], 'noMatch');
    expect(m['employeeId'], '');
    expect(m['score'], 0.0);
    expect(m['photo'], isNotNull);
  });

  testWidgets('no face shows an error and stays on choices', (t) async {
    final f = await pumpIdentify(t, faces: [const NoFace()]);
    await tapText(t, 'Take photo');
    expect(find.text('No face found'), findsOneWidget);
    expect(find.byType(MarkAttendanceScreen), findsNothing);
    expect(await mismatches(t, f), isEmpty);
  });

  testWidgets('camera cancelled does nothing', (t) async {
    final f = await pumpIdentify(t, photos: [null]);
    await tapText(t, 'Take photo');
    expect(find.byType(MarkAttendanceScreen), findsNothing);
    expect(find.text('Take photo'), findsOneWidget);
    expect(await mismatches(t, f), isEmpty);
  });

  testWidgets('code cc5 opens mark screen; Mark In records code', (t) async {
    final f = await pumpIdentify(t);
    await tapText(t, 'Use employee code');
    await enterCode(t, ' cc5 ');
    expect(find.byType(MarkAttendanceScreen), findsOneWidget);
    expect(find.text('Ramesh'), findsWidgets);
    expect(find.text('Not the correct user'), findsNothing);
    await tapText(t, 'Mark In');
    final d = await attendance(t, f);
    expect(d!['inMethod'], 'code');
    expect(d.containsKey('inScore'), isFalse);
    expect(find.byType(SiteAttendanceScreen), findsOneWidget);
    expect(find.byType(IdentifyWorkerScreen), findsNothing);
  });

  testWidgets('unknown code offers Register user with the code', (t) async {
    await pumpIdentify(t);
    await tapText(t, 'Use employee code');
    await enterCode(t, 'cc9');
    expect(
      find.text('User not found, please register the user'),
      findsOneWidget,
    );
    expect(find.byType(MarkAttendanceScreen), findsNothing);
    await tapText(t, 'Register user');
    expect(find.byType(RegisterUserScreen), findsOneWidget);
    final field = t.widget<TextField>(
      find.descendant(
        of: find.byType(RegisterUserScreen),
        matching: find.widgetWithText(TextField, 'CC employee code'),
      ),
    );
    expect(field.controller!.text, 'CC9');
  });

  testWidgets('Not the correct user records rejected and opens code entry', (
    t,
  ) async {
    final f = await pumpIdentify(t, faces: [matchFace]);
    await tapText(t, 'Take photo');
    await tapText(t, 'Not the correct user');
    expect(find.byType(MarkAttendanceScreen), findsNothing);
    expect(find.byType(IdentifyWorkerScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'CC employee code'), findsOneWidget);
    final m = (await mismatches(t, f)).single;
    expect(m['action'], 'identify');
    expect(m['reason'], 'rejected');
    expect(m['employeeId'], 'e1');
    expect(m['employeeName'], 'Ramesh');
    expect(m['score'], 1.0);
    expect(await attendance(t, f), isNull);
  });

  testWidgets('expired photo match writes nothing and returns to identify', (
    t,
  ) async {
    var clock = DateTime.now();
    final f = await pumpIdentify(t, faces: [matchFace], now: () => clock);
    await tapText(t, 'Take photo');
    expect(find.byType(MarkAttendanceScreen), findsOneWidget);
    clock = clock.add(const Duration(minutes: 3));
    await tapText(t, 'Mark In');
    expect(find.text('Photo expired, please take a new photo'), findsOneWidget);
    expect(await attendance(t, f), isNull);
    expect(find.byType(MarkAttendanceScreen), findsNothing);
    expect(find.byType(IdentifyWorkerScreen), findsOneWidget);
  });

  testWidgets('code found from the employees list without its code doc', (
    t,
  ) async {
    final f = await pumpIdentify(t);
    await t.runAsync(
      () => f.collection('ATTENDANCE_employeeCodes').doc('CC5').delete(),
    );
    await tapText(t, 'Use employee code');
    await enterCode(t, 'cc5');
    expect(find.byType(MarkAttendanceScreen), findsOneWidget);
  });

  testWidgets('offline unknown code shows a connection message', (t) async {
    final f = await pumpIdentify(t);
    Repository.instance = LookupFailingRepository(
      f,
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
    );
    await tapText(t, 'Use employee code');
    await enterCode(t, 'cc9');
    expect(
      find.text(
        'Code not found on this phone. Connect to the internet and try again.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('cloud_firestore'), findsNothing);
  });

  testWidgets('other lookup errors show their code', (t) async {
    final f = await pumpIdentify(t);
    Repository.instance = LookupFailingRepository(
      f,
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
    await tapText(t, 'Use employee code');
    await enterCode(t, 'cc9');
    expect(
      find.text('Could not find employee: permission-denied'),
      findsOneWidget,
    );
  });

  testWidgets('code with invalid characters is rejected', (t) async {
    await pumpIdentify(t);
    await tapText(t, 'Use employee code');
    await t.enterText(
      find.widgetWithText(TextField, 'CC employee code'),
      'cc/045',
    );
    await t.pump();
    expect(find.text('Use only letters, numbers, - and _'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Find'))
          .onPressed,
      isNull,
    );
  });
}
