import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../repository.dart';
import 'common.dart';
import 'worker_photo.dart';

/// Supervisors' Register user: find a worker a manager set up and take their
/// photo (partly registered), or replace the photo of a registered worker
/// (Re-register). Name and code cannot change here. Pops back with a
/// confirmation snack once saved.
class CompleteRegistrationScreen extends StatefulWidget {
  const CompleteRegistrationScreen({super.key, required this.user});

  final AppUser user;

  @override
  State<CompleteRegistrationScreen> createState() =>
      _CompleteRegistrationScreenState();
}

class _CompleteRegistrationScreenState
    extends State<CompleteRegistrationScreen> {
  late final Stream<List<Employee>> _employees;
  final _search = TextEditingController();

  /// Whether the worker list under the box is showing: it opens when the box
  /// is tapped and closes once a worker is picked.
  bool _listOpen = false;

  /// Id of the worker picked from the search results. The worker itself is
  /// looked up in the live list on every build, so a worker registered
  /// elsewhere while this is open switches to the registered view.
  String? _pickedId;

  /// The picked worker as of the last build.
  Employee? _picked;

  /// The picked registered worker's current photo.
  Future<Uint8List?>? _currentPhoto;

  /// Whether Re-register was tapped for a registered worker.
  bool _reRegistering = false;

  PhotoCapture _capture = PhotoCapture();
  bool _consent = false;
  bool _saving = false;

  /// Refusal shown above the save button.
  String? _error;

  @override
  void initState() {
    super.initState();
    _employees = Repository.instance.watchAllEmployees();
    _capture.addListener(_onCapture);
  }

  bool _wasAnalysing = false;

  /// A new capture needs fresh consent and clears the last refusal.
  void _onCapture() => setState(() {
    if (_capture.analysing && !_wasAnalysing) {
      _consent = false;
      _error = null;
    }
    _wasAnalysing = _capture.analysing;
  });

  @override
  void dispose() {
    _search.dispose();
    _capture.dispose();
    super.dispose();
  }

  /// Picks [employee] (or clears the pick), starting a fresh photo.
  void _pick(Employee? employee) {
    _capture.dispose();
    _capture = PhotoCapture()..addListener(_onCapture);
    _wasAnalysing = false;
    _pickedId = employee?.id;
    _picked = employee;
    _currentPhoto = null;
    _reRegistering = false;
    _consent = false;
    _error = null;
  }

  bool get _canSave =>
      _capture.hasFace && _consent && !_capture.analysing && !_saving;

  Future<void> _save() async {
    final employee = _picked;
    final photo = _capture.photo;
    final embedding = _capture.embedding;
    if (_saving || employee == null || photo == null || embedding == null) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final employees = await loadAllEmployees();
    if (!mounted) return;
    if (employees == null) {
      setState(() {
        _error = 'Could not check registered workers, try again';
        _saving = false;
      });
      return;
    }
    // Latest state of the worker, for the wording of the confirmation.
    final current =
        employees.where((e) => e.id == employee.id).firstOrNull ?? employee;
    final twin = sameNameFaceMatch(
      employees,
      name: current.name,
      embedding: embedding,
      exceptId: employee.id,
    );
    if (twin != null) {
      setState(() {
        _error = alreadyRegisteredMessage(twin);
        _saving = false;
      });
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    // Not awaited: offline-first, errors surface as a snack.
    Repository.instance
        .setEmployeePhoto(
          by: widget.user,
          employee: current,
          embedding: embedding,
          embeddingModel: FaceMatcher.instance.modelId,
          photo: photo,
        )
        .catchError((Object e) {
          messenger.showSnackBar(
            SnackBar(content: Text('Could not save photo: $e')),
          );
        });
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            current.isRegistered
                ? 'Photo updated for ${current.name}'
                : 'Registered ${current.name}',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Register user')),
      body: MaxWidth(
        child: StreamBuilder<List<Employee>>(
          stream: _employees,
          builder: (context, snap) {
            if (snap.hasError) {
              return const EmptyState(
                icon: Icons.error_outline,
                message: 'Could not load workers',
              );
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final picked = _picked = _pickedId == null
                ? null
                : snap.data!.where((e) => e.id == _pickedId).firstOrNull;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _search,
                  decoration: InputDecoration(
                    hintText: 'Search name or code',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: Icon(
                      _listOpen ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  onTap: () => setState(() => _listOpen = true),
                  onChanged: (text) => setState(() {
                    _listOpen = true;
                    if (picked != null && text != picked.name) _pick(null);
                  }),
                ),
                if (picked == null && _listOpen)
                  for (final e in _sortedByName(snap.data!))
                    if (_search.text.trim().isEmpty ||
                        matchesWorkerSearch(e, _search.text))
                      ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: Text(workerLabel(e)),
                        onTap: () => setState(() {
                          _pick(e);
                          _search.text = e.name;
                          _listOpen = false;
                          FocusScope.of(context).unfocus();
                        }),
                      ),
                if (picked != null) ...[
                  const SizedBox(height: 16),
                  ..._details(picked),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  /// Workers A-Z by name (case ignored).
  static List<Employee> _sortedByName(List<Employee> all) =>
      [...all]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  List<Widget> _details(Employee e) {
    final registered = e.isRegistered;
    // Fetched once per pick, also when the worker becomes registered while
    // picked.
    if (registered) {
      _currentPhoto ??= Repository.instance.getEmployeePhoto(e.id);
    }
    return [
      if (registered) ...[
        const ErrorLine('User is already registered'),
        const SizedBox(height: 16),
        FutureBuilder<Uint8List?>(
          future: _currentPhoto,
          builder: (context, snap) {
            final bytes = snap.data;
            return bytes == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: WorkerPhoto(bytes: bytes),
                  );
          },
        ),
      ],
      _LockedField(label: 'Employee name', value: e.name),
      const SizedBox(height: 16),
      _LockedField(label: 'CC employee code', value: e.employeeCode),
      const SizedBox(height: 16),
      if (registered && !_reRegistering)
        OutlinedButton(
          onPressed: () => setState(() => _reRegistering = true),
          child: const Text('Re-register'),
        )
      else ...[
        if (registered)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Re-register',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        PhotoCaptureView(capture: _capture),
        const SizedBox(height: 8),
        ConsentTile(
          value: _consent,
          onChanged: (v) => setState(() => _consent = v),
        ),
        const SizedBox(height: 8),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ErrorLine(_error!),
          ),
        FilledButton(
          onPressed: _canSave ? _save : null,
          child: Text(registered ? 'Save' : 'Register'),
        ),
      ],
    ];
  }
}

/// A read-only labelled value, shaped like the manager form's fields.
class _LockedField extends StatelessWidget {
  const _LockedField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      enabled: false,
      suffixIcon: const Icon(Icons.lock_outline),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    child: Text(value),
  );
}
