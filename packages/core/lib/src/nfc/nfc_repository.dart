import 'dart:typed_data';

import '../models/capability.dart';
import '../models/history_entry.dart';
import '../models/ndef_payload.dart';
import '../models/tag_profile.dart';
import '../models/action_sequence.dart';
import '../utils/result.dart';

abstract class NfcRepository {
  Capability get capability;

  Future<Result<NdefPayload>> readTag();
  Future<Result<Map<String, Object?>>> readTagDetails();
  Future<Result<void>> writePayload(NdefPayload payload);

  Future<Result<String>> readMifareClassicBlock(
    int blockIndex, {
    Uint8List? keyA,
    Uint8List? keyB,
  });

  Future<Result<void>> writeMifareClassicBlock(
    int blockIndex,
    Uint8List blockData, {
    Uint8List? keyA,
    Uint8List? keyB,
  });

  Future<Result<void>> emulate(TagProfile profile);
  Future<Result<void>> stopEmulation();
  Future<Result<void>> formatTag();
  Future<Result<void>> lockTagReadOnly();
  Future<void> beginForegroundSession();
  Future<void> stopSession();

  Future<List<TagProfile>> listProfiles();
  Future<void> saveProfile(TagProfile profile);
  Future<void> deleteProfile(String id);

  Future<List<HistoryEntry>> history();

  Future<Result<List<ActionSequence>>> listActions();
  Future<Result<void>> addAutomation(ActionSequence sequence);
  Future<Result<void>> removeAutomation(String id);
  Future<Result<void>> runAutomation(ActionSequence sequence);

  Future<void> exportBackup();
  Future<void> importBackup();
  Future<void> eraseAll();
}
