import 'dart:async';

import 'package:flutter/material.dart';

import '../models.dart';
import '../repository.dart';
import 'common.dart';

/// Employee home: today's check-in / check-out card and past days.
class MyAttendanceScreen extends StatelessWidget {
  const MyAttendanceScreen({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Hi, ${user.name}')),
      body: StreamBuilder<List<AttendanceRecord>>(
        stream: Repository.instance.watchMyRecords(user.uid),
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
          final today = dateKey(DateTime.now());
          final records = snap.data!;
          final todayRecord = records.where((r) => r.date == today).firstOrNull;
          final past = records.where((r) => r.date != today).toList();

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              MaxWidth(
                child: TodayCard(user: user, record: todayRecord),
              ),
              const SizedBox(height: 24),
              MaxWidth(
                child: Text(
                  'History',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 8),
              if (past.isEmpty)
                const EmptyState(
                  icon: Icons.history,
                  message: 'No past attendance yet.',
                )
              else
                for (final r in past)
                  MaxWidth(
                    child: AttendanceTile(
                      title: formatDate(parseDateKey(r.date)),
                      checkIn: r.checkIn,
                      checkOut: r.checkOut,
                      worked: r.worked,
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

/// Big card with today's date, a live clock and the check-in / out button.
class TodayCard extends StatefulWidget {
  const TodayCard({super.key, required this.user, required this.record});

  final AppUser user;
  final AttendanceRecord? record;

  @override
  State<TodayCard> createState() => _TodayCardState();
}

class _TodayCardState extends State<TodayCard> {
  late final Timer _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => setState(() => _now = DateTime.now()),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    // Not awaited: Firestore applies it locally at once and syncs later.
    action().catchError((Object e) {
      if (mounted) showSnack(context, 'Could not save: $e');
    });
    showSnack(context, done);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = widget.record;
    final checkedIn = r?.checkIn != null;
    final checkedOut = r?.checkOut != null;

    final Widget action;
    if (!checkedIn) {
      action = FilledButton.icon(
        icon: const Icon(Icons.login_rounded),
        label: const Text('Check in'),
        onPressed: () =>
            _run(() => Repository.instance.checkIn(widget.user), 'Checked in'),
      );
    } else if (!checkedOut) {
      action = FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: Colors.deepOrange),
        icon: const Icon(Icons.logout_rounded),
        label: const Text('Check out'),
        onPressed: () =>
            _run(() => Repository.instance.checkOut(r!), 'Checked out'),
      );
    } else {
      action = FilledButton.icon(
        icon: const Icon(Icons.check_circle_rounded),
        label: Text('Done for today · ${formatDuration(r!.worked)}'),
        onPressed: null,
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary,
            Color.lerp(scheme.primary, Colors.black, 0.35)!,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            formatDate(_now),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            formatTime(_now),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _Stat(label: 'Check in', value: formatTime(r?.checkIn)),
              _Stat(label: 'Check out', value: formatTime(r?.checkOut)),
            ],
          ),
          const SizedBox(height: 20),
          Theme(
            data: Theme.of(context).copyWith(
              filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: scheme.primary,
                  disabledBackgroundColor: Colors.white.withValues(alpha: 0.85),
                  disabledForegroundColor: Colors.green.shade800,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            child: action,
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.75),
            fontSize: 13,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}
