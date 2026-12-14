import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:data/data.dart';
import 'package:core/core.dart';

class WritePage extends ConsumerStatefulWidget {
  const WritePage({super.key});

  @override
  ConsumerState<WritePage> createState() => _WritePageState();
}

class _WritePageState extends ConsumerState<WritePage> {
  final _controller = TextEditingController();
  bool _isWriting = false;
  String? _status;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _write() async {
    setState(() {
      _isWriting = true;
      _status = 'Tap a tag to write (NDEF)...';
    });
    final repo = ref.read(nfcRepositoryProvider);
    final payload = NdefPayload.text(_controller.text);
    final result = await repo.writePayload(payload);
    setState(() {
      _isWriting = false;
      _status = result.isSuccess ? 'Written NDEF successfully.' : 'NDEF write failed: ${result.message}';
    });
  }

  Future<void> _writeMifareClassicRaw() async {
    final text = _controller.text;
    final bytes = utf8.encode(text);
    if (bytes.length > 16) {
      setState(() {
        _status = 'MifareClassic raw write supports max 16 bytes (single block).';
      });
      return;
    }

    setState(() {
      _isWriting = true;
      _status = 'Tap a MifareClassic tag to write raw block...';
    });

    final repo = ref.read(nfcRepositoryProvider);
    final blockData = Uint8List(16);
    blockData.setRange(0, bytes.length, bytes);

    final result = await repo.writeMifareClassicBlock(4, blockData);
    setState(() {
      _isWriting = false;
      _status = result.isSuccess
          ? 'MifareClassic raw write success (block 4).'
          : 'MifareClassic write failed: ${result.message}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final capability = ref.watch(nfcCapabilityProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Write')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            children: [
              TextField(
                controller: _controller,
                decoration: const InputDecoration(
                  labelText: 'Text payload',
                  hintText: 'Hello NFC',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _isWriting ? null : _write,
                icon: const Icon(Icons.save),
                label: Text(_isWriting ? 'Waiting...' : 'Write to tag'),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.orangeAccent,
                ),
                onPressed: _isWriting ? null : _writeMifareClassicRaw,
                icon: const Icon(Icons.memory),
                label: Text(_isWriting
                    ? 'Waiting...'
                    : 'Write MifareClassic raw block 4'),
              ),
              const SizedBox(height: 12),
              if (_status != null) Text(_status!),
              const SizedBox(height: 12),
              Text('Emulation: ${capability.canEmulate ? "available (Android only)" : "not available"}'),
            ],
          ),
        ),
      ),
    );
  }
}
