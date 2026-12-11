import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../repository.dart';
import 'common.dart';
import 'worker_photo.dart';

/// Registers a worker (name, code, and optionally a photo with consent).
/// Without a photo the worker is partly registered until a supervisor takes
/// it. Refuses a worker who is already registered (same code, or same photo
/// and same name). Pops with the new employee's id.
class RegisterUserScreen extends StatefulWidget {
  const RegisterUserScreen({super.key, required this.user});

  final AppUser user;

  @override
  State<RegisterUserScreen> createState() => _RegisterUserScreenState();
}

class _RegisterUserScreenState extends State<RegisterUserScreen> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _capture = PhotoCapture();

  String? _codeError;

  /// Refusal shown above the Register button (photo + name match, or the
  /// worker list could not be read).
  String? _submitError;
  bool _consent = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _capture.addListener(_onCapture);
  }

  bool _wasAnalysing = false;

  /// A new capture needs fresh consent and drops any earlier refusal.
  void _onCapture() => setState(() {
    if (_capture.analysing && !_wasAnalysing) {
      _consent = false;
      _submitError = null;
    }
    _wasAnalysing = _capture.analysing;
  });

  void _clearPhoto() {
    _capture.clear();
    setState(() {
      _consent = false;
      _submitError = null;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _capture.dispose();
    super.dispose();
  }

  bool get _valid =>
      !_capture.analysing &&
      !_submitting &&
      _name.text.trim().isNotEmpty &&
      isValidCode(normalizeCode(_code.text)) &&
      // A failed photo must be retaken or cleared, never silently dropped.
      _capture.error == null &&
      (!_capture.hasFace || _consent);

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
    final employees = await loadAllEmployees();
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
            : alreadyRegisteredMessage(ownerEmployee);
        _submitting = false;
      });
      return;
    }
    final photo = _capture.photo;
    final embedding = _capture.embedding;
    final withPhoto = photo != null && embedding != null;
    final twin = withPhoto
        ? sameNameFaceMatch(employees, name: _name.text, embedding: embedding)
        : null;
    if (twin != null) {
      setState(() {
        _submitError = alreadyRegisteredMessage(twin);
        _submitting = false;
      });
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final r = Repository.instance.registerEmployee(
      by: widget.user,
      name: _name.text.trim(),
      code: code,
      embedding: withPhoto ? embedding : null,
      embeddingModel: withPhoto ? FaceMatcher.instance.modelId : null,
      photo: withPhoto ? photo : null,
    );
    r.saved.catchError((Object e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save employee: $e')),
      );
    });
    Navigator.of(context).pop(r.id);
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
            PhotoCaptureView(capture: _capture, onClear: _clearPhoto),
            const SizedBox(height: 8),
            // Consent is only asked for once there is a photo to consent to.
            if (_capture.hasFace)
              ConsentTile(
                value: _consent,
                onChanged: (v) => setState(() => _consent = v),
              ),
            const SizedBox(height: 8),
            if (_submitError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ErrorLine(_submitError!),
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
