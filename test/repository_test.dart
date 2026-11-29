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
  siteId: 's1',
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
      score: 0.8,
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
