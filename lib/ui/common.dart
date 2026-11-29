import 'package:flutter/material.dart';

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

/// One row of a day's attendance: who/when, check-in, check-out, total.
class AttendanceTile extends StatelessWidget {
  const AttendanceTile({
    super.key,
    required this.title,
    required this.checkIn,
    required this.checkOut,
    required this.worked,
  });

  final String title;
  final DateTime? checkIn;
  final DateTime? checkOut;
  final Duration? worked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final working = checkIn != null && checkOut == null;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: CircleAvatar(
          backgroundColor: working
              ? Colors.green.shade100
              : scheme.primaryContainer,
          child: Icon(
            working ? Icons.work_history_rounded : Icons.check_rounded,
            color: working ? Colors.green.shade800 : scheme.primary,
          ),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          'In ${formatTime(checkIn)}  ·  Out ${formatTime(checkOut)}',
        ),
        trailing: Text(
          working ? 'Working' : formatDuration(worked),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: working ? Colors.green.shade800 : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
