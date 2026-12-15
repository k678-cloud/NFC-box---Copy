import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:core/core.dart';
import 'package:data/data.dart';
import 'package:nfc_box/theme.dart';

class ScanPage extends ConsumerStatefulWidget {
  const ScanPage({super.key});

  @override
  ConsumerState<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends ConsumerState<ScanPage> {
  String _status = 'Tap “Scan” and hold a tag near the device.';
  bool _busy = false;
  NdefPayload? _last;
  Map<String, Object?>? _lastDetails;

  NdefPayload? _payloadFromDetails(Map<String, Object?>? details) {
    if (details == null) return null;
    final direct = details['payload'];
    if (direct is NdefPayload) return direct;

    final ndef = details['ndef'] as Map<String, Object?>?;
    final hasNdef = ndef?['hasNdef'] == true;
    final records = (ndef?['ndefRecords'] as List?)?.whereType<Map>().toList();
    if (hasNdef && records != null && records.isNotEmpty) {
      final first = records.first;
      final type = first['type']?.toString();
      final interpreted = first['interpreted']?.toString() ?? '';
      if (type == 'T') return NdefPayload.text(interpreted);
      if (type == 'U') {
        if (interpreted.startsWith('tel:')) {
          return NdefPayload.phone(interpreted.substring(4));
        }
        if (interpreted.startsWith('mailto:')) {
          return NdefPayload.email(interpreted.substring(7));
        }
        return NdefPayload.uri(interpreted);
      }
      return NdefPayload.custom(first.cast<String, Object?>());
    }

    final uid = details['uid']?.toString() ?? '';
    if (uid.isNotEmpty) {
      return NdefPayload.custom({
        'tagId': uid,
        'techList': details['techList'] ?? const <String>[],
      });
    }
    return null;
  }

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _status = 'Hold a tag near the device...';
    });
    final detailsResult =
        await ref.read(nfcRepositoryProvider).readTagDetails();
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;

    if (!detailsResult.isSuccess) {
      setState(() {
        _busy = false;
        _last = null;
        _status = 'Failed: ${detailsResult.message}';
      });
      return;
    }

    _lastDetails = detailsResult.data;
    final payload = _payloadFromDetails(_lastDetails);
    final tagType = _lastDetails?['tagType'] ?? 'unknown';
    var nextStatus = 'Read successful ($tagType)';

    if (payload != null) {
      final actionsResult = await ref.read(nfcRepositoryProvider).listActions();
      if (actionsResult.isSuccess) {
        final triggered = actionsResult.data
            ?.where((action) =>
                action.steps.any((step) => step.type == ActionType.nfcRead))
            .toList();

        if (triggered != null && triggered.isNotEmpty) {
          for (final auto in triggered) {
            await ref.read(nfcRepositoryProvider).runAutomation(auto);
          }
          ref.invalidate(nfcHistoryProvider);
          nextStatus =
              'Read successful (${triggered.length} automation(s) executed)';
        }
      }
    }

    final isMetadataOnly = payload?.type == NdefPayloadType.custom &&
        payload?.data.containsKey('tagId') == true;
    if (isMetadataOnly) {
      nextStatus =
          'Read non-NDEF tag; clone will try MifareClassic memory block copy';
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
      _last = payload;
      _status = nextStatus;
    });
  }

  Future<void> _cancelScan() async {
    await ref.read(nfcRepositoryProvider).stopSession();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = 'Scan cancelled.';
    });
  }

  Future<void> _emulateLastTag() async {
    if (_lastDetails == null && _last == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No tag data available to emulate')),
      );
      return;
    }

    final payload = _last ??
        _payloadFromDetails(_lastDetails) ??
        NdefPayload.text('NFC Box');

    final profile = TagProfile(
      id: 'emulated-${DateTime.now().millisecondsSinceEpoch}',
      label: 'Emulated ${_lastDetails?['uid'] ?? 'tag'}',
      payload: payload,
      updatedAt: DateTime.now(),
      isVirtual: true,
    );

    final result = await ref.read(nfcRepositoryProvider).emulate(profile);
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;
    if (result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('HCE emulation active — hold device near reader')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Emulation failed: ${result.message}')),
      );
    }
  }

  Future<void> _stopEmulation() async {
    final result = await ref.read(nfcRepositoryProvider).stopEmulation();
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.isSuccess
            ? 'HCE emulation stopped'
            : 'Stop emulation failed: ${result.message}'),
      ),
    );
  }

  Future<void> _saveCurrentProfile() async {
    final payload = _last;
    if (payload == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Scan a tag first to save a profile')),
      );
      return;
    }
    final labelController = TextEditingController(
      text: 'Tag ${_lastDetails?['uid'] ?? ''}'.trim(),
    );
    final label = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save Tag Profile'),
        content: TextField(
          controller: labelController,
          decoration: const InputDecoration(labelText: 'Profile name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(labelController.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    labelController.dispose();
    if (label == null || label.isEmpty) return;

    final profile = TagProfile(
      id: 'profile-${DateTime.now().millisecondsSinceEpoch}',
      label: label,
      payload: payload,
      updatedAt: DateTime.now(),
    );
    await ref.read(nfcRepositoryProvider).saveProfile(profile);
    ref.invalidate(nfcProfilesProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved profile "$label"')),
    );
  }

  Future<void> _formatTag() async {
    setState(() {
      _busy = true;
      _status = 'Hold a tag near the device to format/erase NDEF...';
    });
    final result = await ref.read(nfcRepositoryProvider).formatTag();
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = result.isSuccess
          ? 'Tag formatted / erased.'
          : 'Format failed: ${result.message}';
    });
  }

  Future<void> _lockTagReadOnly() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Lock Tag Read-Only?'),
        content: const Text(
          'This action is permanent on most NFC tags and cannot be undone. '
          'The tag will no longer be writable.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Lock Permanently'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() {
      _busy = true;
      _status = 'Hold a tag near the device to lock read-only...';
    });
    final result = await ref.read(nfcRepositoryProvider).lockTagReadOnly();
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = result.isSuccess
          ? 'Tag locked as read-only.'
          : 'Lock failed: ${result.message}';
    });
  }

  Future<void> _showInjectNdefDialog() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Inject NDEF Text'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'NDEF text record',
            hintText: 'Enter text to write',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Write'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.isEmpty) return;

    setState(() {
      _busy = true;
      _status = 'Hold a tag near the device to write NDEF text...';
    });
    final result = await ref
        .read(nfcRepositoryProvider)
        .writePayload(NdefPayload.text(text));
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = result.isSuccess
          ? 'NDEF text injected successfully.'
          : 'NDEF inject failed: ${result.message}';
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.isSuccess
            ? 'NDEF write request sent'
            : 'NDEF inject failed: ${result.message}'),
      ),
    );
  }

  Future<void> _cloneTag() async {
    final toWrite = _last;
    if (toWrite == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No read payload to clone')));
      return;
    }

    setState(() {
      _status = 'Ready: present destination tag to clone';
      _busy = true;
    });

    if (toWrite.type == NdefPayloadType.custom &&
        toWrite.data.containsKey('tagId') &&
        _lastDetails != null) {
      final rawBlocks = (_lastDetails!['memoryBlocks'] as List?)
              ?.whereType<Map<String, Object?>>()
              .where((b) => b['block'] is int && b['hex'] is String)
              .where((b) {
            final blockIndex = b['block'] as int;
            return blockIndex % 4 != 3;
          }).toList() ??
          [];

      if (rawBlocks.isEmpty) {
        setState(() {
          _busy = false;
          _status = 'No memory blocks available to clone';
        });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Clone failed: no MifareClassic memory read data')));
        return;
      }

      bool allCopied = true;
      String? firstError;
      for (final block in rawBlocks) {
        final int blockIndex = block['block'] as int;
        final String hex = block['hex'] as String;
        final data = Uint8List.fromList(
          List<int>.generate(hex.length ~/ 2, (i) {
            return int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
          }),
        );

        final blockResult = await ref
            .read(nfcRepositoryProvider)
            .writeMifareClassicBlock(blockIndex, data);
        if (!blockResult.isSuccess) {
          allCopied = false;
          firstError =
              'Block $blockIndex write failed (${blockResult.message ?? 'unknown'})';
          break;
        }
      }

      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = allCopied
            ? 'Clone successful: memory blocks copied'
            : 'Clone failed: $firstError';
      });

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(allCopied
            ? 'Cloned raw tag blocks successfully'
            : 'Clone failed: $firstError'),
      ));
      return;
    }

    final result = await ref.read(nfcRepositoryProvider).writePayload(toWrite);
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;

    setState(() {
      _busy = false;
      _status = result.isSuccess
          ? 'Clone successful: last payload written'
          : 'Clone failed: ${result.message}';
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.isSuccess
            ? 'Cloned last read payload'
            : 'Clone payload failed: ${result.message}'),
      ),
    );
  }

  void _copyValue(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied to clipboard')),
    );
  }

  Widget _buildValidationChip(
      BuildContext context, String label, bool passed) {
    final scheme = Theme.of(context).colorScheme;
    return Chip(
      avatar: Icon(
        passed ? Icons.check_circle : Icons.cancel,
        size: 16,
        color: passed ? scheme.primary : scheme.onSurfaceVariant,
      ),
      label: Text(label),
      backgroundColor: passed
          ? scheme.primaryContainer.withValues(alpha: 0.5)
          : scheme.surfaceContainerHighest,
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    final capability = ref.watch(nfcCapabilityProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final ndefMap = _lastDetails?['ndef'] as Map?;
    final ndefRecords = (ndefMap?['ndefRecords'] as List?) ?? [];
    final memoryBlocks = (_lastDetails?['memoryBlocks'] as List?) ?? [];
    final validations = (_lastDetails?['validations'] as Map?) ?? {};
    final techList = (_lastDetails?['techList'] as List? ?? []).cast<Object?>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Chip(
              label: Text(capability.platform.toUpperCase()),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Card(
            color: _busy
                ? scheme.primaryContainer.withValues(alpha: 0.55)
                : scheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _busy ? Icons.sensors : Icons.nfc,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _status,
                          style: textTheme.titleSmall,
                        ),
                      ),
                      if (_busy)
                        TextButton(
                          onPressed: _cancelScan,
                          child: const Text('Cancel'),
                        ),
                    ],
                  ),
                  if (_busy) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_lastDetails == null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 28),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 34,
                      backgroundColor: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                      child: const Icon(Icons.nfc, size: 34),
                    ),
                    const SizedBox(height: 16),
                    Text('Ready to Inspect a Tag',
                        style: textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(
                      'Step 1: Scan source tag\nStep 2: Clone, emulate, or save as a profile',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Capabilities: ${capability.describe()}',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('Tag Identity', style: textTheme.titleMedium),
                        const Spacer(),
                        Chip(
                          label: Text(
                              '${_lastDetails!['tagType'] ?? 'unknown'}'),
                          backgroundColor: scheme.secondaryContainer,
                          side: BorderSide.none,
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            'UID: ${_lastDetails!['uid'] ?? 'unknown'}',
                            style: monospaceTextStyle,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy, size: 18),
                          tooltip: 'Copy UID',
                          onPressed: () => _copyValue(
                            'UID',
                            '${_lastDetails!['uid'] ?? ''}',
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            'EPC: ${_lastDetails!['epc'] ?? 'none'}',
                            style: monospaceTextStyle,
                          ),
                        ),
                        if ((_lastDetails!['epc']?.toString() ?? '')
                            .isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.copy, size: 18),
                            tooltip: 'Copy EPC',
                            onPressed: () => _copyValue(
                              'EPC',
                              '${_lastDetails!['epc'] ?? ''}',
                            ),
                          ),
                      ],
                    ),
                    if (techList.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: techList
                            .map((t) => Chip(
                                  label: Text(
                                    t.toString().split('.').last,
                                    style: textTheme.labelSmall,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ))
                            .toList(),
                      ),
                    ],
                    const Divider(height: 24),
                    Text('Protocol Validation', style: textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildValidationChip(
                            context, 'ISO14443', validations['ISO14443'] == true),
                        _buildValidationChip(
                            context, 'ISO15693', validations['ISO15693'] == true),
                        _buildValidationChip(context, 'ISO18000-6C',
                            validations['ISO18000-6C'] == true),
                        _buildValidationChip(context, 'NFC Forum',
                            validations['NFCForum'] == true),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('NDEF Records', style: textTheme.titleMedium),
                    if (ndefMap?['maxSize'] != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Chip(
                            label: Text('${ndefMap!['maxSize']} bytes max'),
                            visualDensity: VisualDensity.compact,
                          ),
                          Chip(
                            label: Text(ndefMap['isWritable'] == true
                                ? 'Writable'
                                : 'Read-Only'),
                            visualDensity: VisualDensity.compact,
                          ),
                          Chip(
                            label: Text(ndefMap['canMakeReadOnly'] == true
                                ? 'Lockable'
                                : 'Not Lockable'),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    if (ndefRecords.isEmpty)
                      Text(
                        'No NDEF records found on this tag.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    else
                      ...ndefRecords.map((record) {
                        if (record is Map<String, Object?>) {
                          final value =
                              '${record['interpreted'] ?? record['payloadHex'] ?? ''}';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.article_outlined),
                            title: Text(value),
                            subtitle:
                                Text('${record['tnf']} • ${record['type']}'),
                            trailing: IconButton(
                              icon: const Icon(Icons.copy, size: 18),
                              tooltip: 'Copy payload',
                              onPressed: () => _copyValue('Payload', value),
                            ),
                          );
                        }
                        return Text(record.toString());
                      }),
                  ],
                ),
              ),
            ),
            if (memoryBlocks.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  title: Text(
                    'Memory Blocks (${memoryBlocks.length})',
                    style: textTheme.titleSmall,
                  ),
                  subtitle: const Text('MIFARE Classic sector data'),
                  childrenPadding:
                      const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: memoryBlocks.map((block) {
                    if (block is Map<String, Object?>) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 64,
                              child: Text(
                                'Blk ${block['block']}',
                                style: monospaceTextStyle.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Expanded(
                              child: SelectableText(
                                '${block['hex'] ?? block['error'] ?? ''}\n${block['text'] ?? ''}',
                                style: monospaceTextStyle.copyWith(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return Text(block.toString());
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tag Actions', style: textTheme.titleMedium),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          key: const ValueKey('cloneTagButton'),
                          onPressed: _busy ? null : _cloneTag,
                          icon: const Icon(Icons.copy),
                          label: const Text('Clone Tag'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _busy ? null : _emulateLastTag,
                          icon: const Icon(Icons.repeat),
                          label: const Text('Emulate Tag'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _showInjectNdefDialog,
                          icon: const Icon(Icons.edit),
                          label: const Text('Inject NDEF'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _saveCurrentProfile,
                          icon: const Icon(Icons.bookmark_add),
                          label: const Text('Save Profile'),
                        ),
                        if (capability.canEmulate)
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _stopEmulation,
                            icon: const Icon(Icons.stop),
                            label: const Text('Stop HCE'),
                          ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _formatTag,
                          icon: const Icon(Icons.cleaning_services),
                          label: const Text('Format / Erase'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _lockTagReadOnly,
                          icon: const Icon(Icons.lock),
                          label: const Text('Lock Read-Only'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            key: const ValueKey('scanButton'),
            onPressed: _busy ? null : _scan,
            icon: const Icon(Icons.nfc),
            label: Text(_busy ? 'Waiting for tag...' : 'Scan NFC Tag'),
          ),
        ),
      ),
    );
  }
}
