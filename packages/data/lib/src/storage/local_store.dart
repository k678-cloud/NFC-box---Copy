import 'dart:convert';
import 'dart:math';

import 'package:core/core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';

abstract class LocalStore {
  Future<void> saveProfile(TagProfile profile);
  Future<void> deleteProfile(String id);
  Future<List<TagProfile>> listProfiles();
  Future<void> logHistory(HistoryEntry entry);
  Future<List<HistoryEntry>> history();
  Future<void> saveActions(List<ActionSequence> actions);
  Future<List<ActionSequence>> listActions();
  Future<void> clear();
}

class HiveStore implements LocalStore {
  HiveStore._(this._profiles, this._history, this._actions);

  final Box<Map> _profiles;
  final Box<Map> _history;
  final Box<Map> _actions;

  static Future<HiveStore> create() async {
    await Hive.initFlutter();

    const secure = FlutterSecureStorage();
    var key = await secure.read(key: 'hive_key');
    key ??= _generateKey();
    await secure.write(key: 'hive_key', value: key);
    final cipher = HiveAesCipher(base64Url.decode(key));

    final profiles = await Hive.openBox<Map>('profiles', encryptionCipher: cipher);
    final history = await Hive.openBox<Map>('history', encryptionCipher: cipher);
    final actions = await Hive.openBox<Map>('actions', encryptionCipher: cipher);
    return HiveStore._(profiles, history, actions);
  }

  static String _generateKey() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(32, (_) => rnd.nextInt(256));
    return base64UrlEncode(bytes);
  }

  @override
  Future<void> saveProfile(TagProfile profile) async {
    await _profiles.put(profile.id, {
      'id': profile.id,
      'label': profile.label,
      'payload': {
        'type': profile.payload.type.index,
        'data': profile.payload.data,
      },
      'updatedAt': profile.updatedAt.millisecondsSinceEpoch,
      'isVirtual': profile.isVirtual,
    });
  }

  @override
  Future<void> deleteProfile(String id) async {
    await _profiles.delete(id);
  }

  @override
  Future<List<TagProfile>> listProfiles() async {
    final items = _profiles.values.map((v) => v.cast<String, Object?>()).toList();
    final profiles = items.map(_mapToProfile).toList();
    profiles.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return profiles;
  }

  @override
  Future<void> logHistory(HistoryEntry entry) async {
    await _history.put(entry.id, {
      'id': entry.id,
      'kind': entry.kind.index,
      'summary': entry.summary,
      'occurredAt': entry.occurredAt.millisecondsSinceEpoch,
    });
  }

  @override
  Future<List<HistoryEntry>> history() async {
    final items = _history.values.map((v) => v.cast<String, Object?>()).toList();
    final entries = items.map(_mapToHistory).toList();
    entries.sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    return entries;
  }

  @override
  Future<void> saveActions(List<ActionSequence> actions) async {
    for (final action in actions) {
      await _actions.put(action.id, {
        'id': action.id,
        'label': action.label,
        'steps': action.steps
            .map((s) => {
                  'type': s.type.index,
                  'payload': s.payload,
                })
            .toList(),
        'updatedAt': action.updatedAt.millisecondsSinceEpoch,
      });
    }
  }

  @override
  Future<List<ActionSequence>> listActions() async {
    final items = _actions.values.map((v) => v.cast<String, Object?>()).toList();
    final actions = items.map(_mapToAction).toList();
    actions.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return actions;
  }

  @override
  Future<void> clear() async {
    await _profiles.clear();
    await _history.clear();
    await _actions.clear();
  }

  TagProfile _mapToProfile(Map<String, Object?> map) {
    final payloadMap = (map['payload'] as Map?)?.cast<String, Object?>();
    final typeIndex = payloadMap?['type'] as int? ?? 0;
    final safeIndex = typeIndex.clamp(0, NdefPayloadType.values.length - 1);
    final payloadData =
        (payloadMap?['data'] as Map?)?.cast<String, Object?>() ??
            <String, Object?>{};
    final payload = NdefPayload(
      NdefPayloadType.values[safeIndex],
      payloadData,
    );
    return TagProfile(
      id: map['id'] as String,
      label: map['label'] as String? ?? 'Tag',
      payload: payload,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
          map['updatedAt'] as int? ?? DateTime.now().millisecondsSinceEpoch),
      isVirtual: map['isVirtual'] as bool? ?? false,
    );
  }

  HistoryEntry _mapToHistory(Map<String, Object?> map) {
    return HistoryEntry(
      id: map['id'] as String,
      kind: HistoryKind.values[map['kind'] as int? ?? 0],
      summary: map['summary'] as String? ?? '',
      occurredAt: DateTime.fromMillisecondsSinceEpoch(
          map['occurredAt'] as int? ?? DateTime.now().millisecondsSinceEpoch),
    );
  }

  ActionSequence _mapToAction(Map<String, Object?> map) {
    final steps = (map['steps'] as List? ?? [])
        .cast<Map>()
        .map((s) => ActionStep(
              type: ActionType.values[s['type'] as int? ?? 0],
              payload: (s['payload'] as Map?)?.cast<String, Object?>() ?? const {},
            ))
        .toList();
    return ActionSequence(
      id: map['id'] as String,
      label: map['label'] as String? ?? 'Automation',
      steps: steps,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
          map['updatedAt'] as int? ?? DateTime.now().millisecondsSinceEpoch),
    );
  }
}
