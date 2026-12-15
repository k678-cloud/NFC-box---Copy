import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:data/data.dart';
import 'package:core/core.dart';

class HistoryPage extends ConsumerWidget {
  const HistoryPage({super.key});

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final isToday = local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    if (isToday) {
      return 'Today, $hh:$mm';
    }
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}-$month-$day $hh:$mm';
  }

  (IconData, Color, Color, String) _styleForKind(
      HistoryKind kind, ColorScheme scheme) {
    switch (kind) {
      case HistoryKind.read:
        return (
          Icons.nfc,
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
          'Read',
        );
      case HistoryKind.write:
        return (
          Icons.upload,
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
          'Write',
        );
      case HistoryKind.emulate:
        return (
          Icons.sim_card,
          scheme.tertiaryContainer,
          scheme.onTertiaryContainer,
          'Emulate',
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(nfcHistoryProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        actions: [
          IconButton(
            onPressed: () => ref.invalidate(nfcHistoryProvider),
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: historyAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, size: 48, color: scheme.error),
                const SizedBox(height: 12),
                Text('Failed to load history', style: textTheme.titleMedium),
                const SizedBox(height: 4),
                Text('$error', textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
        data: (entries) {
          if (entries.isEmpty) {
            return RefreshIndicator(
              onRefresh: () => ref.refresh(nfcHistoryProvider.future),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: MediaQuery.of(context).size.height * 0.65,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 32,
                              backgroundColor: scheme.surfaceContainerHighest,
                              child: Icon(Icons.history,
                                  size: 32, color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 16),
                            Text('No history yet',
                                style: textTheme.titleMedium),
                            const SizedBox(height: 6),
                            Text(
                              'Scan, write, or emulate an NFC tag to see your activity log here.',
                              textAlign: TextAlign.center,
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () => ref.refresh(nfcHistoryProvider.future),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: entries.length,
              separatorBuilder: (context, index) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final (icon, bg, fg, label) = _styleForKind(entry.kind, scheme);
                return Card(
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    leading: CircleAvatar(
                      backgroundColor: bg,
                      foregroundColor: fg,
                      child: Icon(icon, size: 20),
                    ),
                    title: Text(entry.summary),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '$label • ${_formatTimestamp(entry.occurredAt)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.copy, size: 18),
                      tooltip: 'Copy summary',
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: entry.summary));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied to clipboard')),
                        );
                      },
                    ),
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
