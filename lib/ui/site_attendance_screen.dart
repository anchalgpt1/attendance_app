import 'package:flutter/material.dart';

import '../models.dart';
import '../repository.dart';
import 'common.dart';
import 'download_attendance_screen.dart';
import 'identify_worker_screen.dart';

/// A site's attendance for today. Supervisors add marks from here; managers
/// only view.
class SiteAttendanceScreen extends StatefulWidget {
  const SiteAttendanceScreen({
    super.key,
    required this.user,
    required this.site,
    this.now = DateTime.now,
  });

  final AppUser user;
  final Site site;

  /// Clock for "today" and photo-match expiry; tests inject a fake one.
  final DateTime Function() now;

  /// Name of this screen's route, so a finished mark can pop back to it.
  static const routeName = 'siteAttendance';

  static Route<void> route({required AppUser user, required Site site}) =>
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: routeName),
        builder: (_) => SiteAttendanceScreen(user: user, site: site),
      );

  /// Pops back to the site screen (or the first route if it is not on the
  /// stack).
  static void popTo(BuildContext context) =>
      Navigator.of(context)
          .popUntil((r) => r.settings.name == routeName || r.isFirst);

  @override
  State<SiteAttendanceScreen> createState() => _SiteAttendanceScreenState();
}

class _SiteAttendanceScreenState extends State<SiteAttendanceScreen>
    with WidgetsBindingObserver {
  late String _dayKey;
  late Stream<Map<String, AttendanceDay>> _days;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watchToday();
  }

  void _watchToday() {
    _dayKey = dateKey(widget.now());
    _days = Repository.instance.watchSiteDay(widget.site.id, _dayKey);
  }

  /// Switches to the new day's list if midnight passed.
  void _refreshDay() {
    if (!mounted || dateKey(widget.now()) == _dayKey) return;
    setState(_watchToday);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _addAttendance() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => IdentifyWorkerScreen(
          user: widget.user,
          site: widget.site,
          now: widget.now,
        ),
      ),
    );
    _refreshDay();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.site.name)),
      body: MaxWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.user.isManager)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  icon: const Icon(Icons.how_to_reg),
                  label: const Text('Add user attendance'),
                  onPressed: _addAttendance,
                ),
              ),
            if (widget.user.isManager)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: const Icon(Icons.download),
                  label: const Text('Download previous days'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          DownloadAttendanceScreen(site: widget.site),
                    ),
                  ),
                ),
              ),
            Expanded(child: _list()),
          ],
        ),
      ),
    );
  }

  Widget _list() => StreamBuilder<Map<String, AttendanceDay>>(
    stream: _days,
    builder: (context, snap) {
      if (snap.hasError) {
        return const EmptyState(
          icon: Icons.error_outline,
          message: 'Could not load attendance',
        );
      }
      if (!snap.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final days = snap.data!.values.toList()
        ..sort(
          (a, b) => a.employeeName.toLowerCase().compareTo(
            b.employeeName.toLowerCase(),
          ),
        );
      if (days.isEmpty) {
        return const EmptyState(
          icon: Icons.groups_outlined,
          message: 'No attendance marked today',
        );
      }
      return ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: days.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final d = days[i];
          return Card(
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: ListTile(
              title: Text('${d.employeeName} · ${todayStatus(d)}'),
            ),
          );
        },
      );
    },
  );
}
