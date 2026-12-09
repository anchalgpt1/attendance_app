import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../photo.dart';
import '../repository.dart';
import 'common.dart';
import 'site_attendance_screen.dart';

/// A photo that matched this worker, valid only for the [action] it was
/// taken for.
class _Match {
  const _Match({required this.action, required this.score, required this.at});
  final AttendanceAction action;
  final double score;

  /// Clock time when the photo matched; used for [matchLifetime].
  final DateTime at;
}

/// Shown when the registered photo cannot be loaded, e.g. offline.
const photoUnavailableNotice =
    'Registered photo not available offline — '
    'confirm name and code with the worker';

/// How long a face match may be used before a new photo is needed.
const Duration matchLifetime = Duration(minutes: 2);

/// Marks one worker in or out: by a photo compared with their registered
/// photo, or, when the photo does not match, by typing their code.
///
/// After marking, pops back to the site screen. Pops nothing when a new day
/// started.
class MarkAttendanceScreen extends StatefulWidget {
  const MarkAttendanceScreen({
    super.key,
    required this.user,
    required this.site,
    required this.employee,
    this.now = DateTime.now,
  });

  final AppUser user;
  final Site site;
  final Employee employee;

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

  _Match? _match;
  bool _analysing = false;
  bool _photoTaken = false;
  String? _photoError;

  /// Set after a photo did not match, cannot be compared or could not be
  /// read.
  bool _codeOffered = false;
  bool _codeEntry = false;
  final _code = TextEditingController();

  /// Set once the screen has written or is leaving, so a second tap does
  /// nothing.
  bool _done = false;

  late final String _dayKey;

  // Amounts are required; they start at 0 so an untouched box saves 0.
  final _refreshments = TextEditingController(text: '0');
  final _dailyExpense = TextEditingController(text: '0');
  final _advance = TextEditingController(text: '0');
  final _amountErrors = <TextEditingController>{};

  AttendanceAction get _action => nextAction(_day);

  bool get _codeMatches {
    final code = widget.employee.employeeCode;
    return code.isNotEmpty && normalizeCode(_code.text) == code;
  }

  bool get _canMark =>
      _match?.action == _action || (_codeEntry && _codeMatches);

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
              if (_match != null && _match!.action != _action) _match = null;
            });
          },
          onError: (Object e) {
            if (!mounted) return;
            // Without the day we cannot tell in from out: no marking.
            setState(() {
              _loaded = true;
              _loadFailed = true;
              _match = null;
            });
            showSnack(context, 'Could not load attendance: $e');
          },
        );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A match must not survive the phone being put away.
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden) &&
        _match != null) {
      setState(() => _match = null);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _code.dispose();
    _refreshments.dispose();
    _dailyExpense.dispose();
    _advance.dispose();
    super.dispose();
  }

  Future<void> _takePhoto() async {
    final action = _action;
    if (action == AttendanceAction.complete || _analysing) return;
    // Busy before the camera opens so a second tap cannot open it again.
    setState(() {
      _analysing = true;
      _photoError = null;
      _match = null;
    });
    _Match? match;
    String? error;
    var offerCode = false;
    try {
      final raw = await Camera.instance.takePhoto();
      if (!mounted) return;
      if (raw == null) {
        setState(() => _analysing = false);
        return;
      }
      final prepared = await preparePhoto(raw);
      final result = await FaceMatcher.instance.analyze(prepared);
      switch (result) {
        case NoFace():
          error = 'No face found';
        case MultipleFaces():
          error = 'More than one face';
        case FaceFound(embedding: final probe):
          final outcome = compareFaces(
            employee: widget.employee,
            probe: probe,
            modelId: FaceMatcher.instance.modelId,
          );
          switch (outcome) {
            case Matched(:final score):
              _logScore(score);
              match = _Match(action: action, score: score, at: widget.now());
            case NotMatched(:final score):
              _logScore(score);
              error = 'Photo does not match';
              offerCode = true;
              _recordMismatch(action, score, prepared);
            case IncompatibleModel():
              error = "This worker's photo needs to be registered again";
              offerCode = true;
          }
      }
    } catch (_) {
      error = 'Could not read photo, please retake';
      // A broken camera or model must not block marking; the code is still
      // this worker's own.
      offerCode = true;
    }
    if (!mounted) return;
    setState(() {
      _analysing = false;
      _photoTaken = true;
      // The streamed action may have changed while analysing.
      _match = match?.action == _action ? match : null;
      _photoError = error;
      if (offerCode) _codeOffered = true;
    });
  }

  void _recordMismatch(AttendanceAction action, double score, Uint8List photo) {
    _catchWriteError(
      Repository.instance.recordMismatch(
        action: action,
        by: widget.user,
        site: widget.site,
        employee: widget.employee,
        at: DateTime.now(),
        score: score,
        photo: photo,
      ),
    );
  }

  /// Shows [message] and returns to the site screen.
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
    var match = _match;
    if (match != null && match.action != action) match = null;
    if (match != null && widget.now().difference(match.at) > matchLifetime) {
      setState(() => _match = null);
      showSnack(context, 'Photo expired, please take a new photo');
      return;
    }
    if (match == null && !(_codeEntry && _codeMatches)) return;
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
    final method = match != null ? MarkMethod.photo : MarkMethod.code;
    final score = match?.score;
    final repo = Repository.instance;
    final now = DateTime.now();
    final write = amounts == null
        ? repo.markIn(
            by: widget.user,
            site: widget.site,
            employee: widget.employee,
            at: now,
            method: method,
            score: score,
          )
        : repo.markOut(
            by: widget.user,
            site: widget.site,
            employee: widget.employee,
            at: now,
            method: method,
            score: score,
            amounts: amounts,
          );
    _catchWriteError(write);
    SiteAttendanceScreen.popTo(context);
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
    if (kDebugMode) {
      debugPrint(
        'face score ${score.toStringAsFixed(3)} (threshold $matchThreshold)',
      );
    }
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
                  else
                    ..._marking(action, scheme),
                ],
              ),
            ),
    );
  }

  List<Widget> _marking(AttendanceAction action, ColorScheme scheme) {
    const big = Size.fromHeight(50);
    final code = normalizeCode(_code.text);
    return [
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: big),
        onPressed: _analysing ? null : _takePhoto,
        icon: const Icon(Icons.photo_camera_outlined),
        label: Text(_photoTaken ? 'Retake photo' : 'Take photo'),
      ),
      if (_analysing)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (_photoError != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            _photoError!,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.error),
          ),
        ),
      if (_match != null)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            'Photo matched',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      if (_codeOffered && !_codeEntry)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: big),
            onPressed: () => setState(() => _codeEntry = true),
            icon: const Icon(Icons.pin_outlined),
            label: const Text('Mark by code'),
          ),
        ),
      if (_codeEntry)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            controller: _code,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: 'CC employee code',
              errorText: code.isNotEmpty && !_codeMatches
                  ? 'Code does not match this worker'
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
      const SizedBox(height: 16),
      if (action == AttendanceAction.markOut) ...[
        _amount(_refreshments, 'Refreshments'),
        _amount(_dailyExpense, 'Daily expense'),
        _amount(_advance, 'Advance'),
      ],
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: big),
        onPressed: _canMark ? _commit : null,
        child: Text(action == AttendanceAction.markIn ? 'Mark In' : 'Mark Out'),
      ),
    ];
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
        errorText: !_amountErrors.contains(c)
            ? null
            : c.text.trim().isEmpty
            ? 'Enter an amount'
            : 'Enter a valid amount',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      // Select the 0 on tap so typing replaces it.
      onTap: () => c.selection = TextSelection(
        baseOffset: 0,
        extentOffset: c.text.length,
      ),
      onChanged: (_) {
        if (_amountErrors.remove(c)) setState(() {});
      },
    ),
  );
}
