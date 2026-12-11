import 'dart:typed_data';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/models.dart';
import 'package:attendance_app/photo.dart';
import 'package:attendance_app/ui/complete_registration_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'fakes.dart';

const user = AppUser(uid: 'u1', name: 'Sup', role: 'supervisor');
const consentText =
    'Worker has agreed to their photo being used for attendance';
const alreadyRegistered = 'User is already registered';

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

final searchField = find.widgetWithText(TextField, 'Search name or code');

/// Opens [CompleteRegistrationScreen] from a host page.
class Host extends StatelessWidget {
  const Host({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const CompleteRegistrationScreen(user: user),
        ),
      ),
      child: const Text('open'),
    ),
  );
}

Future<FakeFirebaseFirestore> pumpScreen(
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
  return pumpApp(t, const Host());
}

Future<void> open(WidgetTester t) async {
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  await settle(t);
}

Future<void> seedWorker(
  FakeFirebaseFirestore fake, {
  required String id,
  required String name,
  required String code,
  List<double> embedding = const [],
  Uint8List? photo,
}) async {
  await fake.collection('ATTENDANCE_employees').doc(id).set({
    'name': name,
    'employeeCode': code,
    'faceEmbedding': embedding,
    'embeddingModel': embedding.isEmpty ? '' : 'fake-v1',
    'consentGiven': embedding.isNotEmpty,
  });
  await fake.collection('ATTENDANCE_employeeCodes').doc(code).set({
    'employeeId': id,
  });
  if (photo != null) {
    await fake.collection('ATTENDANCE_employeePhotos').doc(id).set({
      'photo': Blob(photo),
    });
  }
}

Future<void> pick(WidgetTester t, String query, String label) async {
  await t.enterText(searchField, query);
  await t.pump();
  await t.tap(find.widgetWithText(ListTile, label));
  await t.pump();
  await settle(t);
}

Future<void> takePhoto(WidgetTester t) async {
  await t.tap(find.widgetWithText(OutlinedButton, 'Take photo'));
  await t.pump();
  await settle(t);
}

Future<void> tickConsent(WidgetTester t) async {
  await t.tap(find.text(consentText));
  await t.pump();
}

Future<void> tapFilled(WidgetTester t, String label) async {
  await t.ensureVisible(find.widgetWithText(FilledButton, label));
  await t.tap(find.widgetWithText(FilledButton, label));
  await t.pump();
  await settle(t);
  await t.pumpAndSettle();
}

bool enabled(WidgetTester t, String label) =>
    t
        .widget<FilledButton>(find.widgetWithText(FilledButton, label))
        .onPressed !=
    null;

Future<Map<String, dynamic>?> doc(
  WidgetTester t,
  FakeFirebaseFirestore fake,
  String collection,
  String id,
) async {
  Map<String, dynamic>? data;
  await t.runAsync(() async {
    data = (await fake.collection('ATTENDANCE_$collection').doc(id).get())
        .data();
  });
  return data;
}

void main() {
  testWidgets('search matches name or code', (t) async {
    final fake = await pumpScreen(t, [], []);
    await t.runAsync(() async {
      await seedWorker(fake, id: 'p1', name: 'Ramesh', code: 'CC7');
      await seedWorker(
        fake,
        id: 'r1',
        name: 'Ravi',
        code: 'CC1',
        embedding: [1.0, 0.0],
      );
    });
    await open(t);
    await t.enterText(searchField, 'ram');
    await t.pump();
    expect(find.widgetWithText(ListTile, 'Ramesh · CC7'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Ravi · CC1'), findsNothing);
    await t.enterText(searchField, 'cc 1');
    await t.pump();
    expect(find.widgetWithText(ListTile, 'Ravi · CC1'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Ramesh · CC7'), findsNothing);
  });

  testWidgets('tapping the box lists every worker A-Z; typing filters', (
    t,
  ) async {
    final fake = await pumpScreen(t, [], []);
    await t.runAsync(() async {
      await seedWorker(fake, id: 'p1', name: 'Suresh', code: 'CC9');
      await seedWorker(fake, id: 'p2', name: 'Anil', code: 'CC2');
      await seedWorker(
        fake,
        id: 'r1',
        name: 'Mohan',
        code: 'CC5',
        embedding: [1.0, 0.0],
      );
    });
    await open(t);
    expect(find.byType(ListTile), findsNothing);
    await t.tap(searchField);
    await t.pump();
    final labels = t
        .widgetList<ListTile>(find.byType(ListTile))
        .map((l) => ((l.title as Text).data))
        .toList();
    expect(labels, ['Anil · CC2', 'Mohan · CC5', 'Suresh · CC9']);
    await t.enterText(searchField, 'su');
    await t.pump();
    expect(find.widgetWithText(ListTile, 'Suresh · CC9'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Anil · CC2'), findsNothing);
    await t.enterText(searchField, '');
    await t.pump();
    expect(find.byType(ListTile), findsNWidgets(3));
    await t.tap(find.widgetWithText(ListTile, 'Anil · CC2'));
    await t.pump();
    await settle(t);
    expect(find.widgetWithText(ListTile, 'Mohan · CC5'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Suresh · CC9'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Register'), findsOneWidget);
  });

  testWidgets('completes a partly registered worker', (t) async {
    final fake = await pumpScreen(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 2.0]),
      ],
    );
    await t.runAsync(
      () => seedWorker(fake, id: 'p1', name: 'Ramesh', code: 'CC7'),
    );
    await open(t);
    await pick(t, 'Ramesh', 'Ramesh · CC7');

    expect(find.text(alreadyRegistered), findsNothing);
    expect(find.text('Re-register'), findsNothing);
    expect(find.text('Ramesh'), findsWidgets);
    expect(find.text('CC7'), findsOneWidget);
    expect(enabled(t, 'Register'), isFalse);
    await takePhoto(t);
    expect(enabled(t, 'Register'), isFalse);
    await tickConsent(t);
    expect(enabled(t, 'Register'), isTrue);
    await tapFilled(t, 'Register');

    expect(find.byType(CompleteRegistrationScreen), findsNothing);
    expect(find.text('Registered Ramesh'), findsOneWidget);
    final d = (await doc(t, fake, 'employees', 'p1'))!;
    expect(d['name'], 'Ramesh');
    expect(d['employeeCode'], 'CC7');
    expect(d['faceEmbedding'], [1.0, 2.0]);
    expect(d['embeddingModel'], 'fake-v1');
    expect(d['consentGiven'], true);
    expect(d['updatedByUid'], 'u1');
    expect(await doc(t, fake, 'employeePhotos', 'p1'), isNotNull);
  });

  testWidgets('no editable name or code fields', (t) async {
    final fake = await pumpScreen(t, [], []);
    await t.runAsync(
      () => seedWorker(fake, id: 'p1', name: 'Ramesh', code: 'CC7'),
    );
    await open(t);
    await pick(t, 'Ramesh', 'Ramesh · CC7');
    // The search box is the only text field.
    expect(find.byType(TextField), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Employee name'), findsNothing);
    expect(find.widgetWithText(TextField, 'CC employee code'), findsNothing);
  });

  testWidgets('registered worker: red message, then Re-register replaces '
      'the photo', (t) async {
    final fake = await pumpScreen(
      t,
      [validPhoto()],
      [
        const FaceFound([0.0, 1.0]),
      ],
    );
    final old = validPhoto();
    await t.runAsync(
      () => seedWorker(
        fake,
        id: 'r1',
        name: 'Ravi',
        code: 'CC1',
        embedding: [1.0, 0.0],
        photo: old,
      ),
    );
    await open(t);
    await pick(t, 'ravi', 'Ravi · CC1');

    final message = t.widget<Text>(find.text(alreadyRegistered));
    final context = t.element(find.text(alreadyRegistered));
    expect(message.style?.color, Theme.of(context).colorScheme.error);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('CC1'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Register'), findsNothing);
    expect(find.text('Take photo'), findsNothing);

    await t.tap(find.text('Re-register'));
    await t.pump();
    await takePhoto(t);
    expect(enabled(t, 'Save'), isFalse);
    await tickConsent(t);
    expect(enabled(t, 'Save'), isTrue);
    await tapFilled(t, 'Save');

    expect(find.byType(CompleteRegistrationScreen), findsNothing);
    expect(find.text('Photo updated for Ravi'), findsOneWidget);
    final d = (await doc(t, fake, 'employees', 'r1'))!;
    expect(d['faceEmbedding'], [0.0, 1.0]);
    expect(d['name'], 'Ravi');
    expect(d['employeeCode'], 'CC1');
    final photo = (await doc(t, fake, 'employeePhotos', 'r1'))!['photo'];
    expect((photo as Blob).bytes, isNot(old));
  });

  testWidgets('Re-register with the same worker\'s own face is allowed', (
    t,
  ) async {
    final fake = await pumpScreen(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await t.runAsync(
      () => seedWorker(
        fake,
        id: 'r1',
        name: 'Ravi',
        code: 'CC1',
        embedding: [1.0, 0.0],
        photo: validPhoto(),
      ),
    );
    await open(t);
    await pick(t, 'Ravi', 'Ravi · CC1');
    await t.tap(find.text('Re-register'));
    await t.pump();
    await takePhoto(t);
    await tickConsent(t);
    await tapFilled(t, 'Save');

    expect(find.byType(CompleteRegistrationScreen), findsNothing);
    expect(find.text('Photo updated for Ravi'), findsOneWidget);
  });

  testWidgets('photo of another worker with the same name is refused', (
    t,
  ) async {
    final fake = await pumpScreen(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await t.runAsync(() async {
      await seedWorker(
        fake,
        id: 'r1',
        name: 'Ravi',
        code: 'CC1',
        embedding: [1.0, 0.0],
      );
      await seedWorker(fake, id: 'p2', name: 'RAVI', code: 'CC2');
    });
    await open(t);
    await pick(t, 'CC2', 'RAVI · CC2');
    await takePhoto(t);
    await tickConsent(t);
    await tapFilled(t, 'Register');

    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);
    expect(find.byType(CompleteRegistrationScreen), findsOneWidget);
    expect((await doc(t, fake, 'employees', 'p2'))!['faceEmbedding'], isEmpty);
    expect(await doc(t, fake, 'employeePhotos', 'p2'), isNull);
  });

  testWidgets('photo matching a worker with another name is allowed', (
    t,
  ) async {
    final fake = await pumpScreen(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await t.runAsync(() async {
      await seedWorker(
        fake,
        id: 's1',
        name: 'Sunil',
        code: 'CC1',
        embedding: [1.0, 0.0],
      );
      await seedWorker(fake, id: 'p2', name: 'Ramesh', code: 'CC2');
    });
    await open(t);
    await pick(t, 'Ramesh', 'Ramesh · CC2');
    await takePhoto(t);
    await tickConsent(t);
    await tapFilled(t, 'Register');

    expect(find.text('Registered Ramesh'), findsOneWidget);
    expect((await doc(t, fake, 'employees', 'p2'))!['faceEmbedding'], [
      1.0,
      0.0,
    ]);
  });

  testWidgets('editing the search clears the picked worker', (t) async {
    final fake = await pumpScreen(t, [], []);
    await t.runAsync(
      () => seedWorker(fake, id: 'p1', name: 'Ramesh', code: 'CC7'),
    );
    await open(t);
    await pick(t, 'Ramesh', 'Ramesh · CC7');
    expect(find.widgetWithText(FilledButton, 'Register'), findsOneWidget);
    await t.enterText(searchField, 'Rame');
    await t.pump();
    expect(find.widgetWithText(FilledButton, 'Register'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Ramesh · CC7'), findsOneWidget);
  });

  testWidgets('Re-register refused when the photo matches another worker '
      'with the same name', (t) async {
    final fake = await pumpScreen(
      t,
      [validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
      ],
    );
    await t.runAsync(() async {
      await seedWorker(
        fake,
        id: 'r1',
        name: 'Ravi',
        code: 'CC1',
        embedding: [1.0, 0.0],
      );
      await seedWorker(
        fake,
        id: 'r2',
        name: ' ravi ',
        code: 'CC2',
        embedding: [0.0, 1.0],
        photo: validPhoto(),
      );
    });
    await open(t);
    await pick(t, 'CC2', ' ravi  · CC2');
    await t.tap(find.text('Re-register'));
    await t.pump();
    await takePhoto(t);
    await tickConsent(t);
    await tapFilled(t, 'Save');

    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);
    expect(find.byType(CompleteRegistrationScreen), findsOneWidget);
    expect((await doc(t, fake, 'employees', 'r2'))!['faceEmbedding'], [
      0.0,
      1.0,
    ]);
  });

  testWidgets('retake clears the refusal and the consent tick', (t) async {
    final fake = await pumpScreen(
      t,
      [validPhoto(), validPhoto()],
      [
        const FaceFound([1.0, 0.0]),
        const FaceFound([0.0, 1.0]),
      ],
    );
    await t.runAsync(() async {
      await seedWorker(
        fake,
        id: 'r1',
        name: 'Ravi',
        code: 'CC1',
        embedding: [1.0, 0.0],
      );
      await seedWorker(fake, id: 'p2', name: 'RAVI', code: 'CC2');
    });
    await open(t);
    await pick(t, 'CC2', 'RAVI · CC2');
    await takePhoto(t);
    await tickConsent(t);
    await tapFilled(t, 'Register');
    expect(find.text('Already registered: Ravi (CC1)'), findsOneWidget);

    await t.tap(find.widgetWithText(OutlinedButton, 'Retake photo'));
    await t.pump();
    await settle(t);
    expect(find.text('Already registered: Ravi (CC1)'), findsNothing);
    expect(
      t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    expect(enabled(t, 'Register'), isFalse);
  });

  testWidgets('picked worker registered elsewhere switches to the '
      'registered view', (t) async {
    final fake = await pumpScreen(t, [], []);
    await t.runAsync(
      () => seedWorker(fake, id: 'p1', name: 'Ramesh', code: 'CC7'),
    );
    await open(t);
    await pick(t, 'Ramesh', 'Ramesh · CC7');
    expect(find.text(alreadyRegistered), findsNothing);

    await t.runAsync(() async {
      await fake.collection('ATTENDANCE_employees').doc('p1').update({
        'faceEmbedding': [1.0, 0.0],
        'embeddingModel': 'fake-v1',
        'consentGiven': true,
      });
      await fake.collection('ATTENDANCE_employeePhotos').doc('p1').set({
        'photo': Blob(validPhoto()),
      });
    });
    await t.pump();
    await settle(t);

    expect(find.text(alreadyRegistered), findsOneWidget);
    expect(find.text('Re-register'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Register'), findsNothing);
  });
}
