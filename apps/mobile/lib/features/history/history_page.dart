import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:data/data.dart';
import 'package:core/core.dart';

class HistoryPage extends ConsumerWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(nfcRepositoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: FutureBuilder<List<HistoryEntry>>(
        future: repo.history(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Failed to load history: ${snapshot.error}'),
            );
          }
          final entries = snapshot.data ?? [];
          if (entries.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No history yet. Perform scan/write/emulate actions.'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: entries.length,
            separatorBuilder: (context, index) => const Divider(),
            itemBuilder: (context, index) {
              final entry = entries[index];
              return ListTile(
                leading: Icon(entry.kind == HistoryKind.read
                    ? Icons.nfc
                    : entry.kind == HistoryKind.write
                        ? Icons.upload
                        : Icons.sim_card),
                title: Text(entry.summary),
                subtitle: Text(entry.occurredAt.toLocal().toString()),
              );
            },
          );
        },
      ),
    );
  }
}
