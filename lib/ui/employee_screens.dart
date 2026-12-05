import 'package:flutter/material.dart';

import '../models.dart';
import '../repository.dart';
import 'common.dart';
import 'download_attendance_screen.dart';
import 'mark_attendance_screen.dart';
import 'register_user_screen.dart';

class EmployeesScreen extends StatelessWidget {
  const EmployeesScreen({super.key, required this.user, required this.site});

  final AppUser user;
  final Site site;

  void _add(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => RegisterUserScreen(user: user)),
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
