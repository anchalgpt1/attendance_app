import 'dart:async';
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

const user = AppUser(uid: 'u1', name: 'Man', role: 'manager');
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

Future<void> takePhotoAgain(WidgetTester t) async {
  await t.tap(find.widgetWithText(OutlinedButton, 'Retake photo'));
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
  const Host({super.key});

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
            builder: (_) => const RegisterUserScreen(user: user),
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
  List<FaceResult> faces,
) async {
  // Tall enough that the whole form is built (ListView builds lazily).
  t.view.physicalSize = const Size(800, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  Camera.instance = FakeCamera(photos);
  FaceMatcher.instance = FakeFaceMatcher(faces);
  final fake = await pumpApp(t, const Host());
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
  OfflineRepository(super.db, {this.code = 'unavailable'});
  final String code;

  @override
  Future<String?> codeOwnerId(String code, {bool serverOnly = true}) async =>
      throw FirebaseException(plugin: 'cloud_firestore', code: this.code);
}

/// The employee list arrives only when [list] is completed.
class SlowEmployeesRepository extends Repository {
  SlowEmployeesRepository(super.db);
  final list = Completer<List<Employee>>();

  @override
  Stream<List<Employee>> watchAllEmployees() => list.future.asStream();
}

class ErrorEmployeesRepository extends Repository {
  ErrorEmployeesRepository(super.db);

  @override
  Stream<List<Employee>> watchAllEmployees() =>
      Stream.error(StateError('no list'));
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

  testWidgets('registers without a photo as partly registered', (t) async {
    final fake = await pumpRegister(t, [], []);
    await t.enterText(nameField, ' Ramesh ');
    await t.enterText(codeField, 'cc7');
    await t.pump();
    expect(find.text(consentText), findsNothing);
    expect(registerEnabled(t), isTrue);
    await tapRegister(t);

    expect(find.byType(RegisterUserScreen), findsNothing);
    final emps = await docs(t, fake, 'employees');
    final d = emps.single.data();
    expect(d['name'], 'Ramesh');
    expect(d['employeeCode'], 'CC7');
    expect(d['faceEmbedding'], isEmpty);
    expect(d['embeddingModel'], '');
    expect(d['consentGiven'], false);
    expect(d.containsKey('consentAt'), isFalse);
    expect((await docs(t, fake, 'employeeCodes')).single.id, 'CC7');
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
    expect(host(t).result, emps.single.id);
  });

  testWidgets('consent appears and is required once a photo is taken', (
    t,
  ) async {
    await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    await t.enterText(nameField, 'Ramesh');
    await t.enterText(codeField, 'CC7');
    await t.pump();
    expect(find.text(consentText), findsNothing);
    expect(registerEnabled(t), isTrue);
    await takePhoto(t);
    expect(find.text(consentText), findsOneWidget);
    expect(registerEnabled(t), isFalse);
    await tickConsent(t);
    expect(registerEnabled(t), isTrue);
  });

  testWidgets('without a photo a used code is refused', (t) async {
    final fake = await pumpRegister(t, [], []);
    await seedWorker(
      t,
      fake,
      id: 'r1',
      name: 'Ravi',
      code: 'CC1',
      embedding: [1.0, 0.0],
    );
    await t.enterText(nameField, 'Someone');
    await t.enterText(codeField, 'CC1');
    await t.pump();
    await tapRegister(t);

    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);
    expect((await docs(t, fake, 'employees')).single.id, 'r1');
    expect(host(t).popped, isFalse);
  });

  testWidgets('without a photo the same name is not refused', (t) async {
    final fake = await pumpRegister(t, [], []);
    await seedWorker(
      t,
      fake,
      id: 'r1',
      name: 'Ravi',
      code: 'CC1',
      embedding: [1.0, 0.0],
    );
    await t.enterText(nameField, 'Ravi');
    await t.enterText(codeField, 'CC2');
    await t.pump();
    await tapRegister(t);

    expect((await docs(t, fake, 'employees')).length, 2);
    expect(host(t).popped, isTrue);
  });

  Future<void> seedRavi(WidgetTester t, FakeFirebaseFirestore fake) =>
      seedWorker(
        t,
        fake,
        id: 'r1',
        name: 'Ravi',
        code: 'CC1',
        embedding: [1.0, 0.0],
      );

  void expectNoDialogButtons() {
    expect(find.text('Update'), findsNothing);
    expect(find.text('Different person'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  }

  testWidgets('same code as an existing worker is refused', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([0.0, 1.0]),
      ],
    );
    await seedRavi(t, fake);
    await fillAndConsent(t, 'Someone Else', 'cc1');
    await tickConsent(t);
    await tapRegister(t);

    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);
    expect(find.byType(RegisterUserScreen), findsOneWidget);
    expect((await docs(t, fake, 'employees')).single.id, 'r1');
    expect((await docs(t, fake, 'employeeCodes')).single.id, 'CC1');
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
    expect(host(t).popped, isFalse);
    expectNoDialogButtons();
  });

  testWidgets('a code the worker moved off is refused the same way', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([0.0, 1.0]),
      ],
    );
    // Ravi moved from CC5 to CC1; CC5 stays reserved to him.
    await seedRavi(t, fake);
    await t.runAsync(
      () => fake.collection('ATTENDANCE_employeeCodes').doc('CC5').set({
        'employeeId': 'r1',
      }),
    );
    await fillAndConsent(t, 'Ramesh', 'CC5');
    await tickConsent(t);
    await tapRegister(t);

    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);
    expect((await docs(t, fake, 'employees')).length, 1);
    expect((await docs(t, fake, 'employeeCodes')).length, 2);
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
  });

  testWidgets('photo match with the same name (loosely) is refused', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await seedRavi(t, fake);
    await fillAndConsent(t, ' ravi  ', 'CC2');
    await tickConsent(t);
    await tapRegister(t);

    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);
    expect((await docs(t, fake, 'employees')).single.id, 'r1');
    expect((await docs(t, fake, 'employeeCodes')).single.id, 'CC1');
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
    expectNoDialogButtons();
  });

  testWidgets('photo match with a different name registers a new worker', (
    t,
  ) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await seedRavi(t, fake);
    await fillAndConsent(t, 'Sunil', 'CC2');
    expectNoDialogButtons();
    await tickConsent(t);
    await tapRegister(t);

    final emps = await docs(t, fake, 'employees');
    expect(emps.length, 2);
    final sunil = emps.singleWhere((d) => d.id != 'r1');
    expect(sunil['name'], 'Sunil');
    expect(sunil['employeeCode'], 'CC2');
    expect(host(t).result, sunil.id);
  });

  testWidgets('no match and a new code registers', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([0.0, 1.0]),
      ],
    );
    await seedRavi(t, fake);
    await fillAndConsent(t, 'Ravi', 'CC2');
    await tickConsent(t);
    await tapRegister(t);

    expect((await docs(t, fake, 'employees')).length, 2);
    expect(find.byType(RegisterUserScreen), findsNothing);
  });

  testWidgets('code owned by an unknown worker is refused', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    await t.runAsync(
      () => fake.collection('ATTENDANCE_employeeCodes').doc('CC5').set({
        'employeeId': 'gone',
      }),
    );
    await fillAndConsent(t, 'Ramesh', 'CC5');
    await tickConsent(t);
    await tapRegister(t);
    expect(find.text('Already registered: CC5'), findsOneWidget);
    expect(await docs(t, fake, 'employees'), isEmpty);
    expect((await docs(t, fake, 'employeeCodes')).single.id, 'CC5');
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
  });

  testWidgets('code with invalid characters is rejected', (t) async {
    await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    await fillAndConsent(t, 'Ramesh', 'CC/045');
    await tickConsent(t);
    expect(find.text('Use only letters, numbers, - and _'), findsOneWidget);
    expect(registerEnabled(t), isFalse);
    await t.enterText(codeField, 'CC-045');
    await t.pump();
    expect(find.text('Use only letters, numbers, - and _'), findsNothing);
    expect(registerEnabled(t), isTrue);
  });

  testWidgets('non-network error shows its code, not offline', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    Repository.instance = OfflineRepository(fake, code: 'permission-denied');
    await fillAndConsent(t, 'Ramesh', 'CC7');
    await tickConsent(t);
    await tapRegister(t);

    expect(
      find.text('Could not check code: permission-denied'),
      findsOneWidget,
    );
    expect(find.text('Connect to the internet to register'), findsNothing);
    expect(await docs(t, fake, 'employees'), isEmpty);
  });

  testWidgets('Register waits for the employee list, then refuses', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    final slow = SlowEmployeesRepository(fake);
    Repository.instance = slow;
    await fillAndConsent(t, 'Ravi', 'CC2');
    // Still analysing: no photo yet, so no consent box, and Register is off
    // (it must not register without the photo that is being taken).
    expect(registerEnabled(t), isFalse);
    expect(find.text(consentText), findsNothing);
    slow.list.complete([
      const Employee(
        id: 'r1',
        name: 'Ravi',
        employeeCode: 'CC1',
        faceEmbedding: [1.0, 0.0],
        embeddingModel: 'fake-v1',
      ),
    ]);
    await settle(t);
    expect(registerEnabled(t), isFalse);
    await tickConsent(t);
    expect(registerEnabled(t), isTrue);
    await tapRegister(t);
    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);
    expect(await docs(t, fake, 'employees'), isEmpty);
    expect(await docs(t, fake, 'employeeCodes'), isEmpty);
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
  });

  testWidgets('a higher-scoring look-alike does not hide a same-name worker', (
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
      id: 's1',
      name: 'Sunil',
      code: 'CC2',
      embedding: [1.0, 0.0],
    );
    await seedWorker(
      t,
      fake,
      id: 'r1',
      name: 'Ravi',
      code: 'CC1',
      embedding: [1.0, 0.3],
    );
    await fillAndConsent(t, 'Ravi', 'CC3');
    await tickConsent(t);
    await tapRegister(t);

    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);
    expect((await docs(t, fake, 'employees')).length, 2);
    expect((await docs(t, fake, 'employeeCodes')).length, 2);
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
  });

  testWidgets('unreadable worker list: nothing registered', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    Repository.instance = ErrorEmployeesRepository(fake);
    await fillAndConsent(t, 'Ravi', 'CC3');
    await tickConsent(t);
    await tapRegister(t);

    expect(
      find.text('Could not check registered workers, try again'),
      findsOneWidget,
    );
    expect(find.byType(RegisterUserScreen), findsOneWidget);
    expect(await docs(t, fake, 'employees'), isEmpty);
    expect(await docs(t, fake, 'employeeCodes'), isEmpty);
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
    expect(registerEnabled(t), isTrue);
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

  testWidgets('photo error disables Register until Clear photo', (t) async {
    final fake = await pumpRegister(t, [validPhoto()], [const NoFace()]);
    await t.enterText(nameField, 'Ramesh');
    await t.enterText(codeField, 'CC7');
    await takePhoto(t);
    expect(find.text('No face found'), findsOneWidget);
    expect(registerEnabled(t), isFalse);

    await t.tap(find.widgetWithText(OutlinedButton, 'Clear photo'));
    await t.pump();
    expect(find.text('No face found'), findsNothing);
    expect(find.text('Clear photo'), findsNothing);
    expect(registerEnabled(t), isTrue);
    await tapRegister(t);

    final d = (await docs(t, fake, 'employees')).single.data();
    expect(d['faceEmbedding'], isEmpty);
    expect(d['consentGiven'], false);
    expect(await docs(t, fake, 'employeePhotos'), isEmpty);
  });

  testWidgets('Clear photo removes the photo and the consent tick', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0]),
      ],
    );
    await fillAndConsent(t, 'Ramesh', 'CC7');
    await tickConsent(t);
    await t.tap(find.widgetWithText(OutlinedButton, 'Clear photo'));
    await t.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.text(consentText), findsNothing);
    expect(find.text('Take photo'), findsOneWidget);
    await tapRegister(t);
    expect(
      (await docs(t, fake, 'employees')).single.data()['faceEmbedding'],
      isEmpty,
    );
  });

  testWidgets('retaking a photo resets the consent tick', (t) async {
    await pumpRegister(
      t,
      [validPhoto(), validPhoto()],
      [
        const FaceFound([1.0]),
        const FaceFound([2.0]),
      ],
    );
    await fillAndConsent(t, 'Ramesh', 'CC7');
    await tickConsent(t);
    expect(registerEnabled(t), isTrue);
    await takePhotoAgain(t);
    expect(
      t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    expect(registerEnabled(t), isFalse);
  });

  testWidgets('retaking a photo clears a stale refusal message', (t) async {
    final fake = await pumpRegister(
      t,
      [validPhoto(), validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
        const FaceFound([0.0, 1.0]),
      ],
    );
    await seedRavi(t, fake);
    await fillAndConsent(t, 'Ravi', 'CC2');
    await tickConsent(t);
    await tapRegister(t);
    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);

    await takePhotoAgain(t);
    expect(find.text('Already registered: Ravi (CC1)'), findsNothing);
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
