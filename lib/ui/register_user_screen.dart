import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../photo.dart';
import '../repository.dart';
import 'common.dart';

/// Registers a worker (name, code, photo, consent), or re-registers an
/// existing one whose face matches. Pops with the saved employee's id.
class RegisterUserScreen extends StatefulWidget {
  const RegisterUserScreen({super.key, required this.user, this.initialCode});

  final AppUser user;
  final String? initialCode;

  @override
  State<RegisterUserScreen> createState() => _RegisterUserScreenState();
}

class _RegisterUserScreenState extends State<RegisterUserScreen> {
  final _name = TextEditingController();
  late final _code = TextEditingController(text: widget.initialCode ?? '');
  StreamSubscription<List<Employee>>? _employeesSub;
  List<Employee> _employees = const [];
  Uint8List? _photo;
  List<double>? _embedding;

  /// The worker being re-registered, after tapping Update on a face match.
  Employee? _existing;
  String? _photoError;
  String? _codeError;
  bool _analysing = false;
  bool _consent = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _employeesSub = Repository.instance.watchAllEmployees().listen(
      (list) => _employees = list,
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _employeesSub?.cancel();
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  bool get _valid =>
      !_analysing &&
      !_submitting &&
      _name.text.trim().isNotEmpty &&
      normalizeCode(_code.text).isNotEmpty &&
      _embedding != null &&
      _photo != null &&
      _consent;

  Future<void> _takePhoto() async {
    Uint8List? photo;
    List<double>? embedding;
    String? error;
    if (_analysing) return;
    // Busy before the camera opens so a second tap cannot open it again.
    setState(() => _analysing = true);
    try {
      final raw = await Camera.instance.takePhoto();
      if (!mounted) return;
      if (raw == null) {
        // Cancelled: keep the previous photo, if any.
        setState(() => _analysing = false);
        return;
      }
      setState(() {
        _photoError = null;
        _photo = null;
        _embedding = null;
        _existing = null;
      });
      final prepared = await preparePhoto(raw);
      final result = await FaceMatcher.instance.analyze(prepared);
      switch (result) {
        case FaceFound(embedding: final found):
          photo = prepared;
          embedding = found;
        case NoFace():
          error = 'No face found';
        case MultipleFaces():
          error = 'More than one face';
      }
    } catch (_) {
      error = 'Could not read photo, please retake';
    }
    if (!mounted) return;
    setState(() {
      _analysing = false;
      _photo = photo;
      _embedding = embedding;
      _photoError = error;
    });
    if (embedding != null) await _checkAlreadyRegistered(embedding);
  }

  Future<void> _checkAlreadyRegistered(List<double> embedding) async {
    final match = searchFaces(
      employees: _employees,
      probe: embedding,
      modelId: FaceMatcher.instance.modelId,
    ).employee;
    if (match == null) return;
    final update = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AlreadyRegisteredDialog(employee: match),
    );
    if (!mounted || update != true) return;
    setState(() {
      _existing = match;
      if (_name.text.trim().isEmpty) _name.text = match.name;
      if (normalizeCode(_code.text).isEmpty) _code.text = match.employeeCode;
    });
  }

  Future<void> _register() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _codeError = null;
    });
    final code = normalizeCode(_code.text);
    final existing = _existing;
    final String? owner;
    try {
      owner = await Repository.instance.codeOwnerId(code);
    } catch (_) {
      if (!mounted) return;
      showSnack(context, 'Connect to the internet to register');
      setState(() => _submitting = false);
      return;
    }
    if (!mounted) return;
    if (owner != null && owner != existing?.id) {
      final ownerName = _employees
          .where((e) => e.id == owner)
          .map((e) => e.name)
          .firstOrNull;
      setState(() {
        _codeError = 'Code already used by ${ownerName ?? code}';
        _submitting = false;
      });
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final repo = Repository.instance;
    final String id;
    final Future<void> saved;
    if (existing == null) {
      final r = repo.registerEmployee(
        by: widget.user,
        name: _name.text.trim(),
        code: code,
        embedding: _embedding!,
        embeddingModel: FaceMatcher.instance.modelId,
        photo: _photo!,
      );
      id = r.id;
      saved = r.saved;
    } else {
      id = existing.id;
      saved = repo.updateEmployee(
        by: widget.user,
        existing: existing,
        name: _name.text.trim(),
        code: code,
        embedding: _embedding!,
        embeddingModel: FaceMatcher.instance.modelId,
        photo: _photo!,
      );
    }
    saved.catchError((Object e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save employee: $e')),
      );
    });
    Navigator.of(context).pop(id);
  }

  InputDecoration _decoration(String label, {String? errorText}) =>
      InputDecoration(
        labelText: label,
        errorText: errorText,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Register user')),
      body: MaxWidth(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: _decoration('Employee name'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              decoration: _decoration(
                'CC employee code',
                errorText: _codeError,
              ),
              onChanged: (_) => setState(() => _codeError = null),
            ),
            const SizedBox(height: 16),
            if (_existing != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Updating ${_existing!.name} (${_existing!.employeeCode})',
                  textAlign: TextAlign.center,
                ),
              ),
            if (_photo != null)
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(_photo!, height: 200, fit: BoxFit.cover),
                ),
              ),
            if (_analysing)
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
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            OutlinedButton.icon(
              onPressed: _analysing ? null : _takePhoto,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(_photo == null ? 'Take photo' : 'Retake photo'),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _consent,
              onChanged: (v) => setState(() => _consent = v ?? false),
              title: const Text(
                'Worker has agreed to their photo being used for attendance',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _valid ? _register : null,
              child: const Text('Register'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the matched worker's registered photo, name and code. Pops true for
/// Update, false for Different person.
class _AlreadyRegisteredDialog extends StatelessWidget {
  const _AlreadyRegisteredDialog({required this.employee});

  final Employee employee;

  @override
  Widget build(BuildContext context) {
    final placeholder = Icon(
      Icons.person_outline,
      size: 96,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FutureBuilder<Uint8List?>(
            future: Repository.instance.getEmployeePhoto(employee.id),
            builder: (context, snap) {
              final bytes = snap.data;
              if (bytes == null) return placeholder;
              return ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  bytes,
                  height: 160,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => placeholder,
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Text(
            'Already registered as ${employee.name} '
            '(${employee.employeeCode}). Update their details?',
            textAlign: TextAlign.center,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Different person'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Update'),
        ),
      ],
    );
  }
}
