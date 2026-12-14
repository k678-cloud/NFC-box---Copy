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
        return AlertDialog(
          title: const Text('New Automation'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _labelController,
                  decoration: const InputDecoration(labelText: 'Label'),
                ),
                const SizedBox(height: 8),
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
                            child: Text(type.name),
                          ))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _selectedType = value;
                      });
                    }
                  },
                  decoration: const InputDecoration(labelText: 'Action Type'),
                ),
                const SizedBox(height: 8),
                if (_selectedType == ActionType.nfcNdefWrite) ...[
                  TextField(
                    controller: _textController,
                    decoration:
                        const InputDecoration(labelText: 'NDEF text payload'),
                  ),
                ],
                if (_selectedType == ActionType.nfcMifareClassicWrite) ...[
                  TextField(
                    controller: _hexController,
                    decoration: const InputDecoration(
                      labelText: 'Block data (hex, 32 chars)',
                    ),
                  ),
                  TextField(
                    controller: _blockIndexController,
                    decoration: const InputDecoration(labelText: 'Block index'),
                    keyboardType: TextInputType.number,
                  ),
                ],
                if (_selectedType == ActionType.nfcEmulate) ...[
                  TextField(
                    controller: _profileController,
                    decoration: const InputDecoration(labelText: 'Profile ID'),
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
  }

  Future<void> _runAutomation(ActionSequence automation) async {
    final repo = ref.read(nfcRepositoryProvider);
    final result = await repo.runAutomation(automation);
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

  Future<void> _deleteAutomation(String id) async {
    final repo = ref.read(nfcRepositoryProvider);
    final result = await repo.removeAutomation(id);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Automations')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _actions.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child:
                      Text('No automations yet. Add one using the + button.'),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _actions.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, index) {
                    final action = _actions[index];
                    return ListTile(
                      title: Text(action.label),
                      subtitle: Text('Updated ${action.updatedAt.toLocal()}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: () => _runAutomation(action),
                            icon: const Icon(Icons.play_arrow),
                            tooltip: 'Run',
                          ),
                          IconButton(
                            onPressed: () => _deleteAutomation(action.id),
                            icon: const Icon(Icons.delete),
                            tooltip: 'Delete',
                          ),
                        ],
                      ),
                    );
                  },
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showCreateDialog,
        tooltip: 'Create automation',
        child: const Icon(Icons.add),
      ),
    );
  }
}
