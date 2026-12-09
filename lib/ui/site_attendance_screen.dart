import 'package:flutter/material.dart';

import '../models.dart';
import '../repository.dart';
import 'common.dart';
import 'download_attendance_screen.dart';
import 'mark_attendance_screen.dart';

/// A site's attendance for today. Supervisors add workers to the site and
/// open one to mark; managers only view today's marks.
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
  late final Stream<List<Employee>> _employees;
  late final Stream<List<SiteWorker>> _siteWorkers;
  final _search = TextEditingController();

  /// The worker picked from the search results, until added.
  Employee? _picked;

  @override
  void initState() {
    super.initState();
    if (!widget.user.isManager) {
      _employees = Repository.instance.watchAllEmployees();
      _siteWorkers = Repository.instance.watchSiteWorkers(widget.site.id);
    }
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
    _search.dispose();
    super.dispose();
  }

  void _addPicked() {
    final employee = _picked;
    if (employee == null) return;
    // Not awaited: offline-first, errors surface as a snack.
    Repository.instance
        .addWorkerToSite(by: widget.user, site: widget.site, employee: employee)
        .catchError((Object e) {
          if (mounted) showSnack(context, 'Could not add worker: $e');
        });
    setState(() {
      _picked = null;
      _search.clear();
    });
  }

  Future<void> _openWorker(Employee employee) async {
    // TODO(task 3): MarkAttendanceScreen takes the photo itself.
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MarkAttendanceScreen(
          user: widget.user,
          site: widget.site,
          employee: employee,
          method: MarkMethod.photo,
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
            if (!widget.user.isManager) Expanded(child: _supervisorView()),
            if (widget.user.isManager) ...[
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
          ],
        ),
      ),
    );
  }

  /// Search to add workers, then the site's workers with today's status.
  Widget _supervisorView() => StreamBuilder<List<Employee>>(
    stream: _employees,
    builder: (context, employeesSnap) => StreamBuilder<List<SiteWorker>>(
      stream: _siteWorkers,
      builder: (context, workersSnap) {
        if (employeesSnap.hasError || workersSnap.hasError) {
          return const EmptyState(
            icon: Icons.error_outline,
            message: 'Could not load workers',
          );
        }
        if (!employeesSnap.hasData || !workersSnap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final onSite = {for (final w in workersSnap.data!) w.employeeId};
        // Employees arrive sorted by name; ids with no employee are skipped.
        final workers = [
          for (final e in employeesSnap.data!)
            if (onSite.contains(e.id)) e,
        ];
        final results = _picked == null
            ? _matches(employeesSnap.data!, onSite)
            : const <Employee>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(
                  hintText: 'Search name or code',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
                onChanged: (text) => setState(() {
                  if (_picked != null && text != _picked!.name) _picked = null;
                }),
              ),
            ),
            if (results.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final e in results)
                      ListTile(
                        leading: const Icon(Icons.person_add_alt),
                        title: Text(_label(e)),
                        onTap: () => setState(() {
                          _picked = e;
                          _search.text = e.name;
                        }),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.group_add),
                label: const Text('Add to site'),
                onPressed: _picked == null ? null : _addPicked,
              ),
            ),
            Expanded(child: _workerList(workers)),
          ],
        );
      },
    ),
  );

  /// Registered workers not on the site whose name or code contains the
  /// search text.
  List<Employee> _matches(List<Employee> all, Set<String> onSite) {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return const [];
    final code = normalizeCode(query);
    return [
      for (final e in all)
        if (!onSite.contains(e.id) &&
            (e.name.toLowerCase().contains(query) ||
                (code.isNotEmpty && e.employeeCode.contains(code))))
          e,
    ];
  }

  static String _label(Employee e) =>
      e.employeeCode.isEmpty ? e.name : '${e.name} · ${e.employeeCode}';

  Widget _workerList(List<Employee> workers) =>
      StreamBuilder<Map<String, AttendanceDay>>(
        stream: _days,
        builder: (context, snap) {
          if (workers.isEmpty) {
            return const EmptyState(
              icon: Icons.groups_outlined,
              message: 'No workers added to this site',
            );
          }
          final days = snap.data ?? const <String, AttendanceDay>{};
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: workers.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final e = workers[i];
              return Card(
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ListTile(
                  title: Text('${_label(e)} · ${todayStatus(days[e.id])}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openWorker(e),
                ),
              );
            },
          );
        },
      );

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
