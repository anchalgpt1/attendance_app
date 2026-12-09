import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'face/face_matcher.dart';
import 'models.dart';

/// All Firestore access.
///
/// Collections (all prefixed with [collectionPrefix] so the Firebase project
/// can be shared with other apps); see the design spec, section 9, for fields:
/// * `users/{uid}`, `sites/{id}`, `employees/{id}`, `employeePhotos/{id}`
/// * `attendance/{employeeId}_{yyyy-MM-dd}` - one worker's day
/// * `siteWorkers/{siteId}_{employeeId}` - a worker on a site's list
/// * `photoMismatches/{autoId}` - audit of failed face matches
///
/// `inAt` / `outAt` are the device's clock so they show immediately, even
/// offline; the `...ServerAt` fields are Firestore server time for audit.
/// Writes are not awaited by callers: Firestore applies them to the local
/// cache immediately and syncs when back online.
const collectionPrefix = 'ATTENDANCE_';

class Repository {
  Repository(this._db);

  static Repository instance = Repository(FirebaseFirestore.instance);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _db.collection('$collectionPrefix$name');

  CollectionReference<Map<String, dynamic>> get _users => _col('users');
  CollectionReference<Map<String, dynamic>> get _sites => _col('sites');
  CollectionReference<Map<String, dynamic>> get _employees => _col('employees');
  CollectionReference<Map<String, dynamic>> get _photos =>
      _col('employeePhotos');
  CollectionReference<Map<String, dynamic>> get _codes => _col('employeeCodes');
  CollectionReference<Map<String, dynamic>> get _attendance =>
      _col('attendance');
  CollectionReference<Map<String, dynamic>> get _siteWorkers =>
      _col('siteWorkers');
  CollectionReference<Map<String, dynamic>> get _mismatches =>
      _col('photoMismatches');

  static int _byName(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());

  // ---------------------------------------------------------------- users

  Stream<AppUser?> watchUser(String uid) => _users
      .doc(uid)
      .snapshots()
      .map((d) => d.exists ? AppUser.fromDoc(d) : null);

  Future<void> createUser(String uid, String name) => _users.doc(uid).set({
    'name': name,
    'role': 'supervisor',
    'createdAt': FieldValue.serverTimestamp(),
  });

  // ---------------------------------------------------------------- sites

  Stream<List<Site>> watchSites() => _sites.snapshots().map((q) {
    final list = q.docs.map(Site.fromDoc).toList();
    list.sort((a, b) => _byName(a.name, b.name));
    return list;
  });

  /// Returns the new site's id immediately; [saved] is the un-awaited write.
  ({String id, Future<void> saved}) createSite({
    required AppUser by,
    required String name,
    required String quotationNumber,
    required String city,
  }) {
    final ref = _sites.doc();
    final saved = ref.set({
      'name': name,
      'quotationNumber': quotationNumber,
      'city': city,
      'createdByUid': by.uid,
      'createdByName': by.name,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return (id: ref.id, saved: saved);
  }

  // ------------------------------------------------------------ employees

  Stream<List<Employee>> watchAllEmployees() => _employees.snapshots().map((q) {
    final list = q.docs.map(Employee.fromDoc).toList();
    list.sort((a, b) => _byName(a.name, b.name));
    return list;
  });

  /// Every worker, from the server (never the local cache), sorted by name.
  /// For reports, where a cached list could be missing or stale.
  Future<List<Employee>> fetchAllEmployees() async {
    final q = await _employees.get(const GetOptions(source: Source.server));
    final list = q.docs.map(Employee.fromDoc).toList();
    list.sort((a, b) => _byName(a.name, b.name));
    return list;
  }

  /// The worker whose current code is [code], or null.
  ///
  /// Searches the employees list first: it is kept in the local cache, so
  /// this works offline for every worker the phone has seen. Falls back to
  /// `employeeCodes/{code}` then the employee; that may throw offline. Null
  /// when the code is invalid, unused, or stale (its worker changed code).
  Future<Employee?> findEmployeeByCode(String code) async {
    final key = normalizeCode(code);
    if (!isValidCode(key)) return null;
    final cached = await watchAllEmployees().first;
    final hit = cached.where((e) => e.employeeCode == key).firstOrNull;
    if (hit != null) return hit;
    final c = await _codes.doc(key).get();
    final id = c.data()?['employeeId'] as String?;
    if (id == null) return null;
    final e = await _employees.doc(id).get();
    if (!e.exists) return null;
    final emp = Employee.fromDoc(e);
    return emp.employeeCode == key ? emp : null;
  }

  /// The `employeeId` stored in `employeeCodes/{code}`, or null if the code
  /// was never used. Unlike [findEmployeeByCode] this includes stale codes: a
  /// code stays reserved to its worker even after they change code.
  Future<String?> codeOwnerId(String code, {bool serverOnly = true}) async {
    final key = normalizeCode(code);
    if (!isValidCode(key)) return null;
    final opts = serverOnly ? const GetOptions(source: Source.server) : null;
    final c = await _codes.doc(key).get(opts);
    return c.data()?['employeeId'] as String?;
  }

  /// Registers a worker (no site) with a unique code. Returns the new id
  /// immediately; [saved] is the un-awaited batch commit.
  ({String id, Future<void> saved}) registerEmployee({
    required AppUser by,
    required String name,
    required String code,
    required List<double> embedding,
    required String embeddingModel,
    required Uint8List photo,
  }) {
    final key = normalizeCode(code);
    final ref = _employees.doc();
    final batch = _db.batch();
    batch.set(ref, {
      'name': name,
      'employeeCode': key,
      'faceEmbedding': embedding,
      'embeddingModel': embeddingModel,
      'consentGiven': true,
      'consentAt': FieldValue.serverTimestamp(),
      'createdByUid': by.uid,
      'createdByName': by.name,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.set(_photos.doc(ref.id), {'photo': Blob(photo)});
    batch.set(_codes.doc(key), {
      'employeeId': ref.id,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return (id: ref.id, saved: batch.commit());
  }

  Future<void> updateEmployee({
    required AppUser by,
    required Employee existing,
    required String name,
    required String code,
    required List<double> embedding,
    required String embeddingModel,
    required Uint8List photo,
  }) {
    final key = normalizeCode(code);
    final batch = _db.batch();
    batch.update(_employees.doc(existing.id), {
      'name': name,
      'employeeCode': key,
      'faceEmbedding': embedding,
      'embeddingModel': embeddingModel,
      'updatedByUid': by.uid,
      'updatedByName': by.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(_photos.doc(existing.id), {'photo': Blob(photo)});
    if (key != existing.employeeCode) {
      batch.set(_codes.doc(key), {
        'employeeId': existing.id,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    return batch.commit();
  }

  Future<Uint8List?> getEmployeePhoto(String employeeId) async {
    final d = await _photos.doc(employeeId).get();
    return (d.data()?['photo'] as Blob?)?.bytes;
  }

  // ----------------------------------------------------------- attendance

  static String attendanceId(String employeeId, String date) =>
      '${employeeId}_$date';

  Stream<AttendanceDay?> watchAttendance(String employeeId, String date) =>
      _attendance
          .doc(attendanceId(employeeId, date))
          .snapshots()
          .map((d) => d.exists ? AttendanceDay.fromDoc(d) : null);

  /// A site's attendance for one day, keyed by employee id.
  Stream<Map<String, AttendanceDay>> watchSiteDay(String siteId, String date) =>
      _attendance
          .where('siteId', isEqualTo: siteId)
          .where('date', isEqualTo: date)
          .snapshots()
          .map((q) {
            final days = q.docs.map(AttendanceDay.fromDoc);
            return {for (final d in days) d.employeeId: d};
          });

  /// Range fetches for reports. Always from the server so a report never
  /// silently omits days that are not in the local cache.
  Future<List<AttendanceDay>> fetchSiteAttendance(
    String siteId,
    String fromKey,
    String toKey,
  ) => _fetchRange('siteId', siteId, fromKey, toKey);

  /// All sites, date range only.
  Future<List<AttendanceDay>> fetchAllAttendance(
    String fromKey,
    String toKey,
  ) async {
    final q = await _attendance
        .where('date', isGreaterThanOrEqualTo: fromKey)
        .where('date', isLessThanOrEqualTo: toKey)
        .get(const GetOptions(source: Source.server));
    return q.docs.map(AttendanceDay.fromDoc).toList();
  }

  Future<List<AttendanceDay>> _fetchRange(
    String field,
    String value,
    String fromKey,
    String toKey,
  ) async {
    final q = await _attendance
        .where(field, isEqualTo: value)
        .where('date', isGreaterThanOrEqualTo: fromKey)
        .where('date', isLessThanOrEqualTo: toKey)
        .get(const GetOptions(source: Source.server));
    return q.docs.map(AttendanceDay.fromDoc).toList();
  }

  Future<void> markIn({
    required AppUser by,
    required Site site,
    required Employee employee,
    required DateTime at,
    required MarkMethod method,
    double? score,
  }) {
    final date = dateKey(at);
    return _attendance.doc(attendanceId(employee.id, date)).set({
      'employeeId': employee.id,
      'employeeName': employee.name,
      'siteId': site.id,
      'siteName': site.name,
      'date': date,
      'inAt': Timestamp.fromDate(at),
      'inServerAt': FieldValue.serverTimestamp(),
      'inByUid': by.uid,
      'inByName': by.name,
      'inMethod': method.value,
      'inScore': ?score,
    });
  }

  Future<void> markOut({
    required AppUser by,
    required Site site,
    required Employee employee,
    required DateTime at,
    required MarkMethod method,
    double? score,
    required Amounts amounts,
  }) => _attendance.doc(attendanceId(employee.id, dateKey(at))).update({
    'outAt': Timestamp.fromDate(at),
    'outServerAt': FieldValue.serverTimestamp(),
    'outByUid': by.uid,
    'outByName': by.name,
    'outMethod': method.value,
    'outScore': ?score,
    'refreshments': amounts.refreshments,
    'dailyExpense': amounts.dailyExpense,
    'advance': amounts.advance,
  });

  // ----------------------------------------------------------- mismatches

  /// Audit of a find-by-photo attempt that matched nobody or was rejected.
  /// [reason] is `'noMatch'` or `'rejected'`.
  Future<void> recordIdentifyMismatch({
    required AppUser by,
    required Site site,
    required String reason,
    Employee? employee,
    required double score,
    required Uint8List photo,
    required DateTime at,
  }) => _mismatches.add({
    'action': 'identify',
    'reason': reason,
    'employeeId': employee?.id ?? '',
    'employeeName': employee?.name ?? '',
    'siteId': site.id,
    'siteName': site.name,
    'quotationNumber': site.quotationNumber,
    'supervisorUid': by.uid,
    'supervisorName': by.name,
    'attemptedAt': Timestamp.fromDate(at),
    'serverAt': FieldValue.serverTimestamp(),
    'score': score,
    'photo': Blob(photo),
  });

  Stream<List<SiteWorker>> watchSiteWorkers(String siteId) => _siteWorkers
      .where('siteId', isEqualTo: siteId)
      .snapshots()
      .map((q) => q.docs.map(SiteWorker.fromDoc).toList());

  /// Adds [employee] to [site]'s list. Callers do not await it. A worker
  /// already on the list is skipped (the rules deny an overwrite), judged
  /// from the local cache only, so it never waits on the network.
  Future<void> addWorkerToSite({
    required AppUser by,
    required Site site,
    required Employee employee,
  }) async {
    final ref = _siteWorkers.doc('${site.id}_${employee.id}');
    try {
      final cached = await ref.get(const GetOptions(source: Source.cache));
      if (cached.exists) return;
    } catch (_) {
      // Not in the cache: try the write anyway.
    }
    await ref.set({
      'siteId': site.id,
      'employeeId': employee.id,
      'employeeName': employee.name,
      'employeeCode': employee.employeeCode,
      'addedByUid': by.uid,
      'addedByName': by.name,
      'addedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Audit of a face match that failed or was rejected on mark in / out.
  Future<void> recordMismatch({
    required AttendanceAction action,
    required AppUser by,
    required Site site,
    required Employee employee,
    required DateTime at,
    required double score,
    required Uint8List photo,
  }) => _mismatches.add({
    'action': action == AttendanceAction.markOut ? 'out' : 'in',
    'employeeId': employee.id,
    'employeeName': employee.name,
    'siteId': site.id,
    'siteName': site.name,
    'quotationNumber': site.quotationNumber,
    'supervisorUid': by.uid,
    'supervisorName': by.name,
    'attemptedAt': Timestamp.fromDate(at),
    'serverAt': FieldValue.serverTimestamp(),
    'score': score,
    'threshold': matchThreshold,
    'photo': Blob(photo),
  });
}
