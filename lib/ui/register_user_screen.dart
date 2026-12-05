import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../photo.dart';
import '../repository.dart';
import 'common.dart';

/// Registers a worker (name, code, photo, consent), or re-registers an
/// existing one whose face matches or whose code is typed. Pops with the
/// saved employee's id.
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
  Uint8List? _photo;
  List<double>? _embedding;

  /// The worker being re-registered, after tapping Update on a face match.
  /// (Update on a typed code saves straight away.)
  Employee? _existing;
  String? _photoError;
  String? _codeError;
  bool _analysing = false;
  bool _consent = false;
  bool _submitting = false;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  bool get _valid =>
      !_analysing &&
      !_submitting &&
      _name.text.trim().isNotEmpty &&
      isValidCode(normalizeCode(_code.text)) &&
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
    // Still busy while the worker list loads, so Register cannot be tapped
    // before the already-registered check.
    final employees = embedding == null ? null : await _allEmployees();
    if (!mounted) return;
    setState(() {
      _analysing = false;
      _photo = photo;
      _embedding = embedding;
      _photoError = error;
    });
    if (embedding != null && employees != null) {
      await _checkAlreadyRegistered(embedding, employees);
    }
  }

  /// Every worker, waiting for the first (possibly cached) list so a fast
  /// photo is never checked against nothing. Null if it cannot be read.
  Future<List<Employee>?> _allEmployees() async {
    try {
      return await Repository.instance.watchAllEmployees().first;
    } catch (e) {
      debugPrint('Could not load workers: $e');
      return null;
    }
  }

  Future<bool?> _askUpdate(Employee employee, {required String cancelLabel}) =>
      showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _AlreadyRegisteredDialog(
          employee: employee,
          cancelLabel: cancelLabel,
        ),
      );

  Future<void> _checkAlreadyRegistered(
    List<double> embedding,
    List<Employee> employees,
  ) async {
    final match = searchFaces(
      employees: employees,
      probe: embedding,
      modelId: FaceMatcher.instance.modelId,
    ).employee;
    if (match == null) return;
    final update = await _askUpdate(match, cancelLabel: 'Different person');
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
    var existing = _existing;
    final String? owner;
    try {
      owner = await Repository.instance.codeOwnerId(code);
    } catch (e) {
      debugPrint('Code check failed: $e');
      if (!mounted) return;
      if (e is FirebaseException && e.code != 'unavailable') {
        showSnack(context, 'Could not check code: ${e.code}');
      } else {
        showSnack(context, 'Connect to the internet to register');
      }
      setState(() => _submitting = false);
      return;
    }
    if (!mounted) return;
    if (owner != null && owner != existing?.id) {
      // The code is another worker's, e.g. one whose face no longer matches:
      // show who it belongs to and offer to re-register them.
      final ownerEmployee = (await _allEmployees())
          ?.where((e) => e.id == owner)
          .firstOrNull;
      if (!mounted) return;
      if (ownerEmployee == null) {
        setState(() {
          _codeError = 'Code already used by $code';
          _submitting = false;
        });
        return;
      }
      final update = await _askUpdate(ownerEmployee, cancelLabel: 'Cancel');
      if (!mounted) return;
      if (update != true) {
        setState(() => _submitting = false);
        return;
      }
      existing = ownerEmployee;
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

  String? get _codeFormatError {
    final code = normalizeCode(_code.text);
    return code.isNotEmpty && !isValidCode(code) ? invalidCodeMessage : null;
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
                errorText: _codeError ?? _codeFormatError,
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

/// Shows the worker's registered photo, name and code. Pops true for
/// Update, false for [cancelLabel].
class _AlreadyRegisteredDialog extends StatelessWidget {
  const _AlreadyRegisteredDialog({
    required this.employee,
    required this.cancelLabel,
  });

  final Employee employee;
  final String cancelLabel;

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
          child: Text(cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Update'),
        ),
      ],
    );
  }
}
