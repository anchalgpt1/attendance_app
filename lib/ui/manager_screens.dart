import 'package:flutter/material.dart';

import '../models.dart';
import '../repository.dart';
import 'common.dart';

/// Manager home: everyone's attendance for a chosen day.
class TeamAttendanceScreen extends StatefulWidget {
  const TeamAttendanceScreen({super.key, required this.manager});

  final AppUser manager;

  @override
  State<TeamAttendanceScreen> createState() => _TeamAttendanceScreenState();
}

class _TeamAttendanceScreenState extends State<TeamAttendanceScreen> {
  DateTime _day = DateTime.now();

  bool get _isToday => dateKey(_day) == dateKey(DateTime.now());

  void _shift(int days) =>
      setState(() => _day = DateTime(_day.year, _day.month, _day.day + days));

  Future<void> _pick() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _day = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Team Attendance')),
      body: Column(
        children: [
          MaxWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Previous day',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => _shift(-1),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      icon: const Icon(Icons.calendar_today_rounded, size: 18),
                      label: Text(
                        _isToday ? 'Today' : formatDate(_day),
                        style: const TextStyle(fontSize: 16),
                      ),
                      onPressed: _pick,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next day',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _isToday ? null : () => _shift(1),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<AttendanceRecord>>(
              stream: Repository.instance.watchDay(dateKey(_day)),
              builder: (context, snap) {
                if (snap.hasError) {
                  return EmptyState(
                    icon: Icons.error_outline,
                    message: '${snap.error}',
                  );
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final records = snap.data!;
                if (records.isEmpty) {
                  return const EmptyState(
                    icon: Icons.event_busy,
                    message: 'Nobody has checked in on this day.',
                  );
                }
                final working = records.where((r) => r.isCheckedIn).length;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    MaxWidth(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '${records.length} present'
                          '${working > 0 ? ' · $working still working' : ''}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ),
                    for (final r in records)
                      MaxWidth(
                        child: AttendanceTile(
                          title: r.name,
                          checkIn: r.checkIn,
                          checkOut: r.checkOut,
                          worked: r.worked,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
