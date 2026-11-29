import 'package:cloud_firestore/cloud_firestore.dart';

enum UserRole { employee, manager }

class AppUser {
  const AppUser({required this.uid, required this.name, required this.role});

  final String uid;
  final String name;
  final UserRole role;

  bool get isManager => role == UserRole.manager;

  factory AppUser.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return AppUser(
      uid: d.id,
      name: m['name'] as String? ?? '',
      role: m['role'] == 'manager' ? UserRole.manager : UserRole.employee,
    );
  }
}

/// `yyyy-MM-dd` in the device's local time; used as the attendance day key.
String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime parseDateKey(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

/// One person's attendance for one day.
class AttendanceRecord {
  const AttendanceRecord({
    required this.id,
    required this.uid,
    required this.name,
    required this.date,
    this.checkIn,
    this.checkOut,
  });

  final String id;
  final String uid;
  final String name;

  /// [dateKey] of the day.
  final String date;
  final DateTime? checkIn;
  final DateTime? checkOut;

  bool get isCheckedIn => checkIn != null && checkOut == null;

  Duration? get worked => checkIn != null && checkOut != null
      ? checkOut!.difference(checkIn!)
      : null;

  factory AttendanceRecord.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return AttendanceRecord(
      id: d.id,
      uid: m['uid'] as String? ?? '',
      name: m['name'] as String? ?? '',
      date: m['date'] as String? ?? '',
      checkIn: (m['checkIn'] as Timestamp?)?.toDate(),
      checkOut: (m['checkOut'] as Timestamp?)?.toDate(),
    );
  }
}
