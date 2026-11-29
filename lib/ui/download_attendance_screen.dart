import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../report/attendance_report.dart';
import '../report/date_ranges.dart';
import '../report/excel_saver.dart';
import '../repository.dart';
import 'common.dart';

enum _Action { save, share }

const _presetLabels = {
  RangePreset.yesterday: 'Yesterday',
  RangePreset.last7Days: 'Last 7 days',
  RangePreset.thisMonth: 'This month',
  RangePreset.lastMonth: 'Last month',
};

/// Downloads attendance for a whole site (or one worker) as an Excel file.
class DownloadAttendanceScreen extends StatefulWidget {
  const DownloadAttendanceScreen({
    super.key,
    required this.site,
    this.employee,
    this.now = DateTime.now,
  });

  final Site site;
  final Employee? employee;
  final DateTime Function() now;

  @override
  State<DownloadAttendanceScreen> createState() =>
      _DownloadAttendanceScreenState();
}

class _DownloadAttendanceScreenState extends State<DownloadAttendanceScreen> {
  final _buttonKey = GlobalKey();
  late DateTime _today;
  late DateTime _earliest;
  late DateTime _latest;
  late DateTime _from;
  late DateTime _to;
  RangePreset? _preset = RangePreset.yesterday;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final n = widget.now();
    _today = DateTime(n.year, n.month, n.day);
    _earliest = earliestSelectable(_today);
    _latest = latestSelectable(_today);
    final r = presetRange(RangePreset.yesterday, _today)!;
    _from = r.from;
    _to = r.to;
  }

  void _applyPreset(RangePreset p) {
    final r = presetRange(p, _today);
    if (r == null) return;
    setState(() {
      _preset = p;
      _from = r.from;
      _to = r.to;
    });
  }

  Future<void> _pick({required bool isFrom}) async {
    final picked = await showDatePicker(
      context: context,
      firstDate: _earliest,
      lastDate: _latest,
      initialDate: isFrom ? _from : _to,
    );
    if (picked == null || !mounted) return;
    final d = DateTime(picked.year, picked.month, picked.day);
    setState(() {
      _preset = null;
      if (isFrom) {
        _from = d;
        if (_to.isBefore(d)) _to = d;
      } else {
        _to = d;
        if (_from.isAfter(d)) _from = d;
      }
    });
  }

  Future<_Action?> _chooseAction() => showModalBottomSheet<_Action>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.download),
          title: const Text('Save to Downloads'),
          subtitle: const Text('Keep the Excel file on this phone'),
          onTap: () => Navigator.pop(context, _Action.save),
        ),
        ListTile(
          leading: const Icon(Icons.share),
          title: const Text('Share'),
          subtitle: const Text('Send via WhatsApp, email, Drive…'),
          onTap: () => Navigator.pop(context, _Action.share),
        ),
        const SizedBox(height: 8),
      ],
    ),
  );

  Rect? _origin() {
    final box = _buttonKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _download() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    void snack(String m) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));

    final saver = ExcelSaver.instance;
    final repo = Repository.instance;
    final site = widget.site;
    final employee = widget.employee;
    final from = _from;
    final to = _to;

    try {
      var action = _Action.share;
      if (saver.canSaveToDownloads) {
        final picked = await _chooseAction();
        if (picked == null) return;
        action = picked;
        if (!mounted) return;
      }
      final origin = _origin();

      final List<Employee> employees;
      final List<AttendanceDay> records;
      try {
        final fromKey = dateKey(from);
        final toKey = dateKey(to);
        if (employee == null) {
          employees = await repo.fetchEmployeesForReport(site.id);
          records = await repo.fetchSiteAttendance(site.id, fromKey, toKey);
        } else {
          employees = [employee];
          records = await repo.fetchEmployeeAttendance(
            employee.id,
            fromKey,
            toKey,
          );
        }
      } catch (e) {
        debugPrint('Attendance fetch failed: $e');
        if (e is FirebaseException && e.code != 'unavailable') {
          snack('Could not download attendance: ${e.code}');
        } else {
          snack('Connect to the internet to download attendance');
        }
        return;
      }
      if (!mounted) return;

      final Uint8List bytes;
      final String name;
      try {
        final rows = buildAttendanceRows(
          employees: employees,
          records: records,
          from: from,
          to: to,
        );
        if (rows.isEmpty) {
          snack('No attendance to download for this range');
          return;
        }
        bytes = buildAttendanceXlsx(rows);
        name = attendanceFileName(
          siteName: site.name,
          employeeName: employee?.name,
          from: from,
          to: to,
        );
      } catch (e) {
        snack('Could not download attendance: $e');
        return;
      }
      try {
        if (action == _Action.save) {
          final saved = await saver.saveToDownloads(name, bytes);
          snack('Saved to Downloads: $saved');
        } else {
          await saver.share(name, bytes, origin: origin);
        }
      } catch (e) {
        snack('Could not download attendance: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtitle =
        '${widget.site.name} · ${widget.employee?.name ?? 'All workers'}';
    return Scaffold(
      appBar: AppBar(title: const Text('Download attendance')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: MaxWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in RangePreset.values)
                      ChoiceChip(
                        label: Text(_presetLabels[p]!),
                        selected: _preset == p,
                        onSelected: presetRange(p, _today) == null || _busy
                            ? null
                            : (_) => _applyPreset(p),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                _DateRow(
                  label: 'From',
                  date: _from,
                  onTap: _busy ? null : () => _pick(isFrom: true),
                ),
                _DateRow(
                  label: 'To',
                  date: _to,
                  onTap: _busy ? null : () => _pick(isFrom: false),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  key: _buttonKey,
                  onPressed: _busy ? null : _download,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download),
                  label: const Text('Download Excel'),
                ),
                const SizedBox(height: 8),
                Text(
                  "Attendance marked offline appears after the supervisor's phone is back online.",
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DateRow extends StatelessWidget {
  const _DateRow({required this.label, required this.date, this.onTap});

  final String label;
  final DateTime date;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.calendar_today_outlined),
    title: Text(label),
    trailing: Text(
      formatDayMonthYear(date),
      style: Theme.of(context).textTheme.titleMedium,
    ),
    onTap: onTap,
  );
}
