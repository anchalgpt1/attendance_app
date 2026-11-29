import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../face/face_matcher.dart';
import '../models.dart';
import '../photo.dart';
import '../repository.dart';
import 'common.dart';
import 'download_attendance_screen.dart';
import 'mark_attendance_screen.dart';

class EmployeesScreen extends StatelessWidget {
  const EmployeesScreen({super.key, required this.user, required this.site});

  final AppUser user;
  final Site site;

  void _add(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AddEmployeeScreen(user: user, site: site),
    ),
  );

  void _download(BuildContext context, [Employee? employee]) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              DownloadAttendanceScreen(site: site, employee: employee),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final repo = Repository.instance;
    return Scaffold(
      appBar: AppBar(
        title: Text(site.name),
        actions: [
          if (user.isManager)
            IconButton(
              tooltip: 'Download attendance',
              icon: const Icon(Icons.download),
              onPressed: () => _download(context),
            )
          else
            IconButton(
              tooltip: 'Add employee',
              icon: const Icon(Icons.person_add_alt_1),
              onPressed: () => _add(context),
            ),
        ],
      ),
      body: StreamBuilder<List<Employee>>(
        stream: repo.watchEmployees(site.id),
        builder: (context, snap) {
          if (snap.hasError) {
            return const EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load employees',
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final employees = snap.data!;
          if (employees.isEmpty && user.isManager) {
            return const EmptyState(
              icon: Icons.groups_outlined,
              message: 'No employees yet',
            );
          }
          if (employees.isEmpty) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const EmptyState(
                  icon: Icons.groups_outlined,
                  message: 'No employees yet',
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(200, 50),
                  ),
                  onPressed: () => _add(context),
                  child: const Text('Add employee'),
                ),
              ],
            );
          }
          return StreamBuilder<Map<String, AttendanceDay>>(
            stream: repo.watchSiteDay(site.id, dateKey(DateTime.now())),
            builder: (context, daySnap) {
              final days = daySnap.data ?? const <String, AttendanceDay>{};
              return MaxWidth(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: employees.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final e = employees[i];
                    return Card(
                      margin: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        title: Text(
                          e.name,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          user.isManager
                              ? managerStatus(days[e.id])
                              : todayStatus(days[e.id]),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: user.isManager
                            ? () => _download(context, e)
                            : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => MarkAttendanceScreen(
                                    user: user,
                                    site: site,
                                    employee: e,
                                  ),
                                ),
                              ),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class AddEmployeeScreen extends StatefulWidget {
  const AddEmployeeScreen({super.key, required this.user, required this.site});

  final AppUser user;
  final Site site;

  @override
  State<AddEmployeeScreen> createState() => _AddEmployeeScreenState();
}

class _AddEmployeeScreenState extends State<AddEmployeeScreen> {
  final _name = TextEditingController();
  Uint8List? _photo;
  List<double>? _embedding;
  String? _error;
  bool _analysing = false;
  bool _consent = false;
  bool _submitting = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _valid =>
      !_analysing &&
      !_submitting &&
      _name.text.trim().isNotEmpty &&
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
        _error = null;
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
    if (!mounted) return;
    setState(() {
      _analysing = false;
      _photo = photo;
      _embedding = embedding;
      _error = error;
    });
  }

  void _submit() {
    if (_submitting) return;
    _submitting = true;
    final messenger = ScaffoldMessenger.of(context);
    final saved = Repository.instance
        .createEmployee(
          by: widget.user,
          site: widget.site,
          name: _name.text.trim(),
          embedding: _embedding!,
          embeddingModel: FaceMatcher.instance.modelId,
          photo: _photo!,
        )
        .saved;
    saved.catchError((Object e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save employee: $e')),
      );
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add employee')),
      body: MaxWidth(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Employee name',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (_) => setState(() {}),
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
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _error!,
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
              onPressed: _valid ? _submit : null,
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
  }
}
