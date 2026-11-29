import 'package:flutter/material.dart';

import '../models.dart';

/// Placeholder; filled in by the sites task.
class SitesScreen extends StatelessWidget {
  const SitesScreen({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) =>
      Scaffold(appBar: AppBar(title: const Text('Sites')));
}
