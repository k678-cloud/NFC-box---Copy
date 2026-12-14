import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:core/core.dart';
import 'package:data/data.dart';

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
  final _injectNdefController = TextEditingController();

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _status = 'Hold a tag near the device...';
    });
    final detailsResult =
        await ref.read(nfcRepositoryProvider).readTagDetails();
    final result = await ref.read(nfcRepositoryProvider).readTag();

    if (detailsResult.isSuccess) {
      _lastDetails = detailsResult.data;
      final tagType = _lastDetails?['tagType'] ?? 'unknown';
      _status = 'Read successful ($tagType)';
    }

    if (result.isSuccess) {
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
          _status =
              'Read successful (${triggered.length} automation(s) executed)';
        }
      }
    }

    setState(() {
      _busy = false;
      _status = detailsResult.isSuccess
          ? _status
          : 'Failed: ${detailsResult.message}';

      if (result.isSuccess) {
        final payload = result.data;
        final isMetadataOnly = payload?.type == NdefPayloadType.custom &&
            payload?.data.containsKey('tagId') == true;

        _last = payload;
        if (isMetadataOnly) {
          _status =
              'Read non-NDEF tag; clone will try MifareClassic memory block copy';
        }
      } else {
        _last = null;
      }
    });
  }

  Future<void> _emulateLastTag() async {
    if (_lastDetails == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No tag data available to emulate')),
      );
      return;
    }

    final ndef = _lastDetails?['ndef'] as Map<String, Object?>?;
    final parsed = ndef != null && ndef['hasNdef'] == true
        ? ndef['ndefRecords'] as List<dynamic>? ?? []
        : [];
    NdefPayload payload = NdefPayload.custom({'source': 'emulated'});

    if (parsed.isNotEmpty && parsed.first is Map<String, Object?>) {
      final first = parsed.first as Map<String, Object?>;
      if (first['interpreted'] is String) {
        payload = NdefPayload.custom({'payload': first['interpreted']});
      }
    }

    final profile = TagProfile(
      id: 'emulated-${DateTime.now().millisecondsSinceEpoch}',
      label: 'Emulated ${_lastDetails?['uid'] ?? 'tag'}',
      payload: payload,
      updatedAt: DateTime.now(),
      isVirtual: true,
    );

    final result = await ref.read(nfcRepositoryProvider).emulate(profile);
    if (result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Emulation triggered (stub)')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Emulation failed: ${result.message}')),
      );
    }
  }

  Future<void> _injectNdef() async {
    final text = _injectNdefController.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('NDEF text required')));
      return;
    }
    final result = await ref
        .read(nfcRepositoryProvider)
        .writePayload(NdefPayload.text(text));

    if (result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('NDEF write request sent')));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('NDEF inject failed: ${result.message}')),
      );
    }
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
      // Non-NDEF tag cloned via MifareClassic block copy if available.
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

  @override
  Widget build(BuildContext context) {
    final capability = ref.watch(nfcCapabilityProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Scan')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_status, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Text('Step 1: Scan source tag',
                  style: Theme.of(context).textTheme.bodyMedium),
              Text('Step 2: Tap Clone Tag, then scan destination tag',
                  style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 8),
              Text(
                'Device capabilities: ${capability.describe()}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              if (_lastDetails != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Tag type: ${_lastDetails!['tagType'] ?? 'unknown'}',
                            style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text('UID: ${_lastDetails!['uid'] ?? 'unknown'}'),
                        Text('EPC: ${_lastDetails!['epc'] ?? 'none'}'),
                        Text(
                            'Tech: ${(_lastDetails!['techList'] as List? ?? []).join(', ')}'),
                        const SizedBox(height: 8),
                        Text('Validation:',
                            style: Theme.of(context).textTheme.bodyMedium),
                        Text(
                            'ISO14443: ${(_lastDetails!['validations'] as Map?)?['ISO14443'] == true ? 'ok' : 'no'}'),
                        Text(
                            'ISO15693: ${(_lastDetails!['validations'] as Map?)?['ISO15693'] == true ? 'ok' : 'no'}'),
                        Text(
                            'ISO18000-6C: ${(_lastDetails!['validations'] as Map?)?['ISO18000-6C'] == true ? 'ok' : 'no'}'),
                        Text(
                            'NFC Forum: ${(_lastDetails!['validations'] as Map?)?['NFCForum'] == true ? 'ok' : 'no'}'),
                        const SizedBox(height: 8),
                        Text('Memory blocks',
                            style: Theme.of(context).textTheme.bodyMedium),
                        ...(((_lastDetails!['memoryBlocks'] as List?) ?? [])
                            .map((block) {
                          if (block is Map<String, Object?>) {
                            return Text(
                                'Block ${block['block']}: ${block['hex'] ?? ''} (${block['text'] ?? ''})');
                          }
                          return Text(block.toString());
                        })),
                        const SizedBox(height: 8),
                        Text('NDEF records',
                            style: Theme.of(context).textTheme.bodyMedium),
                        ...(((_lastDetails!['ndef'] as Map?)?['ndefRecords']
                                    as List?) ??
                                [])
                            .map((record) {
                          if (record is Map<String, Object?>) {
                            return Text(
                                '• ${record['tnf']} ${record['type']}: ${record['interpreted'] ?? record['payloadHex']}');
                          }
                          return Text(record.toString());
                        }),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _injectNdefController,
                decoration: const InputDecoration(
                    labelText: 'Edit/inject NDEF text record'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _injectNdef,
                      icon: const Icon(Icons.edit),
                      label: const Text('Inject NDEF'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _emulateLastTag,
                      icon: const Icon(Icons.repeat),
                      label: const Text('Emulate Tag'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('cloneTagButton'),
                      onPressed: _busy ? null : _cloneTag,
                      icon: const Icon(Icons.copy),
                      label: const Text('Clone Tag'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('scanButton'),
                onPressed: _busy ? null : _scan,
                icon: const Icon(Icons.nfc),
                label: Text(_busy ? 'Waiting...' : 'Scan'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
