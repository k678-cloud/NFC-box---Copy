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
  NdefPayloadType _selectedType = NdefPayloadType.text;

  final _textController = TextEditingController();
  final _uriController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _emailSubjectController = TextEditingController();
  final _emailBodyController = TextEditingController();
  final _wifiSsidController = TextEditingController();
  final _wifiPasswordController = TextEditingController();
  String _wifiAuthType = 'WPA2';
  final _contactNameController = TextEditingController();
  final _contactPhoneController = TextEditingController();
  final _contactEmailController = TextEditingController();

  bool _isWriting = false;
  String? _status;

  static const _templates = [
    (NdefPayloadType.text, 'Text', Icons.notes),
    (NdefPayloadType.uri, 'URL', Icons.link),
    (NdefPayloadType.phone, 'Phone', Icons.phone),
    (NdefPayloadType.email, 'Email', Icons.email),
    (NdefPayloadType.wifi, 'Wi-Fi', Icons.wifi),
    (NdefPayloadType.contact, 'Contact', Icons.contact_page),
  ];

  @override
  void initState() {
    super.initState();
    for (final c in [
      _textController,
      _uriController,
      _phoneController,
      _emailController,
      _emailSubjectController,
      _emailBodyController,
      _wifiSsidController,
      _wifiPasswordController,
      _contactNameController,
      _contactPhoneController,
      _contactEmailController,
    ]) {
      c.addListener(_onInputChanged);
    }
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _textController.dispose();
    _uriController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _emailSubjectController.dispose();
    _emailBodyController.dispose();
    _wifiSsidController.dispose();
    _wifiPasswordController.dispose();
    _contactNameController.dispose();
    _contactPhoneController.dispose();
    _contactEmailController.dispose();
    super.dispose();
  }

  String? _validationError() {
    switch (_selectedType) {
      case NdefPayloadType.text:
        return _textController.text.isEmpty ? 'Enter text to write' : null;
      case NdefPayloadType.uri:
        return _uriController.text.trim().isEmpty ? 'Enter a URL or URI' : null;
      case NdefPayloadType.phone:
        return _phoneController.text.trim().isEmpty
            ? 'Enter a phone number'
            : null;
      case NdefPayloadType.email:
        return _emailController.text.trim().isEmpty
            ? 'Enter a recipient email'
            : null;
      case NdefPayloadType.wifi:
        return _wifiSsidController.text.trim().isEmpty
            ? 'Enter a Wi-Fi SSID'
            : null;
      case NdefPayloadType.contact:
        return _contactNameController.text.trim().isEmpty
            ? 'Enter a contact name'
            : null;
      case NdefPayloadType.custom:
        return null;
    }
  }

  int _estimatedByteSize(NdefPayload payload) {
    final encoded = utf8.encode(jsonEncode(payload.data));
    return encoded.length + 7; // approximate NDEF header overhead
  }

  IconData _iconForPayloadType(NdefPayloadType type) {
    switch (type) {
      case NdefPayloadType.text:
        return Icons.notes;
      case NdefPayloadType.uri:
        return Icons.link;
      case NdefPayloadType.phone:
        return Icons.phone;
      case NdefPayloadType.email:
        return Icons.email;
      case NdefPayloadType.wifi:
        return Icons.wifi;
      case NdefPayloadType.contact:
        return Icons.contact_page;
      case NdefPayloadType.custom:
        return Icons.code;
    }
  }

  NdefPayload _buildPayload() {
    switch (_selectedType) {
      case NdefPayloadType.text:
        return NdefPayload.text(_textController.text);
      case NdefPayloadType.uri:
        return NdefPayload.uri(_uriController.text.trim());
      case NdefPayloadType.phone:
        return NdefPayload.phone(_phoneController.text.trim());
      case NdefPayloadType.email:
        return NdefPayload.email(
          _emailController.text.trim(),
          subject: _emailSubjectController.text.trim().isEmpty
              ? null
              : _emailSubjectController.text.trim(),
          body: _emailBodyController.text.trim().isEmpty
              ? null
              : _emailBodyController.text.trim(),
        );
      case NdefPayloadType.wifi:
        return NdefPayload.wifi(
          ssid: _wifiSsidController.text.trim(),
          password: _wifiPasswordController.text,
          authType: _wifiAuthType,
        );
      case NdefPayloadType.contact:
        return NdefPayload.contact(
          name: _contactNameController.text.trim(),
          phone: _contactPhoneController.text.trim().isEmpty
              ? null
              : _contactPhoneController.text.trim(),
          email: _contactEmailController.text.trim().isEmpty
              ? null
              : _contactEmailController.text.trim(),
        );
      case NdefPayloadType.custom:
        return NdefPayload.text(_textController.text);
    }
  }

  Future<void> _write() async {
    final err = _validationError();
    if (err != null) {
      setState(() => _status = err);
      return;
    }
    setState(() {
      _isWriting = true;
      _status = 'Tap a tag to write (NDEF)...';
    });
    final repo = ref.read(nfcRepositoryProvider);
    final payload = _buildPayload();
    final result = await repo.writePayload(payload);
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;
    setState(() {
      _isWriting = false;
      _status = result.isSuccess
          ? 'Written NDEF (${payload.summary()}) successfully.'
          : 'NDEF write failed: ${result.message}';
    });
  }

  Future<void> _writeMifareClassicRaw() async {
    final text = _textController.text;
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
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;
    setState(() {
      _isWriting = false;
      _status = result.isSuccess
          ? 'MifareClassic raw write success (block 4).'
          : 'MifareClassic write failed: ${result.message}';
    });
  }

  Future<void> _saveAsProfile() async {
    final err = _validationError();
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    final payload = _buildPayload();
    final labelController = TextEditingController(text: payload.summary());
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

  Future<void> _writeProfile(TagProfile profile) async {
    setState(() {
      _isWriting = true;
      _status = 'Tap a tag to write "${profile.label}"...';
    });
    final result =
        await ref.read(nfcRepositoryProvider).writePayload(profile.payload);
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;
    setState(() {
      _isWriting = false;
      _status = result.isSuccess
          ? 'Written profile "${profile.label}" successfully.'
          : 'Write failed: ${result.message}';
    });
  }

  Future<void> _emulateProfile(TagProfile profile) async {
    final result = await ref.read(nfcRepositoryProvider).emulate(profile);
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.isSuccess
            ? 'HCE emulation active for "${profile.label}"'
            : 'Emulation failed: ${result.message}'),
      ),
    );
  }

  Future<void> _renameProfile(TagProfile profile) async {
    final controller = TextEditingController(text: profile.label);
    final nextLabel = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename Profile'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Profile name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (nextLabel == null || nextLabel.isEmpty) return;
    await ref.read(nfcRepositoryProvider).saveProfile(
          profile.copyWith(label: nextLabel, updatedAt: DateTime.now()),
        );
    ref.invalidate(nfcProfilesProvider);
  }

  Future<void> _deleteProfile(String id) async {
    await ref.read(nfcRepositoryProvider).deleteProfile(id);
    ref.invalidate(nfcProfilesProvider);
  }

  Widget _buildTemplateFields() {
    switch (_selectedType) {
      case NdefPayloadType.text:
        return TextField(
          controller: _textController,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(
            labelText: 'Text payload',
            hintText: 'Hello NFC',
          ),
        );
      case NdefPayloadType.uri:
        return TextField(
          controller: _uriController,
          decoration: const InputDecoration(
            labelText: 'URL / URI',
            hintText: 'https://example.com',
          ),
          keyboardType: TextInputType.url,
        );
      case NdefPayloadType.phone:
        return TextField(
          controller: _phoneController,
          decoration: const InputDecoration(
            labelText: 'Phone number',
            hintText: '+15551234567',
          ),
          keyboardType: TextInputType.phone,
        );
      case NdefPayloadType.email:
        return Column(
          children: [
            TextField(
              controller: _emailController,
              decoration: const InputDecoration(
                labelText: 'Recipient email',
                hintText: 'user@example.com',
              ),
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emailSubjectController,
              decoration: const InputDecoration(labelText: 'Subject (optional)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _emailBodyController,
              decoration: const InputDecoration(labelText: 'Body (optional)'),
            ),
          ],
        );
      case NdefPayloadType.wifi:
        return Column(
          children: [
            TextField(
              controller: _wifiSsidController,
              decoration: const InputDecoration(labelText: 'Wi-Fi SSID'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _wifiPasswordController,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _wifiAuthType,
              items: const ['WPA2', 'WPA', 'WEP', 'Open']
                  .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _wifiAuthType = v);
              },
              decoration: const InputDecoration(labelText: 'Security'),
            ),
          ],
        );
      case NdefPayloadType.contact:
        return Column(
          children: [
            TextField(
              controller: _contactNameController,
              decoration: const InputDecoration(labelText: 'Full name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contactPhoneController,
              decoration: const InputDecoration(labelText: 'Phone (optional)'),
              keyboardType: TextInputType.phone,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contactEmailController,
              decoration: const InputDecoration(labelText: 'Email (optional)'),
              keyboardType: TextInputType.emailAddress,
            ),
          ],
        );
      case NdefPayloadType.custom:
        return TextField(
          controller: _textController,
          decoration: const InputDecoration(labelText: 'Text payload'),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final capability = ref.watch(nfcCapabilityProvider);
    final profilesAsync = ref.watch(nfcProfilesProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final previewPayload = _buildPayload();
    final byteCount = _estimatedByteSize(previewPayload);
    final validationError = _validationError();

    return Scaffold(
      appBar: AppBar(title: const Text('Write')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Template', style: textTheme.titleSmall),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _templates.map((item) {
                final (type, label, icon) = item;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: Icon(icon, size: 18),
                    label: Text(label),
                    selected: _selectedType == type,
                    onSelected: (_) => setState(() => _selectedType = type),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text('Payload Details', style: textTheme.titleMedium),
                      const Spacer(),
                      Chip(
                        label: Text('~$byteCount B'),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildTemplateFields(),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed:
                              (_isWriting || validationError != null)
                                  ? null
                                  : _write,
                          icon: const Icon(Icons.save),
                          label: Text(_isWriting ? 'Waiting...' : 'Write to tag'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed:
                            (_isWriting || validationError != null)
                                ? null
                                : _saveAsProfile,
                        icon: const Icon(Icons.bookmark_add),
                        label: const Text('Save'),
                      ),
                    ],
                  ),
                  if (_status != null || _isWriting) ...[
                    const SizedBox(height: 12),
                    if (_isWriting) const LinearProgressIndicator(),
                    if (_status != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_status!, style: textTheme.bodyMedium),
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (_selectedType == NdefPayloadType.text) ...[
            const SizedBox(height: 12),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                leading: const Icon(Icons.memory),
                title: Text('Advanced: Raw MIFARE Classic Block',
                    style: textTheme.titleSmall),
                subtitle: const Text('Write up to 16 bytes directly to block 4'),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _isWriting ? null : _writeMifareClassicRaw,
                      icon: const Icon(Icons.memory),
                      label: Text(_isWriting
                          ? 'Waiting...'
                          : 'Write MifareClassic raw block 4'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Text('Saved Tag Profiles', style: textTheme.titleMedium),
              const Spacer(),
              Text(
                capability.canEmulate ? 'HCE ready' : 'Read/Write only',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          profilesAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Text('Failed to load profiles: $e'),
            data: (profiles) {
              if (profiles.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Icon(Icons.bookmarks_outlined,
                            size: 32, color: scheme.onSurfaceVariant),
                        const SizedBox(height: 8),
                        Text('No saved profiles yet',
                            style: textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text(
                          'Save a scanned tag or template above to reuse it later.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return Column(
                children: profiles
                    .map((profile) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            child: ListTile(
                              contentPadding: const EdgeInsets.fromLTRB(
                                  14, 6, 8, 6),
                              leading: CircleAvatar(
                                backgroundColor: scheme.secondaryContainer,
                                foregroundColor: scheme.onSecondaryContainer,
                                child: Icon(
                                    _iconForPayloadType(profile.payload.type),
                                    size: 20),
                              ),
                              title: Text(profile.label,
                                  style: textTheme.titleSmall),
                              subtitle: Text(profile.payload.summary()),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Write to tag',
                                    icon: const Icon(Icons.upload),
                                    onPressed: _isWriting
                                        ? null
                                        : () => _writeProfile(profile),
                                  ),
                                  if (capability.canEmulate)
                                    IconButton(
                                      tooltip: 'Emulate (HCE)',
                                      icon: const Icon(Icons.sim_card),
                                      onPressed: _isWriting
                                          ? null
                                          : () => _emulateProfile(profile),
                                    ),
                                  PopupMenuButton<String>(
                                    onSelected: (action) {
                                      if (action == 'rename') {
                                        _renameProfile(profile);
                                      } else if (action == 'delete') {
                                        _deleteProfile(profile.id);
                                      }
                                    },
                                    itemBuilder: (context) => const [
                                      PopupMenuItem(
                                        value: 'rename',
                                        child: Text('Rename'),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text('Delete'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}
