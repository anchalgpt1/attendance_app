import 'dart:typed_data';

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
const worker = Employee(
  id: 'e1',
  name: 'Ravi',
  faceEmbedding: [0.1, 0.2],
  embeddingModel: 'm1',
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

  test('createEmployee writes both docs and photo round-trips', () async {
    final photo = Uint8List.fromList([1, 2, 3, 255, 0]);
    final id = repo
        .createEmployee(
          by: me,
          site: site,
          name: 'Ravi',
          embedding: [0.5, 0.25],
          embeddingModel: 'm1',
          photo: photo,
        )
        .id;
    // The write is fire-and-forget; let the fake apply the batch.
    await Future<void>.delayed(Duration.zero);
    final emp = await db.collection('ATTENDANCE_employees').doc(id).get();
    expect(emp['consentGiven'], true);
    expect(emp['siteId'], 's1');
    expect(emp['createdByUid'], 'u1');
    expect(await repo.getEmployeePhoto(id), photo);
    expect(await repo.getEmployeePhoto('nope'), isNull);
    final list = await repo.watchEmployees('s1').first;
    expect(list.single.faceEmbedding, [0.5, 0.25]);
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

  test('recordMismatch writes the audit doc', () async {
    final photo = Uint8List.fromList([9, 8, 7]);
    await repo.recordMismatch(
      action: AttendanceAction.markOut,
      by: me,
      site: site,
      employee: worker,
      at: DateTime(2026, 11, 29, 18),
      score: 0.3,
      threshold: 0.6,
      photo: photo,
    );
    final q = await db.collection('ATTENDANCE_photoMismatches').get();
    final d = q.docs.single.data();
    expect(d['action'], 'out');
    expect(d['supervisorName'], 'Sam');
    expect(d['quotationNumber'], 'Q-1');
    expect(d['threshold'], 0.6);
    expect((d['photo'] as Blob).bytes, photo);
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
    });

    test('findEmployeeByCode', () async {
      final id = await register();
      expect((await repo.findEmployeeByCode('cc12'))!.id, id);
      expect(await repo.findEmployeeByCode('XX'), isNull);
    });

    test('updateEmployee moves the code and stales the old one', () async {
      final id = await register();
      final existing = (await repo.findEmployeeByCode('CC12'))!;
      await repo.updateEmployee(
        by: me,
        existing: existing,
        name: 'Ravi K',
        code: 'cc99',
        embedding: [0.9],
        embeddingModel: 'm2',
        photo: Uint8List.fromList([7]),
      );
      final e = await repo.findEmployeeByCode('CC99');
      expect(e!.id, id);
      expect(e.name, 'Ravi K');
      expect(e.faceEmbedding, [0.9]);
      expect(await repo.findEmployeeByCode('CC12'), isNull);
      expect(await repo.getEmployeePhoto(id), Uint8List.fromList([7]));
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

  test('recordIdentifyMismatch with no employee', () async {
    await repo.recordIdentifyMismatch(
      by: me,
      site: site,
      reason: 'noMatch',
      score: 0.2,
      photo: Uint8List.fromList([1]),
      at: DateTime(2026, 11, 29, 9),
    );
    final q = await db.collection('ATTENDANCE_photoMismatches').get();
    final d = q.docs.single.data();
    expect(d['action'], 'identify');
    expect(d['reason'], 'noMatch');
    expect(d['employeeId'], '');
    expect(d['siteId'], 's1');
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

    test(
      'fetchEmployeeAttendance returns only that employee in range',
      () async {
        final days = await repo.fetchEmployeeAttendance(
          'e1',
          '2026-11-01',
          '2026-11-30',
        );
        expect(days.map((d) => d.date).toSet(), {
          '2026-11-01',
          '2026-11-15',
          '2026-11-20',
          '2026-11-30',
        });
        expect(days.every((d) => d.employeeId == 'e1'), isTrue);
      },
    );

    test(
      'fetchEmployeesForReport sorts by name and parses createdAt',
      () async {
        final col = db.collection('ATTENDANCE_employees');
        final made = DateTime(2026, 11, 3, 10);
        for (final (id, name, siteId) in [
          ('a', 'ravi', 's1'),
          ('b', 'Asha', 's1'),
          ('c', 'Zed', 's2'),
        ]) {
          await col.doc(id).set({
            'siteId': siteId,
            'name': name,
            'faceEmbedding': [0.1],
            'embeddingModel': 'm1',
            'createdAt': Timestamp.fromDate(made),
          });
        }
        final list = await repo.fetchEmployeesForReport('s1');
        expect(list.map((e) => e.name), ['Asha', 'ravi']);
        expect(list.first.createdAt, made);
      },
    );
  });
}
