import 'package:cloud_firestore/cloud_firestore.dart';

import 'models.dart';

/// All Firestore access.
///
/// Collections (all prefixed with [collectionPrefix] so the Firebase project
/// can be shared with other apps):
/// * `ATTENDANCE_users/{uid}` – `{name, role: 'employee' | 'manager', createdAt}`
/// * `ATTENDANCE_records/{uid}_{yyyy-MM-dd}` – one person's day:
///   `{uid, name, date, checkIn, checkOut, checkInServer, checkOutServer}`
///
/// `checkIn` / `checkOut` are the device's clock so they show immediately,
/// even offline; the `...Server` fields are Firestore server time for audit.
/// Writes are not awaited for completion: Firestore applies them to the
/// local cache immediately and syncs when back online.
const collectionPrefix = 'ATTENDANCE_';

class Repository {
  Repository._();
  static final instance = Repository._();

  final _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _users =>
      _db.collection('${collectionPrefix}users');
  CollectionReference<Map<String, dynamic>> get _records =>
      _db.collection('${collectionPrefix}records');

  // ---------------------------------------------------------------- users

  Stream<AppUser?> watchUser(String uid) => _users
      .doc(uid)
      .snapshots()
      .map((d) => d.exists ? AppUser.fromDoc(d) : null);

  Future<void> createUser(String uid, String name) => _users.doc(uid).set({
    'name': name,
    'role': UserRole.employee.name,
    'createdAt': FieldValue.serverTimestamp(),
  });

  // -------------------------------------------------------------- records

  static String recordId(String uid, String date) => '${uid}_$date';

  Stream<AttendanceRecord?> watchRecord(String uid, String date) => _records
      .doc(recordId(uid, date))
      .snapshots()
      .map((d) => d.exists ? AttendanceRecord.fromDoc(d) : null);

  /// A person's own history, newest day first.
  Stream<List<AttendanceRecord>> watchMyRecords(String uid) =>
      _records.where('uid', isEqualTo: uid).snapshots().map((q) {
        final list = q.docs.map(AttendanceRecord.fromDoc).toList();
        // Sorted here rather than in the query to avoid a composite index.
        list.sort((a, b) => b.date.compareTo(a.date));
        return list;
      });

  /// Everyone's records for one day (managers only).
  Stream<List<AttendanceRecord>> watchDay(String date) =>
      _records.where('date', isEqualTo: date).snapshots().map((q) {
        final list = q.docs.map(AttendanceRecord.fromDoc).toList();
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return list;
      });

  Future<void> checkIn(AppUser user) {
    final now = DateTime.now();
    final date = dateKey(now);
    return _records.doc(recordId(user.uid, date)).set({
      'uid': user.uid,
      'name': user.name,
      'date': date,
      'checkIn': Timestamp.fromDate(now),
      'checkInServer': FieldValue.serverTimestamp(),
    });
  }

  Future<void> checkOut(AttendanceRecord record) =>
      _records.doc(record.id).update({
        'checkOut': Timestamp.now(),
        'checkOutServer': FieldValue.serverTimestamp(),
      });
}
