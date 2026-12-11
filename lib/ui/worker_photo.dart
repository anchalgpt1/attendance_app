import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../photo.dart';
import '../repository.dart';

/// Every worker, waiting for the first (possibly cached) list so a fast
/// photo is never checked against nothing. Null if it cannot be read.
Future<List<Employee>?> loadAllEmployees() async {
  try {
    return await Repository.instance.watchAllEmployees().first;
  } catch (e) {
    debugPrint('Could not load workers: $e');
    return null;
  }
}

/// Trimmed, inner whitespace collapsed, lower case.
String normalizeName(String name) =>
    name.trim().split(RegExp(r'\s+')).join(' ').toLowerCase();

/// `Already registered: <name> (<code>)`.
String alreadyRegisteredMessage(Employee e) => e.employeeCode.isEmpty
    ? 'Already registered: ${e.name}'
    : 'Already registered: ${e.name} (${e.employeeCode})';

/// A worker other than [exceptId] with the same (normalised) [name] whose
/// face matches [embedding]; null if none.
Employee? sameNameFaceMatch(
  List<Employee> employees, {
  required String name,
  required List<double> embedding,
  String? exceptId,
}) {
  final normalized = normalizeName(name);
  return employees
      .where(
        (e) =>
            e.id != exceptId &&
            normalizeName(e.name) == normalized &&
            compareFaces(
              employee: e,
              probe: embedding,
              modelId: FaceMatcher.instance.modelId,
            ) is Matched,
      )
      .firstOrNull;
}

const consentText =
    'Worker has agreed to their photo being used for attendance';

/// Takes and analyses a worker's reference photo. [photo] and [embedding]
/// are set together once one face is found.
class PhotoCapture extends ChangeNotifier {
  Uint8List? photo;
  List<double>? embedding;
  String? error;
  bool analysing = false;
  bool _disposed = false;

  bool get hasFace => photo != null && embedding != null;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Drops the photo and any error.
  void clear() {
    if (analysing) return;
    photo = null;
    embedding = null;
    error = null;
    _notify();
  }

  /// Takes a photo. Listeners see [analysing] become true first, when a
  /// new capture starts.
  Future<void> take() async {
    if (analysing) return;
    Uint8List? taken;
    List<double>? found;
    String? failed;
    // Busy before the camera opens so a second tap cannot open it again.
    analysing = true;
    _notify();
    try {
      final raw = await Camera.instance.takePhoto();
      if (_disposed) return;
      if (raw == null) {
        // Cancelled: keep the previous photo, if any.
        analysing = false;
        _notify();
        return;
      }
      error = null;
      photo = null;
      embedding = null;
      _notify();
      final prepared = await preparePhoto(raw);
      final result = await FaceMatcher.instance.analyze(prepared);
      switch (result) {
        case FaceFound(embedding: final e):
          taken = prepared;
          found = e;
        case NoFace():
          failed = 'No face found';
        case MultipleFaces():
          failed = 'More than one face';
      }
    } catch (_) {
      failed = 'Could not read photo, please retake';
    }
    // Still busy until the worker list has loaded (and is cached), so the
    // save cannot be tapped before the list is available for its check.
    if (found != null) await loadAllEmployees();
    if (_disposed) return;
    analysing = false;
    photo = taken;
    embedding = found;
    error = failed;
    _notify();
  }
}

/// The captured photo, a spinner while analysing, any error, and the
/// Take photo / Retake photo button.
class PhotoCaptureView extends StatelessWidget {
  const PhotoCaptureView({super.key, required this.capture, this.onClear});

  final PhotoCapture capture;

  /// When given, a Clear photo button is shown while there is a photo or a
  /// photo error.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: capture,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (capture.photo != null) WorkerPhoto(bytes: capture.photo!),
        if (capture.analysing)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (capture.error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ErrorLine(capture.error!),
          ),
        OutlinedButton.icon(
          onPressed: capture.analysing ? null : capture.take,
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(capture.photo == null ? 'Take photo' : 'Retake photo'),
        ),
        if (onClear != null &&
            !capture.analysing &&
            (capture.photo != null || capture.error != null))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              onPressed: onClear,
              icon: const Icon(Icons.close),
              label: const Text('Clear photo'),
            ),
          ),
      ],
    ),
  );
}

/// A worker's photo, centred with rounded corners.
class WorkerPhoto extends StatelessWidget {
  const WorkerPhoto({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => Center(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.memory(bytes, height: 200, fit: BoxFit.cover),
    ),
  );
}

/// Centred text in the theme's error colour.
class ErrorLine extends StatelessWidget {
  const ErrorLine(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Text(
    message,
    textAlign: TextAlign.center,
    style: TextStyle(color: Theme.of(context).colorScheme.error),
  );
}

/// The worker's consent tick.
class ConsentTile extends StatelessWidget {
  const ConsentTile({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    value: value,
    onChanged: (v) => onChanged(v ?? false),
    title: const Text(consentText),
  );
}
