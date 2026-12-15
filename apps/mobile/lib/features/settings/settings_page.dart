import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:data/data.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  void _showSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(nfcRepositoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          const ListTile(
            title: Text('Appearance'),
            subtitle: Text('Light/Dark follows system for now.'),
          ),
          const Divider(),
          ListTile(
            title: const Text('Export backup'),
            subtitle: const Text('Save encrypted data to local storage'),
            onTap: () async {
              await repo.exportBackup();
              if (!context.mounted) return;
              _showSnack(context, 'Backup exported (placeholder).');
            },
          ),
          ListTile(
            title: const Text('Import backup'),
            onTap: () async {
              await repo.importBackup();
              ref.invalidate(nfcHistoryProvider);
              ref.invalidate(nfcProfilesProvider);
              if (!context.mounted) return;
              _showSnack(context, 'Backup imported (placeholder).');
            },
          ),
          ListTile(
            title: const Text('Erase local data'),
            onTap: () async {
              await repo.eraseAll();
              ref.invalidate(nfcHistoryProvider);
              ref.invalidate(nfcProfilesProvider);
              if (!context.mounted) return;
              _showSnack(context, 'Local data erased (placeholder).');
            },
          ),
          const Divider(),
          ListTile(
            title: const Text('Support / Donate'),
            subtitle: const Text('Optional one-time tip, never required.'),
            onTap: () => _showSnack(context, 'Open donation flow (to be implemented).'),
          ),
          const ListTile(
            title: Text('About'),
            subtitle: Text('NFC Box - offline-first NFC toolkit'),
          ),
        ],
      ),
    );
  }
}
