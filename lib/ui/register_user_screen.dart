import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../photo.dart';
import '../repository.dart';
import 'common.dart';

/// Registers a worker (name, code, photo, consent). Refuses a worker who is
/// already registered (same code, or same photo and same name). Pops with
/// the new employee's id.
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

  String? _photoError;
  String? _codeError;

  /// Refusal shown above the Register button (photo + name match, or the
  /// worker list could not be read).
  String? _submitError;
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
    // Still busy until the worker list has loaded (and is cached), so
    // Register cannot be tapped before the list is available for its check.
    if (embedding != null) await _allEmployees();
    if (!mounted) return;
    setState(() {
      _analysing = false;
      _photo = photo;
      _embedding = embedding;
      _photoError = error;
    });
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

  static String _normalizeName(String name) =>
      name.trim().split(RegExp(r'\s+')).join(' ').toLowerCase();

  static String _alreadyRegistered(Employee e) => e.employeeCode.isEmpty
      ? 'Already registered: ${e.name}'
      : 'Already registered: ${e.name} (${e.employeeCode})';

  Future<void> _register() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _codeError = null;
      _submitError = null;
    });
    final code = normalizeCode(_code.text);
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
    final employees = await _allEmployees();
    if (!mounted) return;

    if (employees == null) {
      setState(() {
        _submitError = 'Could not check registered workers, try again';
        _submitting = false;
      });
      return;
    }

    if (owner != null) {
      final ownerEmployee = employees.where((e) => e.id == owner).firstOrNull;
      setState(() {
        _codeError = ownerEmployee == null
            ? 'Already registered: $code'
            : _alreadyRegistered(ownerEmployee);
        _submitting = false;
      });
      return;
    }
    final name = _normalizeName(_name.text);
    final twin = employees
        .where(
          (e) =>
              _normalizeName(e.name) == name &&
              compareFaces(
                employee: e,
                probe: _embedding!,
                modelId: FaceMatcher.instance.modelId,
              ) is Matched,
        )
        .firstOrNull;
    if (twin != null) {
      setState(() {
        _submitError = _alreadyRegistered(twin);
        _submitting = false;
      });
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final r = Repository.instance.registerEmployee(
      by: widget.user,
      name: _name.text.trim(),
      code: code,
      embedding: _embedding!,
      embeddingModel: FaceMatcher.instance.modelId,
      photo: _photo!,
    );
    final id = r.id;
    final saved = r.saved;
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
              onChanged: (_) => setState(() => _submitError = null),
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
            if (_submitError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _submitError!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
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
