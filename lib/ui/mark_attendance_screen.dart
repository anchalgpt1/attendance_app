import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../photo.dart';
import '../repository.dart';
import 'common.dart';

/// A successful face match, valid only for the [action] it was taken for.
class _Match {
  const _Match({required this.action, required this.score, required this.at});
  final AttendanceAction action;
  final double score;

  /// Device time when the photo matched; also used for [matchLifetime].
  final DateTime at;
}

/// How long a face match may be used before a new photo is needed.
const Duration matchLifetime = Duration(minutes: 2);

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
  String? _error;
  bool _analysing = false;

  AttendanceAction get _action => nextAction(_day);

  late String _dayKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _registered = Repository.instance
        .getEmployeePhoto(widget.employee.id)
        .catchError((Object _) => null);
    _dayKey = dateKey(DateTime.now());
    _subscribe();
  }

  void _subscribe() {
    _sub?.cancel();
    _sub = Repository.instance
        .watchAttendance(widget.employee.id, _dayKey)
        .listen(
          (day) {
            if (!mounted) return;
            setState(() {
              _day = day;
              _loaded = true;
              _loadFailed = false;
              if (_match != null && _match!.action != _action) {
                _match = null;
              }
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
    super.dispose();
  }

  Future<void> _takePhoto() async {
    final action = _action;
    if (action == AttendanceAction.complete || _analysing) return;
    _Match? match;
    String? error;
    setState(() {
      _analysing = true;
      _error = null;
      _match = null;
    });
    try {
      final raw = await Camera.instance.takePhoto();
      if (raw == null) {
        if (mounted) setState(() => _analysing = false);
        return;
      }
      if (!mounted) return;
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
            case Matched(score: final score):
              _logScore(score);
              match = _Match(action: action, score: score, at: widget.now());
            case NotMatched(score: final score):
              _logScore(score);
              error = 'User photo does not match';
              _recordMismatch(action, score, prepared);
            case IncompatibleModel():
              error = "This worker's photo needs to be registered again";
          }
      }
    } catch (_) {
      error = 'Could not read photo, please retake';
    }
    if (!mounted) return;
    setState(() {
      _analysing = false;
      // The streamed action may have changed while analysing.
      _match = (match != null && match.action == _action) ? match : null;
      _error = error;
    });
  }

  void _logScore(double score) {
    if (kDebugMode) {
      debugPrint(
        'face score ${score.toStringAsFixed(3)} (threshold $matchThreshold)',
      );
    }
  }

  void _recordMismatch(AttendanceAction action, double score, Uint8List photo) {
    Repository.instance
        .recordMismatch(
          action: action,
          by: widget.user,
          site: widget.site,
          employee: widget.employee,
          at: DateTime.now(),
          score: score,
          threshold: matchThreshold,
          photo: photo,
        )
        .catchError((Object e) {
          if (mounted) showSnack(context, 'Could not save: $e');
        });
  }

  void _commit() {
    final match = _match;
    if (match == null || match.action != _action || _loadFailed) return;
    if (widget.now().difference(match.at) > matchLifetime) {
      setState(() => _match = null);
      showSnack(context, 'Photo expired, please take a new photo');
      return;
    }
    // Consume the match before writing so a second tap finds nothing.
    if (dateKey(DateTime.now()) != _dayKey) {
      // Midnight passed since this screen opened: the match is for old day.
      setState(() {
        _match = null;
        _day = null;
        _dayKey = dateKey(DateTime.now());
      });
      _subscribe();
      showSnack(context, 'New day started, please take a new photo');
      return;
    }
    setState(() => _match = null);
    final repo = Repository.instance;
    final Future<void> write;
    final now = DateTime.now();
    if (match.action == AttendanceAction.markIn) {
      write = repo.markIn(
        by: widget.user,
        site: widget.site,
        employee: widget.employee,
        at: now,
        method: MarkMethod.photo,
        score: match.score,
      );
    } else {
      write = repo.markOut(
        by: widget.user,
        site: widget.site,
        employee: widget.employee,
        at: now,
        method: MarkMethod.photo,
        score: match.score,
        amounts: const Amounts(),
      );
    }
    write.catchError((Object e) {
      if (mounted) showSnack(context, 'Could not save: $e');
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final action = _action;
    final match = _match;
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
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: FutureBuilder<Uint8List?>(
                        future: _registered,
                        builder: (context, snap) {
                          final bytes = snap.data;
                          if (bytes == null) {
                            return Container(
                              height: 200,
                              width: 200,
                              color: scheme.surfaceContainerHighest,
                              child: Icon(
                                Icons.person,
                                size: 64,
                                color: scheme.onSurfaceVariant,
                              ),
                            );
                          }
                          return Image.memory(
                            bytes,
                            height: 200,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox(
                              height: 200,
                              width: 200,
                              child: Icon(Icons.person, size: 64),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Today · ${formatDate(parseDateKey(_dayKey))}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'In: ${formatTime(_day?.inAt)}    '
                    'Out: ${formatTime(_day?.outAt)}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  if (action == AttendanceAction.complete)
                    const Text(
                      'Attendance complete for today',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    )
                  else ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      onPressed: _analysing ? null : _takePhoto,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: Text(
                        (match == null && _error == null)
                            ? 'Take photo'
                            : 'Retake photo',
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Please click user photo to mark their attendance',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),
                    if (_analysing)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                    if (match != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          children: [
                            const Text(
                              'Photo matched',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              '${formatDate(match.at)}  '
                              '${formatTime(match.at)}',
                            ),
                          ],
                        ),
                      ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      onPressed: match != null ? _commit : null,
                      child: Text(
                        action == AttendanceAction.markIn
                            ? 'Mark in'
                            : 'Mark out',
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
