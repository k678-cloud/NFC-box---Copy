// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:core/core.dart';
import 'package:data/data.dart';

import 'package:nfc_box/app.dart';

class _FakeNfcRepository implements NfcRepository {
  bool runAutomationCalled = false;
  NdefPayload? lastWrittenPayload;

  @override
  Capability get capability => const Capability(
      platform: 'test', canRead: true, canWrite: true, canEmulate: true);

  @override
  Future<void> beginForegroundSession() async {}

  @override
  Future<void> eraseAll() async {}

  @override
  Future<void> exportBackup() async {}

  @override
  Future<Result<void>> emulate(TagProfile profile) async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> stopEmulation() async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> formatTag() async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> lockTagReadOnly() async {
    return Result.success(null);
  }

  @override
  Future<List<TagProfile>> listProfiles() async => [];

  @override
  Future<void> saveProfile(TagProfile profile) async {}

  @override
  Future<void> deleteProfile(String id) async {}

  @override
  Future<void> importBackup() async {}

  @override
  Future<Result<NdefPayload>> readTag() async =>
      Result.success(NdefPayload.text('hello'));

  @override
  Future<Result<Map<String, Object?>>> readTagDetails() async =>
      Result.success({
        'tagType': 'NFC',
        'uid': '0123456789AB',
        'epc': 'EPC123456',
        'techList': ['android.nfc.tech.NfcA'],
        'validations': {
          'ISO14443': true,
          'ISO15693': false,
          'ISO18000-6C': false,
          'NFCForum': true,
        },
        'memoryBlocks': [
          {
            'block': 4,
            'hex': '48656c6c6f0000000000000000000000',
            'text': 'Hello'
          },
        ],
        'ndef': {
          'hasNdef': true,
          'ndefRecords': [
            {'tnf': 'wellKnown', 'type': 'T', 'interpreted': 'hello'},
          ],
        },
      });

  @override
  Future<Result<String>> readMifareClassicBlock(int blockIndex,
      {Uint8List? keyA, Uint8List? keyB}) async {
    return Result.failure('unsupported');
  }

  @override
  Future<Result<void>> writeMifareClassicBlock(
      int blockIndex, Uint8List blockData,
      {Uint8List? keyA, Uint8List? keyB}) async {
    return Result.failure('unsupported');
  }

  @override
  Future<List<HistoryEntry>> history() async => [];

  @override
  Future<Result<List<ActionSequence>>> listActions() async => Result.success([
        ActionSequence(
          id: 'a1',
          label: 'Auto read',
          steps: const [ActionStep(type: ActionType.nfcRead)],
          updatedAt: DateTime.now(),
        ),
      ]);

  @override
  Future<Result<void>> addAutomation(ActionSequence sequence) async =>
      Result.success(null);

  @override
  Future<Result<void>> removeAutomation(String id) async =>
      Result.success(null);

  @override
  Future<Result<void>> runAutomation(ActionSequence sequence) async {
    runAutomationCalled = true;
    return Result.success(null);
  }

  @override
  Future<void> stopSession() async {}

  @override
  Future<Result<void>> writePayload(NdefPayload payload) async {
    lastWrittenPayload = payload;
    return Result.success(null);
  }
}

void main() {
  testWidgets('App renders navigation shell', (WidgetTester tester) async {
    final fakeRepo = _FakeNfcRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          nfcRepositoryProvider.overrideWithValue(fakeRepo),
          nfcCapabilityProvider.overrideWithValue(fakeRepo.capability),
        ],
        child: const NFCBoxApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
  });

  testWidgets('Scan page reads, shows details and runs automation',
      (WidgetTester tester) async {
    final fakeRepo = _FakeNfcRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          nfcRepositoryProvider.overrideWithValue(fakeRepo),
          nfcCapabilityProvider.overrideWithValue(fakeRepo.capability),
        ],
        child: const NFCBoxApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('scanButton')));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.textContaining('UID: 0123456789AB'), findsOneWidget);
    expect(find.textContaining('EPC: EPC123456'), findsOneWidget);
    expect(fakeRepo.runAutomationCalled, isTrue);
  });

  testWidgets('Scan page can write last read payload',
      (WidgetTester tester) async {
    final fakeRepo = _FakeNfcRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          nfcRepositoryProvider.overrideWithValue(fakeRepo),
          nfcCapabilityProvider.overrideWithValue(fakeRepo.capability),
        ],
        child: const NFCBoxApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('scanButton')));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(fakeRepo.lastWrittenPayload, isNull);

    await tester.ensureVisible(find.byKey(const ValueKey('cloneTagButton')));
    await tester.tap(find.byKey(const ValueKey('cloneTagButton')));
    await tester.pumpAndSettle();

    expect(fakeRepo.lastWrittenPayload, isNotNull);
    expect(fakeRepo.lastWrittenPayload?.summary(), equals('Text: hello'));
    expect(find.textContaining('Cloned last read payload'), findsOneWidget);
  });
}
