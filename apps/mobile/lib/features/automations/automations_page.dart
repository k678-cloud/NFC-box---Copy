import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:core/core.dart';
import 'package:data/data.dart';
import 'package:uuid/uuid.dart';

class AutomationsPage extends ConsumerStatefulWidget {
  const AutomationsPage({super.key});

  @override
  ConsumerState<AutomationsPage> createState() => _AutomationsPageState();
}

class _AutomationsPageState extends ConsumerState<AutomationsPage> {
  final _uuid = const Uuid();
  final _labelController = TextEditingController();
  final _textController = TextEditingController();
  final _hexController = TextEditingController();
  final _profileController = TextEditingController();
  final _blockIndexController = TextEditingController(text: '4');

  bool _loading = true;
  List<ActionSequence> _actions = [];
  ActionType _selectedType = ActionType.nfcRead;

  @override
  void initState() {
    super.initState();
    _refreshActions();
  }

  @override
  void dispose() {
    _labelController.dispose();
    _textController.dispose();
    _hexController.dispose();
    _profileController.dispose();
    _blockIndexController.dispose();
    super.dispose();
  }

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$month-$day $hh:$mm';
  }

  String _describeSequence(ActionSequence sequence) {
    if (sequence.steps.isEmpty) return 'No steps';
    final step = sequence.steps.first;
    switch (step.type) {
      case ActionType.nfcRead:
        return 'Trigger on NFC Read';
      case ActionType.nfcNdefWrite:
        final text = step.payload['text']?.toString() ?? '';
        return 'Write NDEF: ${text.isEmpty ? "(empty)" : text}';
      case ActionType.nfcMifareClassicWrite:
        final block = step.payload['blockIndex'] ?? 4;
        return 'Write MIFARE Classic block $block';
      case ActionType.nfcEmulate:
        final id = step.payload['profileId']?.toString() ?? '';
        return 'Emulate profile ${id.isEmpty ? "(none)" : id}';
      default:
        return step.type.name;
    }
  }

  IconData _iconForSequence(ActionSequence sequence) {
    if (sequence.steps.isEmpty) return Icons.auto_mode;
    switch (sequence.steps.first.type) {
      case ActionType.nfcRead:
        return Icons.nfc;
      case ActionType.nfcNdefWrite:
        return Icons.edit_note;
      case ActionType.nfcMifareClassicWrite:
        return Icons.memory;
      case ActionType.nfcEmulate:
        return Icons.sim_card;
      default:
        return Icons.auto_mode;
    }
  }

  String _actionTypeLabel(ActionType type) {
    switch (type) {
      case ActionType.nfcRead:
        return 'NFC Read Trigger';
      case ActionType.nfcNdefWrite:
        return 'Write NDEF Text';
      case ActionType.nfcMifareClassicWrite:
        return 'Write MIFARE Classic Block';
      case ActionType.nfcEmulate:
        return 'Emulate Profile (HCE)';
      default:
        return type.name;
    }
  }

  Future<void> _refreshActions() async {
    setState(() => _loading = true);
    final repo = ref.read(nfcRepositoryProvider);
    final result = await repo.listActions();
    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _actions = result.data ?? [];
        _loading = false;
      });
    } else {
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not load automations: ${result.message}'),
        ),
      );
    }
  }

  Future<void> _saveAutomation() async {
    final label = _labelController.text.trim();
    if (label.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Automation label required')));
      return;
    }

    final List<ActionStep> steps = [];
    switch (_selectedType) {
      case ActionType.nfcRead:
        steps.add(const ActionStep(type: ActionType.nfcRead));
        break;
      case ActionType.nfcEmulate:
        steps.add(ActionStep(
          type: ActionType.nfcEmulate,
          payload: {'profileId': _profileController.text.trim()},
        ));
        break;
      case ActionType.nfcNdefWrite:
        steps.add(ActionStep(
          type: ActionType.nfcNdefWrite,
          payload: {'text': _textController.text.trim()},
        ));
        break;
      case ActionType.nfcMifareClassicWrite:
        steps.add(ActionStep(
          type: ActionType.nfcMifareClassicWrite,
          payload: {
            'hex': _hexController.text.trim(),
            'blockIndex': int.tryParse(_blockIndexController.text.trim()) ?? 4,
          },
        ));
        break;
      default:
        steps.add(const ActionStep(type: ActionType.nfcRead));
    }

    final sequence = ActionSequence(
      id: _uuid.v4(),
      label: label,
      steps: steps,
      updatedAt: DateTime.now(),
    );

    final repo = ref.read(nfcRepositoryProvider);
    final result = await repo.addAutomation(sequence);
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;

    if (result.isSuccess) {
      Navigator.of(context).pop();
      await _refreshActions();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Automation saved.')));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save automation: ${result.message}')),
      );
    }
  }

  Future<void> _showCreateDialog() async {
    _labelController.text = '';
    _textController.text = '';
    _hexController.text = '';
    _profileController.text = '';
    _blockIndexController.text = '4';
    _selectedType = ActionType.nfcRead;

    await showDialog<void>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('New Automation'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: _labelController,
                      decoration: const InputDecoration(
                        labelText: 'Label',
                        hintText: 'e.g. Office tag action',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<ActionType>(
                      initialValue: _selectedType,
                      items: ActionType.values
                          .where((type) =>
                              type == ActionType.nfcRead ||
                              type == ActionType.nfcEmulate ||
                              type == ActionType.nfcNdefWrite ||
                              type == ActionType.nfcMifareClassicWrite)
                          .map((type) => DropdownMenuItem(
                                value: type,
                                child: Text(_actionTypeLabel(type)),
                              ))
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() {
                            _selectedType = value;
                          });
                        }
                      },
                      decoration:
                          const InputDecoration(labelText: 'Action Type'),
                    ),
                    const SizedBox(height: 12),
                    if (_selectedType == ActionType.nfcNdefWrite) ...[
                      TextField(
                        controller: _textController,
                        decoration: const InputDecoration(
                            labelText: 'NDEF text payload'),
                      ),
                    ],
                    if (_selectedType == ActionType.nfcMifareClassicWrite) ...[
                      TextField(
                        controller: _hexController,
                        decoration: const InputDecoration(
                          labelText: 'Block data (hex, 32 chars)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _blockIndexController,
                        decoration:
                            const InputDecoration(labelText: 'Block index'),
                        keyboardType: TextInputType.number,
                      ),
                    ],
                    if (_selectedType == ActionType.nfcEmulate) ...[
                      TextField(
                        controller: _profileController,
                        decoration:
                            const InputDecoration(labelText: 'Profile ID'),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: _saveAutomation,
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _runAutomation(ActionSequence automation) async {
    final repo = ref.read(nfcRepositoryProvider);
    final result = await repo.runAutomation(automation);
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;

    if (result.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Executed ${automation.label}')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text('Failed to execute ${automation.label}: ${result.message}'),
        ),
      );
    }
  }

  Future<void> _deleteAutomation(ActionSequence automation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Automation?'),
        content: Text('Remove "${automation.label}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final repo = ref.read(nfcRepositoryProvider);
    final result = await repo.removeAutomation(automation.id);
    ref.invalidate(nfcHistoryProvider);
    if (!mounted) return;

    if (result.isSuccess) {
      await _refreshActions();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete automation: ${result.message}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Automations')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _actions.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(
                          radius: 32,
                          backgroundColor: scheme.surfaceContainerHighest,
                          child: Icon(Icons.auto_mode,
                              size: 32, color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 16),
                        Text('No automations yet',
                            style: textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text(
                          'Create an NFC workflow using the + button below.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                  itemCount: _actions.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final action = _actions[index];
                    return Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        leading: CircleAvatar(
                          backgroundColor: scheme.primaryContainer,
                          foregroundColor: scheme.onPrimaryContainer,
                          child: Icon(_iconForSequence(action), size: 20),
                        ),
                        title: Text(action.label,
                            style: textTheme.titleSmall),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_describeSequence(action)),
                              const SizedBox(height: 2),
                              Text(
                                'Updated ${_formatTimestamp(action.updatedAt)}',
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              onPressed: () => _runAutomation(action),
                              icon: const Icon(Icons.play_arrow),
                              tooltip: 'Run',
                            ),
                            IconButton(
                              onPressed: () => _deleteAutomation(action),
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'Delete',
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreateDialog,
        icon: const Icon(Icons.add),
        label: const Text('New'),
      ),
    );
  }
}
