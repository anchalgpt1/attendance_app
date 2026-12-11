import 'package:flutter/material.dart';

import '../models.dart';

/// Width at which layouts switch from phone to tablet arrangement.
const tabletBreakpoint = 600.0;

bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= tabletBreakpoint;

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String formatDate(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} ${d.year}';

/// `01 Nov 2026`.
String formatDayMonthYear(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';

String formatTime(DateTime? d) {
  if (d == null) return '—';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  final ampm = d.hour < 12 ? 'AM' : 'PM';
  return '$h:$m $ampm';
}

String formatDuration(Duration? d) {
  if (d == null) return '—';
  return '${d.inHours}h ${(d.inMinutes % 60).toString().padLeft(2, '0')}m';
}

/// Centers content and caps its width on tablets.
class MaxWidth extends StatelessWidget {
  const MaxWidth({super.key, this.width = 720, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: child,
    ),
  );
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Centered icon + message used for empty lists and errors.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: color),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// `Not marked` / `In 9:42 AM` / `In 9:42 AM · Out 6:05 PM`.
String todayStatus(AttendanceDay? day) {
  if (day?.inAt == null) return 'Not marked';
  final inPart = 'In ${formatTime(day!.inAt)}';
  return day.outAt == null ? inPart : '$inPart · Out ${formatTime(day.outAt)}';
}

/// Whether [e]'s name contains [query] (any case) or their code contains the
/// normalised [query]. A blank query matches nobody.
bool matchesWorkerSearch(Employee e, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return false;
  final code = normalizeCode(q);
  return e.name.toLowerCase().contains(q) ||
      (code.isNotEmpty && e.employeeCode.contains(code));
}

/// `Name · CODE`, or just the name for legacy workers without a code.
String workerLabel(Employee e) =>
    e.employeeCode.isEmpty ? e.name : '${e.name} · ${e.employeeCode}';
