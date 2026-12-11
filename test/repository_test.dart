import 'dart:typed_data';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/models.dart';
import 'package:attendance_app/repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

const me = AppUser(uid: 'u1', name: 'Sam', role: 'supervisor');
const site = Site(
  id: 's1',
  name: 'Tower',
  quotationNumber: 'Q-1',
  city: 'Pune',
);
const siteA = Site(id: 'sA', name: 'A', quotationNumber: 'q', city: 'c');
const worker = Employee(
  id: 'e1',
  name: 'Ravi',
  faceEmbedding: [0.1, 0.2],
  embeddingModel: 'm1',
  employeeCode: 'R1',
);

void main() {
  late FakeFirebaseFirestore db;
  late Repository repo;

  setUp(() {
    db = FakeFirebaseFirestore();
    repo = Repository(db);
  });

  test('createUser writes supervisor role', () async {
    await repo.createUser('u1', 'Sam');
    final d = await db.collection('ATTENDANCE_users').doc('u1').get();
    expect(d['role'], 'supervisor');
    expect(d['name'], 'Sam');
  });

  test('watchSites sorts case-insensitively', () async {
    for (final n in ['Beta', 'gamma', 'alpha']) {
      repo.createSite(by: me, name: n, quotationNumber: 'q', city: 'c');
    }
    final sites = await repo.watchSites().first;
    expect(sites.map((s) => s.name), ['alpha', 'Beta', 'gamma']);
  });

  test('markIn then markOut', () async {
    await repo.markIn(
      by: me,
      site: site,
      employee: worker,
      at: DateTime(2026, 11, 29, 9, 42),
      method: MarkMethod.photo,
      score: 0.9,
    );
    final d = await db
        .collection('ATTENDANCE_attendance')
        .doc('e1_2026-11-29')
        .get();
    expect(d['siteId'], 's1');
    expect(d['employeeName'], 'Ravi');
    expect(d['inByName'], 'Sam');

    await repo.markOut(
      by: me,
      site: site,
      employee: worker,
      at: DateTime(2026, 11, 29, 18, 5),
      method: MarkMethod.photo,
      score: 0.8,
      amounts: const Amounts(),
    );
    final day = await repo.watchAttendance('e1', '2026-11-29').first;
    expect(day!.inAt, DateTime(2026, 11, 29, 9, 42));
    expect(day.outAt, DateTime(2026, 11, 29, 18, 5));
    expect(await repo.watchAttendance('e1', '2026-11-30').first, isNull);
  });

  test('watchSiteDay filters by site and date', () async {
    final col = db.collection('ATTENDANCE_attendance');
    await col.doc('a_2026-11-29').set({
      'employeeId': 'a',
      'siteId': 's1',
      'date': '2026-11-29',
    });
    await col.doc('b_2026-11-29').set({
      'employeeId': 'b',
      'siteId': 's2',
      'date': '2026-11-29',
    });
    await col.doc('c_2026-11-28').set({
      'employeeId': 'c',
      'siteId': 's1',
      'date': '2026-11-28',
    });
    final m = await repo.watchSiteDay('s1', '2026-11-29').first;
    expect(m.keys, ['a']);
  });

  test('watchDay returns every site for that date', () async {
    final col = db.collection('ATTENDANCE_attendance');
    await col.doc('a_2026-11-29').set({
      'employeeId': 'a',
      'siteId': 's1',
      'date': '2026-11-29',
    });
    await col.doc('b_2026-11-29').set({
      'employeeId': 'b',
      'siteId': 's2',
      'date': '2026-11-29',
    });
    await col.doc('c_2026-11-28').set({
      'employeeId': 'c',
      'siteId': 's1',
      'date': '2026-11-28',
    });
    final m = await repo.watchDay('2026-11-29').first;
    expect(m.keys.toSet(), {'a', 'b'});
    expect(m['b']!.siteId, 's2');
  });

  group('register flow', () {
    final photo = Uint8List.fromList([1, 2, 3]);

    Future<String> register({String code = ' cc 12 '}) async {
      final r = repo.registerEmployee(
        by: me,
        name: 'Ravi',
        code: code,
        embedding: [0.5],
        embeddingModel: 'm1',
        photo: photo,
      );
      await r.saved;
      return r.id;
    }

    test('registerEmployee writes employee, code and photo docs', () async {
      final id = await register();
      final emp = await db.collection('ATTENDANCE_employees').doc(id).get();
      expect(emp['employeeCode'], 'CC12');
      expect(emp.data()!.containsKey('siteId'), isFalse);
      final c = await db
          .collection('ATTENDANCE_employeeCodes')
          .doc('CC12')
          .get();
      expect(c['employeeId'], id);
      expect(await repo.getEmployeePhoto(id), photo);
      expect(await repo.getEmployeePhoto('nope'), isNull);
    });

    test(
      'partial registration writes no face data, consent or photo',
      () async {
        final r = repo.registerEmployee(by: me, name: 'Ravi', code: ' cc 12 ');
        await r.saved;
        final emp = await db.collection('ATTENDANCE_employees').doc(r.id).get();
        expect(emp['faceEmbedding'], isEmpty);
        expect(emp['embeddingModel'], '');
        expect(emp['consentGiven'], false);
        expect(emp.data()!.containsKey('consentAt'), isFalse);
        expect(emp['createdByUid'], 'u1');
        expect(await repo.getEmployeePhoto(r.id), isNull);
        final c = await db
            .collection('ATTENDANCE_employeeCodes')
            .doc('CC12')
            .get();
        expect(c['employeeId'], r.id);
        expect(Employee.fromDoc(emp).isRegistered, isFalse);
      },
    );

    test('full registration is consented and registered', () async {
      final id = await register();
      final emp = await db.collection('ATTENDANCE_employees').doc(id).get();
      expect(emp['consentGiven'], true);
      expect(emp.data()!.containsKey('consentAt'), isTrue);
      expect(Employee.fromDoc(emp).isRegistered, isTrue);
    });

    test('registerEmployee needs all photo parts or none', () {
      expect(
        () => repo.registerEmployee(
          by: me,
          name: 'R',
          code: 'X1',
          embedding: [0.5],
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('setEmployeePhoto changes only the photo fields', () async {
      final r = repo.registerEmployee(by: me, name: 'Ravi', code: 'CC12');
      await r.saved;
      final before = Employee.fromDoc(
        await db.collection('ATTENDANCE_employees').doc(r.id).get(),
      );
      await repo.setEmployeePhoto(
        by: me,
        employee: before,
        embedding: [0.5, 0.6],
        embeddingModel: 'm1',
        photo: photo,
      );
      final emp = await db.collection('ATTENDANCE_employees').doc(r.id).get();
      expect(emp['name'], 'Ravi');
      expect(emp['employeeCode'], 'CC12');
      expect(emp['faceEmbedding'], [0.5, 0.6]);
      expect(emp['embeddingModel'], 'm1');
      expect(emp['consentGiven'], true);
      expect(emp.data()!.containsKey('consentAt'), isTrue);
      expect(emp['updatedByUid'], 'u1');
      expect(emp['updatedByName'], 'Sam');
      expect(emp.data()!.containsKey('updatedAt'), isTrue);
      expect(await repo.getEmployeePhoto(r.id), photo);
      expect(Employee.fromDoc(emp).isRegistered, isTrue);
    });

    test('lookups with an invalid code return null without a read', () async {
      expect(await repo.codeOwnerId('CC/045'), isNull);
    });

    test('fetchAllEmployees returns every worker', () async {
      final id = await register();
      final list = await repo.fetchAllEmployees();
      expect(list.single.id, id);
      expect(list.single.employeeCode, 'CC12');
    });

    test('codeOwnerId returns the code doc owner', () async {
      final id = await register();
      expect(await repo.codeOwnerId(' cc 12 '), id);
      expect(await repo.codeOwnerId('XX'), isNull);
    });

    test('watchAllEmployees sorts by name', () async {
      await register();
      repo.registerEmployee(
        by: me,
        name: 'asha',
        code: 'A1',
        embedding: [0.1],
        embeddingModel: 'm1',
        photo: photo,
      );
      await Future<void>.delayed(Duration.zero);
      final list = await repo.watchAllEmployees().first;
      expect(list.map((e) => e.name), ['asha', 'Ravi']);
    });
  });

  test('markIn by code omits inScore', () async {
    await repo.markIn(
      by: me,
      site: site,
      employee: worker,
      at: DateTime(2026, 11, 29, 9),
      method: MarkMethod.code,
    );
    final d = await db
        .collection('ATTENDANCE_attendance')
        .doc('e1_2026-11-29')
        .get();
    expect(d['inMethod'], 'code');
    expect(d.data()!.containsKey('inScore'), isFalse);
  });

  test('markOut writes method and amounts', () async {
    await repo.markIn(
      by: me,
      site: site,
      employee: worker,
      at: DateTime(2026, 11, 29, 9),
      method: MarkMethod.photo,
      score: 0.9,
    );
    await repo.markOut(
      by: me,
      site: site,
      employee: worker,
      at: DateTime(2026, 11, 29, 18),
      method: MarkMethod.photo,
      score: 0.8,
      amounts: const Amounts(refreshments: 50, advance: 200),
    );
    final d = await db
        .collection('ATTENDANCE_attendance')
        .doc('e1_2026-11-29')
        .get();
    expect(d['refreshments'], 50.0);
    expect(d['dailyExpense'], 0.0);
    expect(d['advance'], 200.0);
    expect(d['outMethod'], 'photo');
    final day = await repo.watchAttendance('e1', '2026-11-29').first;
    expect(day!.advance, 200.0);
    expect(day.inMethod, 'photo');
  });

  test('fromDoc defaults for legacy records', () async {
    await db.collection('ATTENDANCE_attendance').doc('x_2026-11-29').set({
      'employeeId': 'x',
      'date': '2026-11-29',
    });
    final d = await repo.watchAttendance('x', '2026-11-29').first;
    expect(d!.inMethod, isNull);
    expect(d.outMethod, isNull);
    expect(d.refreshments, 0);
    expect(d.dailyExpense, 0);
    expect(d.advance, 0);
    expect(d.siteName, '');
  });

  test('addWorkerToSite writes the site worker record', () async {
    await repo.addWorkerToSite(by: me, site: siteA, employee: worker);
    final d = await db.collection('ATTENDANCE_siteWorkers').doc('sA_e1').get();
    expect(d.data()!.keys.toSet(), {
      'siteId',
      'employeeId',
      'employeeName',
      'employeeCode',
      'addedByUid',
      'addedByName',
      'addedAt',
    });
    expect(d['siteId'], 'sA');
    expect(d['employeeId'], 'e1');
    expect(d['employeeName'], 'Ravi');
    expect(d['employeeCode'], 'R1');
    expect(d['addedByUid'], 'u1');
    expect(d['addedByName'], 'Sam');
  });

  test('watchSiteWorkers returns only that site', () async {
    await repo.addWorkerToSite(by: me, site: siteA, employee: worker);
    await repo.addWorkerToSite(
      by: me,
      site: const Site(id: 'sB', name: 'B', quotationNumber: 'q', city: 'c'),
      employee: worker,
    );
    final list = await repo.watchSiteWorkers('sA').first;
    expect(list.map((w) => w.siteId), ['sA']);
    expect(list.single.employeeId, 'e1');
    expect(list.single.addedAt, isNotNull);
  });

  test('adding the same worker twice leaves one doc, unchanged', () async {
    await repo.addWorkerToSite(by: me, site: siteA, employee: worker);
    final first = await db.collection('ATTENDANCE_siteWorkers').get();
    final by2 = const AppUser(uid: 'u2', name: 'Other', role: 'supervisor');
    await repo.addWorkerToSite(by: by2, site: siteA, employee: worker);
    final q = await db.collection('ATTENDANCE_siteWorkers').get();
    expect(q.docs, hasLength(1));
    expect(q.docs.single['addedByUid'], first.docs.single['addedByUid']);
  });

  test('recordMismatch for mark out', () async {
    await repo.recordMismatch(
      action: AttendanceAction.markOut,
      by: me,
      site: site,
      employee: worker,
      at: DateTime(2026, 11, 29, 9),
      score: 0.3,
      photo: Uint8List.fromList([1]),
    );
    final q = await db.collection('ATTENDANCE_photoMismatches').get();
    final d = q.docs.single.data();
    expect(d['action'], 'out');
    expect(d['employeeId'], 'e1');
    expect(d['employeeName'], 'Ravi');
    expect(d['siteId'], 's1');
    expect(d['siteName'], 'Tower');
    expect(d['quotationNumber'], 'Q-1');
    expect(d['supervisorUid'], 'u1');
    expect(d['score'], 0.3);
    expect(d['threshold'], matchThreshold);
    expect(d['photo'], isNotNull);
  });

  test('fetchAllAttendance spans sites within range', () async {
    final col = db.collection('ATTENDANCE_attendance');
    for (final (e, s, date) in [
      ('a', 's1', '2026-11-10'),
      ('b', 's2', '2026-11-12'),
      ('c', 's1', '2026-12-01'),
    ]) {
      await col.doc('${e}_$date').set({
        'employeeId': e,
        'siteId': s,
        'date': date,
      });
    }
    final days = await repo.fetchAllAttendance('2026-11-01', '2026-11-30');
    expect(days.map((d) => d.employeeId).toSet(), {'a', 'b'});
  });

  group('range fetches', () {
    Future<void> seed(String emp, String site, String date) =>
        db.collection('ATTENDANCE_attendance').doc('${emp}_$date').set({
          'employeeId': emp,
          'employeeName': emp,
          'siteId': site,
          'siteName': site,
          'date': date,
          'inAt': Timestamp.fromDate(DateTime(2026, 11, 1, 9)),
        });

    setUp(() async {
      for (final d in [
        '2026-10-31',
        '2026-11-01',
        '2026-11-15',
        '2026-11-30',
        '2026-12-01',
      ]) {
        await seed('e1', 's1', d);
      }
      await seed('e2', 's1', '2026-11-15');
      await seed('e3', 's2', '2026-11-15');
      await seed('e1', 's2', '2026-11-20');
    });

    test('fetchSiteAttendance returns only the site docs in range', () async {
      final days = await repo.fetchSiteAttendance(
        's1',
        '2026-11-01',
        '2026-11-30',
      );
      expect(days.map((d) => '${d.employeeId}_${d.date}').toSet(), {
        'e1_2026-11-01',
        'e1_2026-11-15',
        'e1_2026-11-30',
        'e2_2026-11-15',
      });
    });
  });
}
