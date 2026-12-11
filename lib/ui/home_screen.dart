import 'package:flutter/material.dart';

import '../models.dart';
import 'common.dart';
import 'complete_registration_screen.dart';
import 'register_user_screen.dart';
import 'sites_screens.dart';

/// Landing screen after sign-in: register a worker, or go to sites to mark
/// (supervisor) or view (manager) attendance.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.user});

  final AppUser user;

  void _open(BuildContext context, Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    const bigButton = Size.fromHeight(72);
    return Scaffold(
      appBar: AppBar(title: Text(user.name)),
      body: SafeArea(
        child: MaxWidth(
          width: 480,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: bigButton),
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Register user'),
                  // Managers create workers; supervisors take their photos.
                  onPressed: () => _open(
                    context,
                    user.isManager
                        ? RegisterUserScreen(user: user)
                        : CompleteRegistrationScreen(user: user),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: bigButton),
                  icon: Icon(
                    user.isManager ? Icons.fact_check : Icons.how_to_reg,
                  ),
                  label: Text(
                    user.isManager ? 'View attendance' : 'Mark attendance',
                  ),
                  onPressed: () => _open(context, SitesScreen(user: user)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
