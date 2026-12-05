import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../repository.dart';
import 'common.dart';
import 'site_attendance_screen.dart';

/// The photo that identified the worker; it is also the match for marking.
class PhotoMatch {
  const PhotoMatch({
    required this.score,
    required this.at,
    required this.photo,
  });

  final double score;

  /// Clock time when the photo matched; used for [matchLifetime].
  final DateTime at;

  /// The prepared identifying photo, kept for the mismatch audit.
  final Uint8List photo;
}

/// Shown when the registered photo cannot be loaded, e.g. offline.
const photoUnavailableNotice =
    'Registered photo not available offline — '
    'confirm name and code with the worker';

/// How long a face match may be used before a new photo is needed.
const Duration matchLifetime = Duration(minutes: 2);

/// Confirms the identified worker and marks them in or out.
///
/// After marking, pops back to the site screen. Pops `true` when the
/// supervisor taps "Not the correct user"; pops nothing when the photo match
/// expired or a new day started.
class MarkAttendanceScreen extends StatefulWidget {
  const MarkAttendanceScreen({
    super.key,
    required this.user,
    required this.site,
    required this.employee,
    required this.method,
    this.match,
    this.now = DateTime.now,
  });

  final AppUser user;
  final Site site;
  final Employee employee;
  final MarkMethod method;

  /// Set when [method] is [MarkMethod.photo].
  final PhotoMatch? match;

  /// Clock used for match expiry; tests inject a fake one.
  final DateTime Function() now;

  @override
  State<MarkAttendanceScreen> createState() => _MarkAttendanceScreenState();
}

class _MarkAttendanceScreenState extends State<MarkAttendanceScreen>
    with WidgetsBindingObserver {
  late final Future<Uint8List?> _registered;
  StreamSubscription<AttendanceDay?>? _sub;
  AttendanceDay? _day;
  bool _loaded = false;
  bool _loadFailed = false;
  late PhotoMatch? _match = widget.match;

  /// Set once the screen has written or is leaving, so a second tap does
  /// nothing.
  bool _done = false;

  late final String _dayKey;

  final _refreshments = TextEditingController();
  final _dailyExpense = TextEditingController();
  final _advance = TextEditingController();
  final _amountErrors = <TextEditingController>{};

  AttendanceAction get _action => nextAction(_day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _registered = Repository.instance
        .getEmployeePhoto(widget.employee.id)
        .catchError((Object _) => null);
    _dayKey = dateKey(DateTime.now());
    _sub = Repository.instance
        .watchAttendance(widget.employee.id, _dayKey)
        .listen(
          (day) {
            if (!mounted) return;
            setState(() {
              _day = day;
              _loaded = true;
              _loadFailed = false;
            });
          },
          onError: (Object e) {
            if (!mounted) return;
            // Without the day we cannot tell in from out: no marking.
            setState(() {
              _loaded = true;
              _loadFailed = true;
            });
            showSnack(context, 'Could not load attendance: $e');
          },
        );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A match must not survive the phone being put away.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _match = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _refreshments.dispose();
    _dailyExpense.dispose();
    _advance.dispose();
    super.dispose();
  }

  /// Shows [message] and returns to the identify screen.
  void _leave(String message) {
    _done = true;
    showSnack(context, message);
    Navigator.of(context).maybePop();
  }

  /// Null (with errors shown) if any box is invalid.
  Amounts? _readAmounts() {
    final values = {
      for (final c in [_refreshments, _dailyExpense, _advance])
        c: parseAmount(c.text),
    };
    final invalid = {
      for (final e in values.entries)
        if (e.value == null) e.key,
    };
    setState(() {
      _amountErrors
        ..clear()
        ..addAll(invalid);
    });
    if (invalid.isNotEmpty) return null;
    return Amounts(
      refreshments: values[_refreshments]!,
      dailyExpense: values[_dailyExpense]!,
      advance: values[_advance]!,
    );
  }

  void _commit() {
    final action = _action;
    if (_done || _loadFailed || action == AttendanceAction.complete) return;
    final match = _match;
    if (widget.method == MarkMethod.photo &&
        (match == null || widget.now().difference(match.at) > matchLifetime)) {
      _leave('Photo expired, please take a new photo');
      return;
    }
    if (dateKey(DateTime.now()) != _dayKey) {
      // Midnight passed since this screen opened: today's record is unknown.
      _leave('New day started');
      return;
    }
    Amounts? amounts;
    if (action == AttendanceAction.markOut) {
      amounts = _readAmounts();
      if (amounts == null) return;
    }
    _done = true;
    final score = widget.method == MarkMethod.photo ? match!.score : null;
    if (score != null) _logScore(score);
    final repo = Repository.instance;
    final now = DateTime.now();
    final write = amounts == null
        ? repo.markIn(
            by: widget.user,
            site: widget.site,
            employee: widget.employee,
            at: now,
            method: widget.method,
            score: score,
          )
        : repo.markOut(
            by: widget.user,
            site: widget.site,
            employee: widget.employee,
            at: now,
            method: widget.method,
            score: score,
            amounts: amounts,
          );
    _catchWriteError(write);
    SiteAttendanceScreen.popTo(context);
  }

  void _reject() {
    final match = widget.match;
    if (_done || match == null) return;
    _done = true;
    _catchWriteError(
      Repository.instance.recordIdentifyMismatch(
        by: widget.user,
        site: widget.site,
        reason: 'rejected',
        employee: widget.employee,
        score: match.score,
        photo: match.photo,
        at: DateTime.now(),
      ),
    );
    Navigator.of(context).pop(true);
  }

  /// Writes are not awaited; report a failure even after this screen closes.
  void _catchWriteError(Future<void> write) {
    final messenger = ScaffoldMessenger.of(context);
    write.catchError((Object e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Could not save: $e')));
    });
  }

  void _logScore(double score) {
    if (kDebugMode) debugPrint('face score ${score.toStringAsFixed(3)}');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final action = _action;
    final day = _day;
    final otherSite =
        day != null &&
        action != AttendanceAction.complete &&
        day.siteId.isNotEmpty &&
        day.siteId != widget.site.id;
    return Scaffold(
      appBar: AppBar(title: Text(widget.employee.name)),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _loadFailed
          ? const EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load attendance. Check your connection.',
            )
          : MaxWidth(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Center(child: _photo(scheme)),
                  const SizedBox(height: 12),
                  Text(
                    widget.employee.name,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (widget.employee.employeeCode.isNotEmpty)
                    Text(
                      widget.employee.employeeCode,
                      textAlign: TextAlign.center,
                    ),
                  const SizedBox(height: 16),
                  Text(
                    'Today · ${formatDate(parseDateKey(_dayKey))}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'In: ${formatTime(day?.inAt)}    '
                    'Out: ${formatTime(day?.outAt)}',
                    textAlign: TextAlign.center,
                  ),
                  if (otherSite)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Marked in at ${day.siteName}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  const SizedBox(height: 24),
                  if (action == AttendanceAction.complete)
                    const Text(
                      'Attendance complete for today',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    )
                  else ...[
                    if (action == AttendanceAction.markOut) ...[
                      _amount(_refreshments, 'Refreshments'),
                      _amount(_dailyExpense, 'Daily expense'),
                      _amount(_advance, 'Advance'),
                    ],
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      onPressed: _commit,
                      child: Text(
                        action == AttendanceAction.markIn
                            ? 'Mark In'
                            : 'Mark Out',
                      ),
                    ),
                  ],
                  if (widget.match != null) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      onPressed: _reject,
                      child: const Text('Not the correct user'),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  /// The registered photo. When it cannot be loaded (offline and not
  /// cached) a notice asks the supervisor to check name and code instead.
  Widget _photo(ColorScheme scheme) {
    final placeholder = Container(
      height: 200,
      width: 200,
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.person, size: 64, color: scheme.onSurfaceVariant),
    );
    final unavailable = Column(
      children: [
        ClipRRect(borderRadius: BorderRadius.circular(12), child: placeholder),
        const SizedBox(height: 8),
        Text(
          photoUnavailableNotice,
          textAlign: TextAlign.center,
          style: TextStyle(color: scheme.error),
        ),
      ],
    );
    return FutureBuilder<Uint8List?>(
      future: _registered,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: placeholder,
          );
        }
        final bytes = snap.data;
        if (bytes == null) return unavailable;
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            bytes,
            height: 200,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => unavailable,
          ),
        );
      },
    );
  }

  Widget _amount(TextEditingController c, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        errorText: _amountErrors.contains(c) ? 'Enter a valid amount' : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onChanged: (_) {
        if (_amountErrors.remove(c)) setState(() {});
      },
    ),
  );
}
