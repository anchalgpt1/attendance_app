import 'package:cloud_firestore/cloud_firestore.dart';

/// Every signed-in user is a supervisor.
class AppUser {
  const AppUser({required this.uid, required this.name, required this.role});

  final String uid;
  final String name;
  final String role;

  bool get isManager => role == 'manager';

  factory AppUser.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return AppUser(
      uid: d.id,
      name: m['name'] as String? ?? '',
      role: m['role'] as String? ?? 'supervisor',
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

class Site {
  const Site({
    required this.id,
    required this.name,
    required this.quotationNumber,
    required this.city,
  });

  final String id;
  final String name;
  final String quotationNumber;
  final String city;

  factory Site.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return Site(
      id: d.id,
      name: m['name'] as String? ?? '',
      quotationNumber: m['quotationNumber'] as String? ?? '',
      city: m['city'] as String? ?? '',
    );
  }
}

class Employee {
  const Employee({
    required this.id,
    required this.siteId,
    required this.name,
    required this.faceEmbedding,
    required this.embeddingModel,
    this.createdAt,
  });

  final String id;
  final String siteId;
  final String name;
  final List<double> faceEmbedding;
  final String embeddingModel;

  /// When the worker was registered; null for legacy docs without it.
  final DateTime? createdAt;

  factory Employee.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return Employee(
      id: d.id,
      siteId: m['siteId'] as String? ?? '',
      name: m['name'] as String? ?? '',
      faceEmbedding: [
        for (final v in (m['faceEmbedding'] as List<dynamic>? ?? const []))
          (v as num).toDouble(),
      ],
      embeddingModel: m['embeddingModel'] as String? ?? '',
      createdAt: (m['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// One worker's attendance for one day.
class AttendanceDay {
  const AttendanceDay({
    required this.id,
    required this.employeeId,
    required this.date,
    this.inAt,
    this.outAt,
  });

  final String id;
  final String employeeId;

  /// [dateKey] of the day.
  final String date;
  final DateTime? inAt;
  final DateTime? outAt;

  factory AttendanceDay.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return AttendanceDay(
      id: d.id,
      employeeId: m['employeeId'] as String? ?? '',
      date: m['date'] as String? ?? '',
      inAt: (m['inAt'] as Timestamp?)?.toDate(),
      outAt: (m['outAt'] as Timestamp?)?.toDate(),
    );
  }
}

enum AttendanceAction { markIn, markOut, complete }

AttendanceAction nextAction(AttendanceDay? day) {
  if (day?.inAt == null) return AttendanceAction.markIn;
  if (day!.outAt == null) return AttendanceAction.markOut;
  return AttendanceAction.complete;
}
