import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../photo.dart';
import '../repository.dart';
import 'common.dart';
import 'mark_attendance_screen.dart';
import 'register_user_screen.dart';
import 'site_attendance_screen.dart';

/// Finds the worker to mark: by a photo searched against every registered
/// worker, or by employee code.
class IdentifyWorkerScreen extends StatefulWidget {
  const IdentifyWorkerScreen({
    super.key,
    required this.user,
    required this.site,
    this.now = DateTime.now,
  });

  final AppUser user;
  final Site site;

  /// Clock for photo-match expiry; tests inject a fake one.
  final DateTime Function() now;

  @override
  State<IdentifyWorkerScreen> createState() => _IdentifyWorkerScreenState();
}

class _IdentifyWorkerScreenState extends State<IdentifyWorkerScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  bool _codeEntry = false;
  String? _photoError;

  /// Shown above code entry, e.g. after a photo matched nobody.
  String? _codeMessage;

  /// The code last searched for that matched nobody.
  String? _notFoundCode;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _openCodeEntry([String? message]) => setState(() {
    _codeEntry = true;
    _codeMessage = message;
    _notFoundCode = null;
    _photoError = null;
    _code.clear();
  });

  Future<void> _takePhoto() async {
    if (_busy) return;
    // Busy before the camera opens so a second tap cannot open it again.
    setState(() {
      _busy = true;
      _photoError = null;
    });
    String? error;
    Uint8List? photo;
    List<double>? probe;
    try {
      final raw = await Camera.instance.takePhoto();
      if (!mounted) return;
      if (raw == null) {
        setState(() => _busy = false);
        return;
      }
      final prepared = await preparePhoto(raw);
      final result = await FaceMatcher.instance.analyze(prepared);
      switch (result) {
        case NoFace():
          error = 'No face found';
        case MultipleFaces():
          error = 'More than one face';
        case FaceFound(embedding: final found):
          photo = prepared;
          probe = found;
      }
    } catch (_) {
      error = 'Could not read photo, please retake';
    }
    if (probe != null) {
      try {
        await _search(probe, photo!);
      } catch (e) {
        error = 'Could not load workers: $e';
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _photoError = error;
    });
  }

  Future<void> _search(List<double> probe, Uint8List photo) async {
    // Wait for a real employee list so a fast photo is never searched
    // against nothing.
    final employees = await Repository.instance.watchAllEmployees().first;
    final found = searchFaces(
      employees: employees,
      probe: probe,
      modelId: FaceMatcher.instance.modelId,
    );
    if (kDebugMode) {
      debugPrint(
        'face search ${found.score.toStringAsFixed(3)} '
        '(threshold $matchThreshold)',
      );
    }
    if (!mounted) return;
    final employee = found.employee;
    if (employee == null) {
      _recordMismatch('noMatch', null, found.score, photo);
      _openCodeEntry('No match found. Enter the employee code.');
      return;
    }
    final match = PhotoMatch(
      score: found.score,
      at: widget.now(),
      photo: photo,
    );
    await _openMark(employee, MarkMethod.photo, match);
  }

  void _recordMismatch(
    String reason,
    Employee? employee,
    double score,
    Uint8List photo,
  ) {
    Repository.instance
        .recordIdentifyMismatch(
          by: widget.user,
          site: widget.site,
          reason: reason,
          employee: employee,
          score: score,
          photo: photo,
          at: DateTime.now(),
        )
        .catchError((Object e) {
          if (mounted) showSnack(context, 'Could not save: $e');
        });
  }

  Future<void> _findByCode() async {
    final code = normalizeCode(_code.text);
    if (_busy || !isValidCode(code)) return;
    setState(() {
      _busy = true;
      _notFoundCode = null;
    });
    Employee? employee;
    try {
      employee = await Repository.instance.findEmployeeByCode(code);
    } catch (e) {
      debugPrint('Code lookup failed: $e');
      if (!mounted) return;
      setState(() => _busy = false);
      // Codes of workers already on this phone are found offline; only an
      // unknown code needs the server.
      if (e is FirebaseException && e.code != 'unavailable') {
        showSnack(context, 'Could not find employee: ${e.code}');
      } else {
        showSnack(
          context,
          'Code not found on this phone. '
          'Connect to the internet and try again.',
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (employee == null) _notFoundCode = code;
    });
    if (employee != null) await _openMark(employee, MarkMethod.code, null);
  }

  Future<void> _openMark(
    Employee employee,
    MarkMethod method,
    PhotoMatch? match,
  ) async {
    final rejected = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MarkAttendanceScreen(
          user: widget.user,
          site: widget.site,
          employee: employee,
          method: method,
          match: match,
          now: widget.now,
        ),
      ),
    );
    if (mounted && rejected == true) _openCodeEntry();
  }

  Future<void> _register() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            RegisterUserScreen(user: widget.user, initialCode: _notFoundCode),
      ),
    );
    if (mounted && id != null) SiteAttendanceScreen.popTo(context);
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    const big = Size.fromHeight(56);
    return Scaffold(
      appBar: AppBar(title: const Text('Add user attendance')),
      body: MaxWidth(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: big),
              onPressed: _busy ? null : _takePhoto,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Take photo'),
            ),
            const SizedBox(height: 12),
            if (!_codeEntry)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: big),
                onPressed: _busy ? null : _openCodeEntry,
                icon: const Icon(Icons.pin_outlined),
                label: const Text('Use employee code'),
              ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_photoError != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _photoError!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: error),
                ),
              ),
            if (_codeEntry) ..._codeSection(error),
          ],
        ),
      ),
    );
  }

  List<Widget> _codeSection(Color error) {
    final code = normalizeCode(_code.text);
    final invalid = code.isNotEmpty && !isValidCode(code);
    return [
      const SizedBox(height: 8),
      if (_codeMessage != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(_codeMessage!, textAlign: TextAlign.center),
        ),
      TextField(
        controller: _code,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(
          labelText: 'CC employee code',
          errorText: invalid ? invalidCodeMessage : null,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onChanged: (_) => setState(() => _notFoundCode = null),
        onSubmitted: (_) => _findByCode(),
      ),
      const SizedBox(height: 12),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        onPressed: _busy || !isValidCode(code) ? null : _findByCode,
        child: const Text('Find'),
      ),
      if (_notFoundCode != null) ...[
        const SizedBox(height: 16),
        Text(
          'User not found, please register the user',
          textAlign: TextAlign.center,
          style: TextStyle(color: error),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _register,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Register user'),
        ),
      ],
    ];
  }
}
