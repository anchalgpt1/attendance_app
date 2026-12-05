import 'dart:typed_data';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/models.dart';
import 'package:attendance_app/photo.dart';
import 'package:attendance_app/repository.dart';
import 'package:attendance_app/ui/register_user_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'fakes.dart';

const user = AppUser(uid: 'u1', name: 'Sup', role: 'supervisor');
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
  await t.tap(find.widgetWithText(OutlinedButton, 'Take photo'));
  await t.pump();
  await settle(t);
}

final registerButton = find.widgetWithText(FilledButton, 'Register');

bool registerEnabled(WidgetTester t) =>
    t.widget<FilledButton>(registerButton).onPressed != null;

final nameField = find.widgetWithText(TextField, 'Employee name');
final codeField = find.widgetWithText(TextField, 'CC employee code');

/// Opens [RegisterUserScreen] from a host page and records what it pops with.
class Host extends StatefulWidget {
  const Host({super.key, this.initialCode});
  final String? initialCode;

  @override
  State<Host> createState() => HostState();
}

class HostState extends State<Host> {
  bool popped = false;
  String? result;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      onPressed: () async {
        final r = await Navigator.of(context).push<String>(
          MaterialPageRoute(
            builder: (_) =>
                RegisterUserScreen(user: user, initialCode: widget.initialCode),
          ),
        );
        setState(() {
          popped = true;
          result = r;
        });
      },
      child: const Text('open'),
    ),
  );
}

Future<FakeFirebaseFirestore> pumpRegister(
  WidgetTester t,
  List<Uint8List?> photos,
  List<FaceResult> faces, {
  String? initialCode,
}) async {
  Camera.instance = FakeCamera(photos);
  FaceMatcher.instance = FakeFaceMatcher(faces);
  final fake = await pumpApp(t, Host(initialCode: initialCode));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return fake;
}

Future<void> seedWorker(
  WidgetTester t,
  FakeFirebaseFirestore fake, {
  required String id,
  required String name,
  required String code,
  required List<double> embedding,
}) async {
  await t.runAsync(() async {
    await fake.collection('ATTENDANCE_employees').doc(id).set({
      'name': name,
      'employeeCode': code,
      'faceEmbedding': embedding,
      'embeddingModel': 'fake-v1',
    });
    await fake.collection('ATTENDANCE_employeeCodes').doc(code).set({
      'employeeId': id,
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await t.pump();
}

Future<void> fillAndConsent(WidgetTester t, String name, String code) async {
  await t.enterText(nameField, name);
  await t.enterText(codeField, code);
  await takePhoto(t);
}

Future<void> tickConsent(WidgetTester t) async {
  await t.tap(find.text(consentText));
  await t.pump();
}

Future<void> tapRegister(WidgetTester t) async {
  await t.tap(registerButton);
  await t.pump();
  await settle(t);
  await t.pumpAndSettle();
}

Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> docs(
  WidgetTester t,
  FakeFirebaseFirestore fake,
  String collection,
) async {
  late QuerySnapshot<Map<String, dynamic>> q;
  await t.runAsync(() async {
    q = await fake.collection('ATTENDANCE_$collection').get();
  });
  return q.docs;
}

HostState host(WidgetTester t) =>
    t.state<HostState>(find.byType(Host, skipOffstage: false));

class OfflineRepository extends Repository {
  OfflineRepository(super.db);

  @override
  Future<String?> codeOwnerId(String code, {bool serverOnly = true}) async =>
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
}

class ThrowingCamera implements Camera {
  @override
  Future<Uint8List?> takePhoto() async => throw StateError('no permission');
}

void main() {
  testWidgets('registers a new worker and pops with its id', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 2.0]),
      ],
    );
    expect(find.text('Register user'), findsOneWidget);
    await fillAndConsent(t, ' Ramesh ', 'CC7');
    await tickConsent(t);
    await tapRegister(t);

    expect(find.byType(RegisterUserScreen), findsNothing);
    final emps = await docs(t, fake, 'employees');
    final d = emps.single.data();
    expect(d['name'], 'Ramesh');
    expect(d['employeeCode'], 'CC7');
    expect(d['faceEmbedding'], [1.0, 2.0]);
    expect(d['embeddingModel'], 'fake-v1');
    expect(d['consentGiven'], true);
    final codes = await docs(t, fake, 'employeeCodes');
    expect(codes.single.id, 'CC7');
    expect(codes.single['employeeId'], emps.single.id);
    final photos = await docs(t, fake, 'employeePhotos');
    expect(photos.single.id, emps.single.id);
    expect(host(t).popped, isTrue);
    expect(host(t).result, emps.single.id);
  });

  testWidgets('code is normalised before saving', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    await fillAndConsent(t, 'Ramesh', ' cc 7 ');
    await tickConsent(t);
    await tapRegister(t);
    final emps = await docs(t, fake, 'employees');
    expect(emps.single['employeeCode'], 'CC7');
    expect((await docs(t, fake, 'employeeCodes')).single.id, 'CC7');
  });

  testWidgets('initial code is prefilled', (t) async {
    await pumpRegister(t, [], [], initialCode: 'CC42');
    expect(t.widget<TextField>(codeField).controller!.text, 'CC42');
  });

  testWidgets('matched photo: Update re-registers the same worker', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await seedWorker(
      t,
      fake,
      id: 'r1',
      name: 'Ravi',
      code: 'CC1',
      embedding: [1.0, 0.0],
    );
    await t.enterText(nameField, 'Ravi');
    await t.enterText(codeField, 'CC1');
    await takePhoto(t);
    expect(
      find.text('Already registered as Ravi (CC1). Update their details?'),
      findsOneWidget,
    );
    await t.tap(find.text('Update'));
    await t.pumpAndSettle();
    await t.enterText(nameField, 'Ravi K');
    await tickConsent(t);
    await tapRegister(t);

    final emps = await docs(t, fake, 'employees');
    expect(emps.single.id, 'r1');
    expect(emps.single['name'], 'Ravi K');
    expect(emps.single['employeeCode'], 'CC1');
    expect((await docs(t, fake, 'employeePhotos')).single.id, 'r1');
    expect(host(t).result, 'r1');
  });

  testWidgets('Update fills blank fields from the matched worker', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await seedWorker(
      t,
      fake,
      id: 'r1',
      name: 'Ravi',
      code: 'CC1',
      embedding: [1.0, 0.0],
    );
    await takePhoto(t);
    await t.tap(find.text('Update'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(nameField).controller!.text, 'Ravi');
    expect(t.widget<TextField>(codeField).controller!.text, 'CC1');
  });

  testWidgets('matched photo: Different person creates a new worker', (
    t,
  ) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await seedWorker(
      t,
      fake,
      id: 'r1',
      name: 'Ravi',
      code: 'CC1',
      embedding: [1.0, 0.0],
    );
    await fillAndConsent(t, 'Raju', 'CC2');
    await t.tap(find.text('Different person'));
    await t.pumpAndSettle();
    await tickConsent(t);
    await tapRegister(t);

    final emps = await docs(t, fake, 'employees');
    expect(emps.length, 2);
    final raju = emps.singleWhere((d) => d.id != 'r1');
    expect(raju['name'], 'Raju');
    expect(raju['employeeCode'], 'CC2');
    expect(emps.singleWhere((d) => d.id == 'r1')['name'], 'Ravi');
  });

  testWidgets('code of another worker is refused', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await seedWorker(
      t,
      fake,
      id: 's1',
      name: 'Sunil',
      code: 'CC5',
      embedding: [0.0, 1.0],
    );
    await fillAndConsent(t, 'Ramesh', 'cc5');
    await tickConsent(t);
    await tapRegister(t);

    expect(find.text('Code already used by Sunil'), findsOneWidget);
    expect(find.byType(RegisterUserScreen), findsOneWidget);
    expect((await docs(t, fake, 'employees')).single.id, 's1');
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
    expect(host(t).popped, isFalse);
  });

  testWidgets('stale code of another worker is refused', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    // Sunil moved from CC5 to CC6; CC5 stays reserved to him.
    await seedWorker(
      t,
      fake,
      id: 's1',
      name: 'Sunil',
      code: 'CC6',
      embedding: [0.0, 1.0],
    );
    await t.runAsync(
      () => fake.collection('ATTENDANCE_employeeCodes').doc('CC5').set({
        'employeeId': 's1',
      }),
    );
    await fillAndConsent(t, 'Ramesh', 'CC5');
    await tickConsent(t);
    await tapRegister(t);

    expect(find.text('Code already used by Sunil'), findsOneWidget);
    expect((await docs(t, fake, 'employees')).length, 1);
  });

  testWidgets('offline: blocked with a message, nothing written', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    Repository.instance = OfflineRepository(fake);
    await fillAndConsent(t, 'Ramesh', 'CC7');
    await tickConsent(t);
    await tapRegister(t);

    expect(find.text('Connect to the internet to register'), findsOneWidget);
    expect(find.byType(RegisterUserScreen), findsOneWidget);
    expect(await docs(t, fake, 'employees'), isEmpty);
    expect(registerEnabled(t), isTrue);
  });

  testWidgets('Register disabled until consent ticked', (t) async {
    await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 2.0]),
      ],
    );
    await fillAndConsent(t, 'Ramesh', 'CC7');
    expect(registerEnabled(t), isFalse);
    await tickConsent(t);
    expect(registerEnabled(t), isTrue);
  });

  testWidgets('Register disabled for blank name or code', (t) async {
    await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    await fillAndConsent(t, '   ', 'CC7');
    await tickConsent(t);
    expect(registerEnabled(t), isFalse);
    await t.enterText(nameField, 'Ramesh');
    await t.enterText(codeField, '  ');
    await t.pump();
    expect(registerEnabled(t), isFalse);
  });

  testWidgets('double tap Register creates one worker', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    await fillAndConsent(t, 'Ramesh', 'CC7');
    await tickConsent(t);
    final onPressed = t.widget<FilledButton>(registerButton).onPressed!;
    onPressed();
    onPressed();
    await t.pump();
    await settle(t);
    await t.pumpAndSettle();
    expect(find.byType(RegisterUserScreen), findsNothing);
    expect((await docs(t, fake, 'employees')).length, 1);
  });

  testWidgets('camera cancelled', (t) async {
    await pumpRegister(t, [null], []);
    await takePhoto(t);
    expect(find.byType(Image), findsNothing);
    expect(find.text('No face found'), findsNothing);
    expect(find.textContaining('Could not read'), findsNothing);
    expect(registerEnabled(t), isFalse);
  });

  testWidgets('no face', (t) async {
    await pumpRegister(t, [validPhoto()], [const NoFace()]);
    await takePhoto(t);
    expect(find.text('No face found'), findsOneWidget);
    expect(registerEnabled(t), isFalse);
  });

  testWidgets('multiple faces', (t) async {
    await pumpRegister(t, [validPhoto()], [const MultipleFaces()]);
    await takePhoto(t);
    expect(find.text('More than one face'), findsOneWidget);
  });

  testWidgets('unreadable photo shows message', (t) async {
    await pumpRegister(t, [
      Uint8List.fromList([1, 2, 3]),
    ], []);
    await takePhoto(t);
    expect(find.text('Could not read photo, please retake'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('camera throwing shows message', (t) async {
    Camera.instance = ThrowingCamera();
    FaceMatcher.instance = FakeFaceMatcher();
    await pumpApp(t, const RegisterUserScreen(user: user));
    await t.tap(find.text('Take photo'));
    await t.pump();
    await settle(t);
    expect(find.text('Could not read photo, please retake'), findsOneWidget);
    expect(registerEnabled(t), isFalse);
  });

  testWidgets('retake clears earlier error', (t) async {
    await pumpRegister(
      t,
      [validPhoto(), validPhoto()],
      [
        const NoFace(),
        const FaceFound([1.0]),
      ],
    );
    await takePhoto(t);
    expect(find.text('No face found'), findsOneWidget);
    await takePhoto(t);
    expect(find.text('No face found'), findsNothing);
    expect(find.text('Retake photo'), findsOneWidget);
  });

  testWidgets('double tap Take photo opens camera once', (t) async {
    await pumpRegister(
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
}
