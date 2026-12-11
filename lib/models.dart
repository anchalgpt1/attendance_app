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

/// Canonical form of an employee code: no whitespace, upper case.
String normalizeCode(String raw) =>
    raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();

final _codePattern = RegExp(r'^[A-Z0-9_-]+$');
final _reservedId = RegExp(r'^__.*__$');

/// Whether a normalized code can be stored. Codes are Firestore document
/// ids, which cannot hold `/`; `.`, `..` and `__x__` are reserved.
bool isValidCode(String normalized) =>
    _codePattern.hasMatch(normalized) && !_reservedId.hasMatch(normalized);

/// Shown under a code box when [isValidCode] fails.
const invalidCodeMessage = 'Use only letters, numbers, - and _';

class Employee {
  const Employee({
    required this.id,
    required this.name,
    required this.faceEmbedding,
    required this.embeddingModel,
    this.employeeCode = '',
    this.createdAt,
  });

  final String id;
  final String name;
  final List<double> faceEmbedding;
  final String embeddingModel;

  /// Normalized unique code; empty for legacy docs without one.
  final String employeeCode;

  /// When the worker was registered; null for legacy docs without it.
  final DateTime? createdAt;

  /// Whether a reference photo has been taken. Workers registered by a
  /// manager without a photo have an empty embedding.
  bool get isRegistered => faceEmbedding.isNotEmpty;

  factory Employee.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return Employee(
      id: d.id,
      name: m['name'] as String? ?? '',
      faceEmbedding: [
        for (final v in (m['faceEmbedding'] as List<dynamic>? ?? const []))
          (v as num).toDouble(),
      ],
      embeddingModel: m['embeddingModel'] as String? ?? '',
      employeeCode: m['employeeCode'] as String? ?? '',
      createdAt: (m['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

enum MarkMethod {
  photo,
  code;

  String get value => name;
}

/// Money entered when marking out.
class Amounts {
  const Amounts({
    this.refreshments = 0,
    this.dailyExpense = 0,
    this.advance = 0,
  });

  final double refreshments;
  final double dailyExpense;
  final double advance;
}

final _amountPattern = RegExp(r'^\d+(\.\d{1,2})?$');

/// Parses an amount box: a non-negative number with at most 2 decimals.
/// Null when blank or invalid (amounts are required).
double? parseAmount(String raw) {
  final s = raw.trim();
  return _amountPattern.hasMatch(s) ? double.parse(s) : null;
}

/// One worker's attendance for one day.
class AttendanceDay {
  const AttendanceDay({
    required this.id,
    required this.employeeId,
    required this.date,
    this.inAt,
    this.outAt,
    this.employeeName = '',
    this.siteId = '',
    this.siteName = '',
    this.inByName = '',
    this.outByName = '',
    this.inMethod,
    this.outMethod,
    this.refreshments = 0,
    this.dailyExpense = 0,
    this.advance = 0,
  });

  final String id;
  final String employeeId;

  /// [dateKey] of the day.
  final String date;
  final DateTime? inAt;
  final DateTime? outAt;
  final String employeeName;
  final String siteId;
  final String siteName;
  final String inByName;
  final String outByName;

  /// `'photo'` or `'code'`; null on older records, which readers treat as photo.
  final String? inMethod;
  final String? outMethod;
  final double refreshments;
  final double dailyExpense;
  final double advance;

  factory AttendanceDay.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return AttendanceDay(
      id: d.id,
      employeeId: m['employeeId'] as String? ?? '',
      date: m['date'] as String? ?? '',
      inAt: (m['inAt'] as Timestamp?)?.toDate(),
      outAt: (m['outAt'] as Timestamp?)?.toDate(),
      employeeName: m['employeeName'] as String? ?? '',
      siteId: m['siteId'] as String? ?? '',
      siteName: m['siteName'] as String? ?? '',
      inByName: m['inByName'] as String? ?? '',
      outByName: m['outByName'] as String? ?? '',
      inMethod: m['inMethod'] as String?,
      outMethod: m['outMethod'] as String?,
      refreshments: (m['refreshments'] as num?)?.toDouble() ?? 0,
      dailyExpense: (m['dailyExpense'] as num?)?.toDouble() ?? 0,
      advance: (m['advance'] as num?)?.toDouble() ?? 0,
    );
  }
}

enum AttendanceAction { markIn, markOut, complete }

AttendanceAction nextAction(AttendanceDay? day) {
  if (day?.inAt == null) return AttendanceAction.markIn;
  if (day!.outAt == null) return AttendanceAction.markOut;
  return AttendanceAction.complete;
}

/// A worker added to a site's list.
class SiteWorker {
  const SiteWorker({
    required this.siteId,
    required this.employeeId,
    this.addedAt,
  });

  final String siteId;
  final String employeeId;
  final DateTime? addedAt;

  factory SiteWorker.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return SiteWorker(
      siteId: m['siteId'] as String? ?? '',
      employeeId: m['employeeId'] as String? ?? '',
      addedAt: (m['addedAt'] as Timestamp?)?.toDate(),
    );
  }
}
