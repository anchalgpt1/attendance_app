import 'package:flutter/material.dart';

import '../models.dart';
import '../repository.dart';
import 'common.dart';
import 'download_attendance_screen.dart';
import 'site_attendance_screen.dart';

class SitesScreen extends StatelessWidget {
  const SitesScreen({super.key, required this.user});

  final AppUser user;

  void _register(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => RegisterSiteScreen(user: user)),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sites'),
        actions: [
          if (user.isManager)
            IconButton(
              tooltip: 'Download all sites',
              icon: const Icon(Icons.download),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DownloadAttendanceScreen(),
                ),
              ),
            )
          else
            IconButton(
              tooltip: 'Register site',
              icon: const Icon(Icons.add),
              onPressed: () => _register(context),
            ),
        ],
      ),
      body: StreamBuilder<List<Site>>(
        stream: Repository.instance.watchSites(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load sites',
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final sites = snap.data!;
          if (sites.isEmpty && user.isManager) {
            return const EmptyState(
              icon: Icons.location_city_outlined,
              message: 'No sites yet',
            );
          }
          if (sites.isEmpty) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const EmptyState(
                  icon: Icons.location_city_outlined,
                  message: 'No sites yet',
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(200, 50),
                  ),
                  onPressed: () => _register(context),
                  child: const Text('Register a new site'),
                ),
              ],
            );
          }
          return MaxWidth(
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: sites.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final s = sites[i];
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
                      s.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      s.city.isEmpty
                          ? s.quotationNumber
                          : '${s.quotationNumber} · ${s.city}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context)
                        .push(SiteAttendanceScreen.route(user: user, site: s)),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class RegisterSiteScreen extends StatefulWidget {
  const RegisterSiteScreen({super.key, required this.user});

  final AppUser user;

  @override
  State<RegisterSiteScreen> createState() => _RegisterSiteScreenState();
}

class _RegisterSiteScreenState extends State<RegisterSiteScreen> {
  final _name = TextEditingController();
  final _quotation = TextEditingController();
  final _city = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _name.dispose();
    _quotation.dispose();
    _city.dispose();
    super.dispose();
  }

  bool get _valid =>
      !_submitting &&
      _name.text.trim().isNotEmpty &&
      _quotation.text.trim().isNotEmpty &&
      _city.text.trim().isNotEmpty;

  void _submit() {
    if (_submitting) return;
    _submitting = true;
    final messenger = ScaffoldMessenger.of(context);
    final saved = Repository.instance
        .createSite(
          by: widget.user,
          name: _name.text.trim(),
          quotationNumber: _quotation.text.trim(),
          city: _city.text.trim(),
        )
        .saved;
    saved.catchError((Object e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save site: $e')),
      );
    });
    Navigator.of(context).pop();
  }

  Widget _field(
    TextEditingController c,
    String label,
    TextCapitalization cap,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(
      controller: c,
      textCapitalization: cap,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onChanged: (_) => setState(() {}),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Register site')),
      body: MaxWidth(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _field(_name, 'Site name', TextCapitalization.words),
            _field(_quotation, 'Quotation number', TextCapitalization.none),
            _field(_city, 'Site city', TextCapitalization.words),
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
