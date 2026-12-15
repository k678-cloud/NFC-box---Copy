// ignore_for_file: invalid_use_of_protected_member

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core/core.dart';
import 'package:flutter/services.dart';
import 'package:ndef_record/ndef_record.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_android.dart';
import 'package:nfc_manager/nfc_manager_ios.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../storage/local_store.dart';

class DeviceNfcRepository implements NfcRepository {
  DeviceNfcRepository({required LocalStore store}) : _store = store;

  final LocalStore _store;
  static const MethodChannel _hceChannel =
      MethodChannel('com.example.nfc_box/hce');
  static final Uint8List _kDefaultMifareKey =
      Uint8List.fromList(List.filled(6, 0xFF));
  final _uuid = const Uuid();

  Future<void> _recordHistory(HistoryKind kind, String summary) async {
    try {
      await _store.logHistory(
        HistoryEntry(
          id: _uuid.v4(),
          kind: kind,
          summary: summary,
          occurredAt: DateTime.now(),
        ),
      );
    } catch (_) {
      // ignore history failures
    }
  }

  @override
  Capability get capability => Capability(
        platform: Platform.isAndroid
            ? 'Android'
            : Platform.isIOS
                ? 'iOS'
                : 'unsupported',
        canRead: Platform.isAndroid || Platform.isIOS,
        canWrite: Platform.isAndroid || Platform.isIOS,
        canEmulate: Platform.isAndroid,
      );

  @override
  Future<Result<NdefPayload>> readTag() async {
    if (!(Platform.isAndroid || Platform.isIOS)) {
      return Result.failure('NFC not supported on this platform');
    }
    final availability = await NfcManager.instance.checkAvailability();
    if (availability != NfcAvailability.enabled) {
      return Result.failure('NFC is not available on this device');
    }

    final completer = Completer<Result<NdefPayload>>();

    await NfcManager.instance.startSession(
      pollingOptions: const {
        NfcPollingOption.iso14443,
        NfcPollingOption.iso15693,
        NfcPollingOption.iso18092,
      },
      onDiscovered: (tag) async {
        try {
          final message = await _readNdefMessageFromTag(tag);
          if (message?.records.isNotEmpty ?? false) {
            final payload = _decodeNdefMessage(message!);
            await _recordHistory(
                HistoryKind.read, 'Read NDEF payload: ${payload.summary()}');
            completer.complete(Result.success(payload));
          } else {
            final fallbackPayload = await _tagInfoToPayload(tag);
            if (fallbackPayload != null) {
              await _recordHistory(HistoryKind.read,
                  'Read non-NDEF tag (id=${fallbackPayload.data['tagId']}, tech=${fallbackPayload.data['techList']})');
              completer.complete(Result.success(fallbackPayload));
            } else {
              await _recordHistory(HistoryKind.read, 'Failed read: no payload');
              completer
                  .complete(Result.failure('No NDEF payload found on tag'));
            }
          }
        } catch (e, st) {
          print('READ FAIL: $e');
          print('READ STACK: $st');
          completer
              .complete(Result.failure('Failed to decode NDEF payload: $e'));
        } finally {
          await NfcManager.instance.stopSession();
        }
      },
      onSessionErrorIos: (error) {
        if (!completer.isCompleted) {
          completer.complete(
              Result.failure('iOS NFC session error: ${error.message}'));
        }
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        NfcManager.instance.stopSession();
        return Result.failure('Timed out waiting for tag');
      },
    );
  }

  @override
  Future<Result<Map<String, Object?>>> readTagDetails() async {
    if (!(Platform.isAndroid || Platform.isIOS)) {
      return Result.failure('NFC not supported on this platform');
    }

    final availability = await NfcManager.instance.checkAvailability();
    if (availability != NfcAvailability.enabled) {
      return Result.failure('NFC is not available on this device');
    }

    final completer = Completer<Result<Map<String, Object?>>>();

    await NfcManager.instance.startSession(
      pollingOptions: const {
        NfcPollingOption.iso14443,
        NfcPollingOption.iso15693,
        NfcPollingOption.iso18092,
      },
      onDiscovered: (tag) async {
        try {
          final message = await _readNdefMessageFromTag(tag);
          final ndefInfo = _buildNdefDetails(message);
          final tagInfo = await _buildTagDetails(tag, ndefInfo);
          final NdefPayload payload = (message?.records.isNotEmpty ?? false)
              ? _decodeNdefMessage(message!)
              : await _tagInfoToPayload(tag);
          tagInfo['payload'] = payload;

          await _recordHistory(
              HistoryKind.read, 'Scanned tag ${tagInfo['uid'] ?? 'unknown'}');
          completer.complete(Result.success(tagInfo));
        } catch (e, st) {
          print('DETAILS READ FAIL: $e');
          print('DETAILS READ STACK: $st');
          completer.complete(Result.failure('Failed to read tag details: $e'));
        } finally {
          await NfcManager.instance.stopSession();
        }
      },
      onSessionErrorIos: (error) {
        if (!completer.isCompleted) {
          completer.complete(
              Result.failure('iOS NFC session error: ${error.message}'));
        }
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        NfcManager.instance.stopSession();
        return Result.failure('Timed out waiting for tag');
      },
    );
  }

  Map<String, Object?> _buildNdefDetails(NdefMessage? message) {
    if (message == null || message.records.isEmpty) {
      return {
        'hasNdef': false,
        'ndefRecords': [],
      };
    }

    final records = <Map<String, Object?>>[];
    for (final record in message.records) {
      final recType = record.typeNameFormat.name;
      final payloadHex =
          record.payload.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final recordInfo = {
        'tnf': recType,
        'type': utf8.decode(record.type, allowMalformed: true),
        'typeHex':
            record.type.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        'idHex': record.identifier
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join(),
        'payloadHex': payloadHex,
        'payloadRaw': record.payload,
      };

      if (recType == TypeNameFormat.wellKnown.name &&
          record.type.length == 1 &&
          record.type[0] == 0x54) {
        recordInfo['interpreted'] = _decodeTextRecord(record.payload);
      } else if (recType == TypeNameFormat.wellKnown.name &&
          record.type.length == 1 &&
          record.type[0] == 0x55) {
        recordInfo['interpreted'] = _decodeUriRecord(record.payload);
      } else {
        recordInfo['interpreted'] =
            utf8.decode(record.payload, allowMalformed: true);
      }
      records.add(recordInfo);
    }

    return {
      'hasNdef': true,
      'ndefRecords': records,
      'recordCount': records.length,
    };
  }

  Future<Map<String, Object?>> _buildTagDetails(
      NfcTag tag, Map<String, Object?> ndefInfo) async {
    final dynamic raw = tag.data;
    String uidHex = '';
    String epcValue = '';
    List<String> techList = [];

    if (raw != null) {
      try {
        final dynamic idBytes = raw.id;
        if (idBytes is Uint8List) {
          uidHex =
              idBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        }
      } catch (_) {
        // ignore
      }
      try {
        final dynamic list = raw.techList;
        if (list is List) {
          techList = list.cast<String>().toList();
        }
      } catch (_) {
        // ignore
      }
      if (raw is Map && raw.containsKey('epc')) {
        epcValue = raw['epc']?.toString() ?? '';
      }
      if (epcValue.isEmpty && raw is Map && raw.containsKey('identifier')) {
        final idBytes = raw['identifier'];
        if (idBytes is Uint8List) {
          epcValue =
              idBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        }
      }
    }

    final tagType = _detectTagType(techList);
    final validations = <String, bool>{
      'ISO14443': techList.any((t) =>
          t.toLowerCase().contains('nfca') ||
          t.toLowerCase().contains('nfcb') ||
          t.toLowerCase().contains('mifare')),
      'ISO15693': techList.any((t) =>
          t.toLowerCase().contains('iso15693') ||
          t.toLowerCase().contains('nfcv')),
      'ISO18000-6C': techList.any((t) =>
          t.toLowerCase().contains('18000') ||
          t.toLowerCase().contains('uhf') ||
          t.toLowerCase().contains('6c')),
      'NFCForum': (ndefInfo['hasNdef'] as bool) == true,
    };

    final memoryBlocks = <Map<String, Object?>>[];

    try {
      final classic = MifareClassicAndroid.from(tag);
      if (classic != null) {
        final sectorIndex = _sectorIndexFromBlock(4);
        if (await _authenticateMifareClassic(
            classic, sectorIndex, _kDefaultMifareKey, _kDefaultMifareKey)) {
          for (int block = 4; block < 8; block++) {
            try {
              final data = await classic.readBlock(blockIndex: block);
              final hex =
                  data.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
              final text = utf8.decode(data, allowMalformed: true);
              memoryBlocks.add({'block': block, 'hex': hex, 'text': text});
            } catch (_) {
              memoryBlocks.add({'block': block, 'error': 'read_failed'});
            }
          }
        }
      }
    } catch (_) {
      // ignore
    }

    // Iso15693 / NfcV blocks may be present in raw data, but plugin support
    // for direct read may vary. We keep the raw tag info for UHF/HF.

    try {
      final ndefAndroid = NdefAndroid.from(tag);
      if (ndefAndroid != null) {
        ndefInfo['maxSize'] = ndefAndroid.maxSize;
        ndefInfo['isWritable'] = ndefAndroid.isWritable;
        ndefInfo['canMakeReadOnly'] = ndefAndroid.canMakeReadOnly;
      }
    } catch (_) {
      // ignore
    }

    return {
      'tagType': tagType,
      'uid': uidHex,
      'epc': epcValue,
      'techList': techList,
      'validations': validations,
      'memoryBlocks': memoryBlocks,
      'ndef': ndefInfo,
      'rawTag': raw is Map ? raw.cast<String, Object?>() : null,
    };
  }

  String _detectTagType(List<String> techList) {
    final lowerTech = techList.map((e) => e.toLowerCase()).toList();
    if (lowerTech.any(
        (t) => t.contains('18000') || t.contains('uhf') || t.contains('6c'))) {
      return 'UHF';
    }
    if (lowerTech.any((t) => t.contains('iso15693') || t.contains('nfcv'))) {
      return 'HF';
    }
    if (lowerTech.any((t) =>
        t.contains('nfca') ||
        t.contains('nfcb') ||
        t.contains('nfcf') ||
        t.contains('mifare') ||
        t.contains('iso14443'))) {
      return 'HF';
    }
    if (lowerTech.any((t) => t.contains('125khz') || t.contains('lf'))) {
      return 'LF';
    }
    return 'NFC';
  }

  @override
  Future<Result<void>> writePayload(NdefPayload payload) async {
    if (!(Platform.isAndroid || Platform.isIOS)) {
      return Result.failure('NFC not supported on this platform');
    }
    final availability = await NfcManager.instance.checkAvailability();
    if (availability != NfcAvailability.enabled) {
      return Result.failure('NFC is not available on this device');
    }

    final completer = Completer<Result<void>>();

    final messageResult = _encodeNdefMessage(payload);
    if (!messageResult.isSuccess) {
      return Result.failure(messageResult.message);
    }

    await NfcManager.instance.startSession(
      pollingOptions: const {
        NfcPollingOption.iso14443,
        NfcPollingOption.iso15693,
        NfcPollingOption.iso18092,
      },
      onDiscovered: (tag) async {
        String idHex = '';
        final dynamic rawTagData = tag.data;
        try {
          final dynamic idBytes = rawTagData?.id;
          if (idBytes is Uint8List) {
            idHex =
                idBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
          }
        } catch (_) {
          // ignore
        }

        try {
          NdefAndroid? ndefAndroid;
          NdefIos? ndefIos;
          NdefFormatableAndroid? ndefFormatable;

          try {
            ndefAndroid = NdefAndroid.from(tag);
          } catch (_) {
            ndefAndroid = null;
          }

          try {
            ndefIos = NdefIos.from(tag);
          } catch (_) {
            ndefIos = null;
          }

          try {
            ndefFormatable = NdefFormatableAndroid.from(tag);
          } catch (_) {
            ndefFormatable = null;
          }

          if (ndefAndroid == null &&
              ndefIos == null &&
              ndefFormatable == null) {
            completer.complete(Result.failure('Tag is not NDEF compatible'));
            return;
          }

          if (ndefAndroid != null) {
            await ndefAndroid.writeNdefMessage(messageResult.data!);
            await _recordHistory(HistoryKind.write,
                'Wrote NDEF payload to tag ${idHex.isNotEmpty ? idHex : '?'}');
            completer.complete(Result.success(null));
            return;
          }

          if (ndefIos != null) {
            await ndefIos.writeNdef(messageResult.data!);
            completer.complete(Result.success(null));
            return;
          }

          if (ndefFormatable != null) {
            try {
              await ndefFormatable.format(messageResult.data!);
              completer.complete(Result.success(null));
              return;
            } catch (formatError) {
              // Some tags expose NdefFormatable even when they already have NDEF.
              print('NdefFormatable format failed: $formatError');
              final retryAndroid = NdefAndroid.from(tag);
              if (retryAndroid != null && retryAndroid.isWritable) {
                print('Retrying write via NdefAndroid after format failure');
                await retryAndroid.writeNdefMessage(messageResult.data!);
                completer.complete(Result.success(null));
                return;
              }

              // Specific MifareClassic fallback: attempt raw block/chunked write.
              final classic = MifareClassicAndroid.from(tag);
              if (classic != null) {
                try {
                  final String text = payload.type == NdefPayloadType.text
                      ? payload.data['text'] as String? ?? ''
                      : payload.type == NdefPayloadType.uri
                          ? payload.data['uri'] as String? ?? ''
                          : jsonEncode(payload.data);
                  final bytes = utf8.encode(text);
                  const int sector1DataBlocks = 3; // blocks 4/5/6
                  final int maxBytes = sector1DataBlocks * 16;

                  if (bytes.length > maxBytes) {
                    final msg =
                        'Payload too long for MifareClassic fallback (max ${maxBytes} bytes).';
                    await _recordHistory(HistoryKind.write, msg);
                    completer.complete(Result.failure(msg));
                    return;
                  }

                  final sectorIndex = _sectorIndexFromBlock(4);
                  final auth = await _authenticateMifareClassic(
                    classic,
                    sectorIndex,
                    _kDefaultMifareKey,
                    _kDefaultMifareKey,
                  );
                  if (!auth) {
                    completer.complete(Result.failure(
                        'MifareClassic authentication failed for sector $sectorIndex'));
                    return;
                  }

                  final int blockCount = (bytes.length + 15) ~/ 16;
                  for (int i = 0; i < blockCount; i++) {
                    final blockIndex = 4 + i;
                    final data = Uint8List(16);
                    final start = i * 16;
                    final end = (start + 16).clamp(0, bytes.length);
                    data.setRange(0, end - start, bytes, start);
                    await classic.writeBlock(
                        blockIndex: blockIndex, data: data);
                  }

                  await _recordHistory(HistoryKind.write,
                      'Wrote MifareClassic blocks 4-${4 + blockCount - 1} for tag ${idHex.isNotEmpty ? idHex : '?'}');
                  completer.complete(Result.success(null));
                  return;
                } catch (e) {
                  final failMsg = 'MifareClassic raw write failed: $e';
                  await _recordHistory(HistoryKind.write, failMsg);
                  completer.complete(Result.failure(failMsg));
                  return;
                }
              }

              completer.complete(Result.failure(
                  'NdefFormatable.format failed: $formatError; NDEF write unavailable.'));
              return;
            }
          }

          // Shouldn't reach here, but if we do fail safe.
          completer.complete(Result.failure('Unable to write NDEF payload'));
        } catch (e, st) {
          print('WRITE FAIL: $e');
          print('WRITE STACK: $st');
          completer
              .complete(Result.failure('Failed to write NDEF payload: $e'));
        } finally {
          await NfcManager.instance.stopSession();
        }
      },
      onSessionErrorIos: (error) {
        if (!completer.isCompleted) {
          completer.complete(
              Result.failure('iOS NFC session error: ${error.message}'));
        }
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        NfcManager.instance.stopSession();
        return Result.failure('Timed out waiting for tag');
      },
    );
  }

  Future<NdefMessage?> _readNdefMessageFromTag(NfcTag tag) async {
    try {
      final ndefAndroid = NdefAndroid.from(tag);
      if (ndefAndroid != null) {
        return await ndefAndroid.getNdefMessage();
      }
    } catch (_) {
      // fall back when TagPigeon class from another internal library is passed
    }

    try {
      final ndefIos = NdefIos.from(tag);
      if (ndefIos != null) {
        return await ndefIos.readNdef();
      }
    } catch (_) {
      // fall back to dynamic property access.
    }

    try {
      final dynamic data = tag.data;
      if (data == null) return null;
      final dynamic ndef = data.ndef;
      if (ndef == null) return null;
      final dynamic cached = ndef.cachedNdefMessage;
      if (cached == null) return null;
      final records = (cached.records as List).cast<dynamic>();
      return NdefMessage(
        records: records
            .map<NdefRecord>(
              (r) => NdefRecord(
                typeNameFormat: TypeNameFormat.values
                    .byName((r.typeNameFormat as dynamic).name as String),
                type: (r.type as Uint8List),
                identifier: (r.identifier as Uint8List),
                payload: (r.payload as Uint8List),
              ),
            )
            .toList(),
      );
    } catch (_) {
      return null;
    }
  }

  NdefPayload _decodeNdefMessage(NdefMessage message) {
    final record = message.records.first;

    if (record.typeNameFormat == TypeNameFormat.wellKnown &&
        record.type.length == 1) {
      final typeByte = record.type[0];
      if (typeByte == 0x54) {
        final text = _decodeTextRecord(record.payload);
        return NdefPayload.text(text);
      }
      if (typeByte == 0x55) {
        final uri = _decodeUriRecord(record.payload);
        if (uri.startsWith('tel:')) {
          return NdefPayload.phone(uri.substring(4));
        }
        if (uri.startsWith('mailto:')) {
          return NdefPayload.email(uri.substring(7));
        }
        return NdefPayload.uri(uri);
      }
    }

    // Unknown or unsupported record type: preserve raw values as custom.
    return NdefPayload.custom({
      'tnf': record.typeNameFormat.name,
      'type': utf8.decode(record.type, allowMalformed: true),
      'payload': base64Encode(record.payload),
    });
  }

  String _decodeTextRecord(Uint8List payload) {
    if (payload.isEmpty) return '';
    final status = payload[0];
    final isUtf16 = (status & 0x80) != 0;
    final languageLength = status & 0x3F;

    if (payload.length < 1 + languageLength) return '';

    final textBytes = payload.sublist(1 + languageLength);
    if (isUtf16) {
      if (textBytes.length < 2) return '';
      // NDEF UTF-16 text uses big-endian by default.
      final codeUnits = <int>[];
      for (var i = 0; i + 1 < textBytes.length; i += 2) {
        codeUnits.add((textBytes[i] << 8) | textBytes[i + 1]);
      }
      return String.fromCharCodes(codeUnits);
    }

    return utf8.decode(textBytes, allowMalformed: true);
  }

  static const List<String> _uriPrefixTable = [
    '',
    'http://www.',
    'https://www.',
    'http://',
    'https://',
    'tel:',
    'mailto:',
    'ftp://anonymous:anonymous@',
    'ftp://ftp.',
    'ftps://',
    'sftp://',
    'smb://',
    'nfs://',
    'ftp://',
    'dav://',
    'news:',
    'telnet://',
    'imap:',
    'rtsp://',
    'urn:',
    'pop:',
    'sip:',
    'sips:',
    'tftp:',
    'btspp://',
    'btl2cap://',
    'btgoep://',
    'tcpobex://',
    'irdaobex://',
    'file://',
    'urn:epc:id:',
    'urn:epc:tag:',
    'urn:epc:pat:',
    'urn:epc:raw:',
    'urn:epc:',
    'urn:nfc:',
  ];

  String _decodeUriRecord(Uint8List payload) {
    if (payload.isEmpty) return '';
    final prefixCode = payload[0];
    final uriText = utf8.decode(payload.sublist(1), allowMalformed: true);
    final prefix =
        prefixCode < _uriPrefixTable.length ? _uriPrefixTable[prefixCode] : '';
    return '$prefix$uriText';
  }

  Future<NdefPayload> _tagInfoToPayload(NfcTag tag) async {
    try {
      final dynamic raw = tag.data;
      String idHex = '';
      List<String> techList = [];
      Map<String, Object?> mifareInfo = {};

      if (raw != null) {
        try {
          final dynamic idBytes = raw.id;
          if (idBytes is Uint8List) {
            idHex =
                idBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
          }
        } catch (_) {
          // ignore
        }
        try {
          final dynamic list = raw.techList;
          if (list is List) {
            techList = list.cast<String>().toList();
          }
        } catch (_) {
          // ignore
        }
      }

      try {
        final classic = MifareClassicAndroid.from(tag);
        if (classic != null) {
          mifareInfo['type'] = classic.type.name;
          mifareInfo['blockCount'] = classic.blockCount;
          mifareInfo['sectorCount'] = classic.sectorCount;
          mifareInfo['size'] = classic.size;
          final keyA = Uint8List.fromList(List.filled(6, 0xFF));
          bool auth = await classic.authenticateSectorWithKeyA(
            sectorIndex: 1,
            key: keyA,
          );
          if (!auth) {
            auth = await classic.authenticateSectorWithKeyB(
              sectorIndex: 1,
              key: keyA,
            );
          }
          mifareInfo['sector1Authenticated'] = auth;
          if (auth) {
            try {
              final blockData = await classic.readBlock(blockIndex: 4);
              mifareInfo['sector1Block4'] = blockData
                  .map((b) => b.toRadixString(16).padLeft(2, '0'))
                  .join();
            } catch (_) {
              // ignore read failure
            }
          }
        }
      } catch (_) {
        // ignore / fallback
      }

      final payloadData = {
        'tagId': idHex,
        'techList': techList,
        'description': 'Non-NDEF tag or empty NDEF data',
      };
      if (mifareInfo.isNotEmpty) {
        payloadData['mifareClassic'] = mifareInfo;
      }

      return NdefPayload.custom(payloadData);
    } catch (e) {
      return NdefPayload.custom({
        'tagId': 'unknown',
        'error': e.toString(),
      });
    }
  }

  Result<NdefMessage> _encodeNdefMessage(NdefPayload payload) {
    try {
      final record = switch (payload.type) {
        NdefPayloadType.text => _textPayloadToRecord(payload),
        NdefPayloadType.uri => _uriPayloadToRecord(payload),
        NdefPayloadType.phone =>
          _uriPayloadToRecord(NdefPayload.uri('tel:${payload.data['number']}')),
        NdefPayloadType.email => _emailPayloadToRecord(payload),
        NdefPayloadType.wifi => _wifiPayloadToRecord(payload),
        NdefPayloadType.contact => _contactPayloadToRecord(payload),
        NdefPayloadType.custom => _textPayloadToRecord(NdefPayload.text(
            jsonEncode(payload.data, toEncodable: (x) => x.toString()))),
      };
      return Result.success(NdefMessage(records: [record]));
    } catch (e) {
      return Result.failure('Unable to encode NDEF message: $e');
    }
  }

  NdefRecord _emailPayloadToRecord(NdefPayload payload) {
    final email = (payload.data['email'] as String?) ?? '';
    final subject = (payload.data['subject'] as String?)?.trim() ?? '';
    final body = (payload.data['body'] as String?)?.trim() ?? '';
    final params = <String>[
      if (subject.isNotEmpty) 'subject=${Uri.encodeComponent(subject)}',
      if (body.isNotEmpty) 'body=${Uri.encodeComponent(body)}',
    ];
    final uri = params.isEmpty
        ? 'mailto:$email'
        : 'mailto:$email?${params.join('&')}';
    return _uriPayloadToRecord(NdefPayload.uri(uri));
  }

  NdefRecord _wifiPayloadToRecord(NdefPayload payload) {
    final ssid = (payload.data['ssid'] as String?) ?? '';
    final password = (payload.data['password'] as String?) ?? '';
    final authType = (payload.data['authType'] as String?) ?? 'WPA2';

    final int authCode = switch (authType.toUpperCase()) {
      'OPEN' || 'NONE' => 0x0001,
      'WEP' => 0x0002,
      'WPA' => 0x0002,
      'WPA2' || 'WPA/WPA2' => 0x0020,
      _ => 0x0020,
    };
    final int encCode = (authCode == 0x0001) ? 0x0001 : 0x0008; // None or AES

    final credential = BytesBuilder()
      ..add(_wscTlv(0x1026, Uint8List.fromList([0x01]))) // Network Index
      ..add(_wscTlv(0x1045, Uint8List.fromList(utf8.encode(ssid))))
      ..add(_wscTlv(0x1003, _uint16be(authCode)))
      ..add(_wscTlv(0x100F, _uint16be(encCode)))
      ..add(_wscTlv(0x1027, Uint8List.fromList(utf8.encode(password))));

    final wscBytes = _wscTlv(0x100E, credential.toBytes());
    return NdefRecord(
      typeNameFormat: TypeNameFormat.media,
      type: Uint8List.fromList(utf8.encode('application/vnd.wfa.wsc')),
      identifier: Uint8List(0),
      payload: wscBytes,
    );
  }

  Uint8List _wscTlv(int type, Uint8List value) {
    final builder = BytesBuilder()
      ..add(_uint16be(type))
      ..add(_uint16be(value.length))
      ..add(value);
    return builder.toBytes();
  }

  Uint8List _uint16be(int value) =>
      Uint8List.fromList([(value >> 8) & 0xFF, value & 0xFF]);

  NdefRecord _contactPayloadToRecord(NdefPayload payload) {
    final name = (payload.data['name'] as String?) ?? '';
    final phone = (payload.data['phone'] as String?)?.trim() ?? '';
    final email = (payload.data['email'] as String?)?.trim() ?? '';
    final lines = <String>[
      'BEGIN:VCARD',
      'VERSION:3.0',
      'FN:$name',
      if (phone.isNotEmpty) 'TEL:$phone',
      if (email.isNotEmpty) 'EMAIL:$email',
      'END:VCARD',
    ];
    return NdefRecord(
      typeNameFormat: TypeNameFormat.media,
      type: Uint8List.fromList(utf8.encode('text/vcard')),
      identifier: Uint8List(0),
      payload: Uint8List.fromList(utf8.encode(lines.join('\r\n'))),
    );
  }

  Uint8List _serializeNdefMessage(NdefMessage message) {
    final builder = BytesBuilder();
    final records = message.records;
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      final isFirst = i == 0;
      final isLast = i == records.length - 1;
      final isShort = record.payload.length <= 255;
      final hasId = record.identifier.isNotEmpty;

      var flags = record.typeNameFormat.index & 0x07;
      if (isFirst) flags |= 0x80; // MB
      if (isLast) flags |= 0x40; // ME
      if (isShort) flags |= 0x10; // SR
      if (hasId) flags |= 0x08; // IL

      builder.addByte(flags);
      builder.addByte(record.type.length);
      if (isShort) {
        builder.addByte(record.payload.length);
      } else {
        final len = record.payload.length;
        builder.add([
          (len >> 24) & 0xFF,
          (len >> 16) & 0xFF,
          (len >> 8) & 0xFF,
          len & 0xFF,
        ]);
      }
      if (hasId) {
        builder.addByte(record.identifier.length);
      }
      builder.add(record.type);
      if (hasId) {
        builder.add(record.identifier);
      }
      builder.add(record.payload);
    }
    return builder.toBytes();
  }

  Future<bool> _authenticateMifareClassic(
    MifareClassicAndroid classic,
    int sectorIndex,
    Uint8List keyA,
    Uint8List keyB,
  ) async {
    if (await classic.authenticateSectorWithKeyA(
      sectorIndex: sectorIndex,
      key: keyA,
    )) {
      return true;
    }
    if (await classic.authenticateSectorWithKeyB(
      sectorIndex: sectorIndex,
      key: keyB,
    )) {
      return true;
    }
    return false;
  }

  int _sectorIndexFromBlock(int blockIndex) {
    if (blockIndex < 0) {
      throw RangeError('Block index must be non-negative');
    }
    if (blockIndex < 128) {
      return blockIndex ~/ 4;
    }
    return 32 + ((blockIndex - 128) ~/ 16);
  }

  Future<Result<String>> readMifareClassicBlock(
    int blockIndex, {
    Uint8List? keyA,
    Uint8List? keyB,
  }) async {
    final completer = Completer<Result<String>>();

    await NfcManager.instance.startSession(
      pollingOptions: const {
        NfcPollingOption.iso14443,
        NfcPollingOption.iso15693,
        NfcPollingOption.iso18092,
      },
      onDiscovered: (tag) async {
        try {
          final classic = MifareClassicAndroid.from(tag);
          if (classic == null) {
            completer.complete(Result.failure('Tag is not MifareClassic'));
            return;
          }

          final auth = await _authenticateMifareClassic(
            classic,
            _sectorIndexFromBlock(blockIndex),
            keyA ?? _kDefaultMifareKey,
            keyB ?? _kDefaultMifareKey,
          );
          if (!auth) {
            completer.complete(
                Result.failure('MifareClassic authentication failed'));
            return;
          }

          final blockData = await classic.readBlock(blockIndex: blockIndex);
          final hex =
              blockData.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
          completer.complete(Result.success(hex));
        } catch (e) {
          completer.complete(
              Result.failure('Failed to read MifareClassic block: $e'));
        } finally {
          await NfcManager.instance.stopSession();
        }
      },
      onSessionErrorIos: (error) {
        if (!completer.isCompleted) {
          completer.complete(
              Result.failure('iOS NFC session error: ${error.message}'));
        }
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        NfcManager.instance.stopSession();
        return Result.failure('Timed out waiting for tag');
      },
    );
  }

  Future<Result<void>> writeMifareClassicBlock(
    int blockIndex,
    Uint8List blockData, {
    Uint8List? keyA,
    Uint8List? keyB,
  }) async {
    if (blockData.length != 16) {
      return Result.failure(
          'MifareClassic block data must be exactly 16 bytes');
    }

    if ((blockIndex + 1) % 4 == 0) {
      return Result.failure(
          'Cannot write sector trailer block $blockIndex (access controls)');
    }

    final completer = Completer<Result<void>>();

    await NfcManager.instance.startSession(
      pollingOptions: const {
        NfcPollingOption.iso14443,
        NfcPollingOption.iso15693,
        NfcPollingOption.iso18092,
      },
      onDiscovered: (tag) async {
        try {
          final classic = MifareClassicAndroid.from(tag);
          if (classic == null) {
            completer.complete(Result.failure('Tag is not MifareClassic'));
            return;
          }

          final sectorIndex = _sectorIndexFromBlock(blockIndex);
          final auth = await _authenticateMifareClassic(
            classic,
            sectorIndex,
            keyA ?? _kDefaultMifareKey,
            keyB ?? _kDefaultMifareKey,
          );
          if (!auth) {
            completer.complete(
                Result.failure('MifareClassic authentication failed'));
            return;
          }

          await classic.writeBlock(blockIndex: blockIndex, data: blockData);
          completer.complete(Result.success(null));
        } catch (e) {
          completer.complete(
              Result.failure('Failed to write MifareClassic block: $e'));
        } finally {
          await NfcManager.instance.stopSession();
        }
      },
      onSessionErrorIos: (error) {
        if (!completer.isCompleted) {
          completer.complete(
              Result.failure('iOS NFC session error: ${error.message}'));
        }
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        NfcManager.instance.stopSession();
        return Result.failure('Timed out waiting for tag');
      },
    );
  }

  NdefRecord _textPayloadToRecord(NdefPayload payload) {
    final text = (payload.data['text'] as String?) ?? '';
    final language = utf8.encode('en');
    final content = utf8.encode(text);
    final bytes = Uint8List.fromList([language.length] + language + content);
    return NdefRecord(
      typeNameFormat: TypeNameFormat.wellKnown,
      type: Uint8List.fromList([0x54]),
      identifier: Uint8List(0),
      payload: bytes,
    );
  }

  NdefRecord _uriPayloadToRecord(NdefPayload payload) {
    final uri = (payload.data['uri'] as String?) ?? '';
    final matchIndex = _uriPrefixTable
        .indexWhere((prefix) => prefix.isNotEmpty && uri.startsWith(prefix));
    final prefixCode = matchIndex < 0 ? 0 : matchIndex;
    final uriPayload = utf8.encode(prefixCode > 0
        ? uri.substring(_uriPrefixTable[prefixCode].length)
        : uri);
    final bytes = Uint8List.fromList([prefixCode] + uriPayload);
    return NdefRecord(
      typeNameFormat: TypeNameFormat.wellKnown,
      type: Uint8List.fromList([0x55]),
      identifier: Uint8List(0),
      payload: bytes,
    );
  }

  @override
  Future<Result<void>> emulate(TagProfile profile) async {
    if (!capability.canEmulate) {
      return Result.failure('Emulation not supported on this platform');
    }

    final encoded = _encodeNdefMessage(profile.payload);
    if (!encoded.isSuccess || encoded.data == null) {
      return Result.failure(encoded.message ?? 'Unable to encode payload');
    }

    final rawBytes = _serializeNdefMessage(encoded.data!);
    try {
      await _hceChannel.invokeMethod('startEmulation', {
        'ndefBytes': rawBytes,
        'label': profile.label,
      });
    } on MissingPluginException {
      return Result.failure('HCE native service is not available on this platform');
    } catch (e) {
      return Result.failure('Failed to start HCE emulation: $e');
    }

    await _store.logHistory(
      HistoryEntry(
        id: _uuid.v4(),
        kind: HistoryKind.emulate,
        summary: 'Emulation started for ${profile.label}',
        occurredAt: DateTime.now(),
      ),
    );

    return Result.success(null);
  }

  @override
  Future<Result<void>> stopEmulation() async {
    if (!capability.canEmulate) {
      return Result.failure('Emulation not supported on this platform');
    }
    try {
      await _hceChannel.invokeMethod('stopEmulation');
      await _recordHistory(HistoryKind.emulate, 'Stopped HCE emulation');
      return Result.success(null);
    } on MissingPluginException {
      return Result.failure('HCE native service is not available on this platform');
    } catch (e) {
      return Result.failure('Failed to stop HCE emulation: $e');
    }
  }

  @override
  Future<Result<void>> formatTag() async {
    if (!(Platform.isAndroid || Platform.isIOS)) {
      return Result.failure('NFC not supported on this platform');
    }
    final availability = await NfcManager.instance.checkAvailability();
    if (availability != NfcAvailability.enabled) {
      return Result.failure('NFC is not available on this device');
    }

    final emptyMessage = NdefMessage(records: [
      NdefRecord(
        typeNameFormat: TypeNameFormat.empty,
        type: Uint8List(0),
        identifier: Uint8List(0),
        payload: Uint8List(0),
      ),
    ]);

    final completer = Completer<Result<void>>();
    await NfcManager.instance.startSession(
      pollingOptions: const {
        NfcPollingOption.iso14443,
        NfcPollingOption.iso15693,
        NfcPollingOption.iso18092,
      },
      onDiscovered: (tag) async {
        try {
          final ndefFormatable = NdefFormatableAndroid.from(tag);
          if (ndefFormatable != null) {
            await ndefFormatable.format(emptyMessage);
            await _recordHistory(HistoryKind.write, 'Formatted tag as empty NDEF');
            completer.complete(Result.success(null));
            return;
          }
          final ndefAndroid = NdefAndroid.from(tag);
          if (ndefAndroid != null) {
            await ndefAndroid.writeNdefMessage(emptyMessage);
            await _recordHistory(HistoryKind.write, 'Erased NDEF tag contents');
            completer.complete(Result.success(null));
            return;
          }
          final ndefIos = NdefIos.from(tag);
          if (ndefIos != null) {
            await ndefIos.writeNdef(emptyMessage);
            await _recordHistory(HistoryKind.write, 'Erased NDEF tag contents');
            completer.complete(Result.success(null));
            return;
          }
          completer.complete(Result.failure('Tag cannot be formatted'));
        } catch (e) {
          completer.complete(Result.failure('Format failed: $e'));
        } finally {
          await NfcManager.instance.stopSession();
        }
      },
      onSessionErrorIos: (error) {
        if (!completer.isCompleted) {
          completer.complete(
              Result.failure('iOS NFC session error: ${error.message}'));
        }
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        NfcManager.instance.stopSession();
        return Result.failure('Timed out waiting for tag');
      },
    );
  }

  @override
  Future<Result<void>> lockTagReadOnly() async {
    if (!(Platform.isAndroid || Platform.isIOS)) {
      return Result.failure('NFC not supported on this platform');
    }
    final availability = await NfcManager.instance.checkAvailability();
    if (availability != NfcAvailability.enabled) {
      return Result.failure('NFC is not available on this device');
    }

    final completer = Completer<Result<void>>();
    await NfcManager.instance.startSession(
      pollingOptions: const {
        NfcPollingOption.iso14443,
        NfcPollingOption.iso15693,
        NfcPollingOption.iso18092,
      },
      onDiscovered: (tag) async {
        try {
          final ndefAndroid = NdefAndroid.from(tag);
          if (ndefAndroid != null) {
            if (!ndefAndroid.canMakeReadOnly) {
              completer.complete(
                  Result.failure('Tag does not support read-only locking'));
              return;
            }
            await ndefAndroid.makeReadOnly();
            await _recordHistory(HistoryKind.write, 'Locked tag as read-only');
            completer.complete(Result.success(null));
            return;
          }
          final ndefIos = NdefIos.from(tag);
          if (ndefIos != null) {
            await ndefIos.writeLock();
            await _recordHistory(HistoryKind.write, 'Locked tag as read-only');
            completer.complete(Result.success(null));
            return;
          }
          completer.complete(Result.failure('Tag is not NDEF compatible'));
        } catch (e) {
          completer.complete(Result.failure('Lock failed: $e'));
        } finally {
          await NfcManager.instance.stopSession();
        }
      },
      onSessionErrorIos: (error) {
        if (!completer.isCompleted) {
          completer.complete(
              Result.failure('iOS NFC session error: ${error.message}'));
        }
      },
    );

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        NfcManager.instance.stopSession();
        return Result.failure('Timed out waiting for tag');
      },
    );
  }

  @override
  Future<List<TagProfile>> listProfiles() async {
    return _store.listProfiles();
  }

  @override
  Future<void> saveProfile(TagProfile profile) async {
    await _store.saveProfile(profile);
  }

  @override
  Future<void> deleteProfile(String id) async {
    await _store.deleteProfile(id);
  }

  @override
  Future<void> beginForegroundSession() async {
    // No-op; scanning is initiated via readTag().
  }

  @override
  Future<void> stopSession() async {
    await NfcManager.instance.stopSession();
  }

  @override
  Future<List<HistoryEntry>> history() async {
    return _store.history();
  }

  @override
  Future<Result<List<ActionSequence>>> listActions() async {
    try {
      final actions = await _store.listActions();
      return Result.success(actions);
    } catch (e) {
      return Result.failure('Unable to list actions: $e');
    }
  }

  @override
  Future<Result<void>> addAutomation(ActionSequence sequence) async {
    try {
      final all = await _store.listActions();
      final idx = all.indexWhere((a) => a.id == sequence.id);
      if (idx >= 0) {
        all[idx] = sequence;
      } else {
        all.add(sequence);
      }
      await _store.saveActions(all);
      await _recordHistory(
          HistoryKind.emulate, 'Saved automation ${sequence.label}');
      return Result.success(null);
    } catch (e) {
      return Result.failure('Unable to save automation: $e');
    }
  }

  @override
  Future<Result<void>> removeAutomation(String id) async {
    try {
      final all = await _store.listActions();
      all.removeWhere((a) => a.id == id);
      await _store.saveActions(all);
      await _recordHistory(HistoryKind.emulate, 'Removed automation id=$id');
      return Result.success(null);
    } catch (e) {
      return Result.failure('Unable to remove automation: $e');
    }
  }

  @override
  Future<Result<void>> runAutomation(ActionSequence sequence) async {
    try {
      for (final step in sequence.steps) {
        switch (step.type) {
          case ActionType.launchApp:
            // no-op for now.
            break;
          case ActionType.openUrl:
            // as placeholder we rely on platform logic to open URL if needed.
            break;
          case ActionType.sendSms:
          case ActionType.sendEmail:
          case ActionType.toggleWifi:
          case ActionType.toggleBluetooth:
          case ActionType.toggleAirplaneMode:
          case ActionType.webhook:
            // Not implemented in this MVP; we log as completed if set.
            break;
          case ActionType.nfcNdefWrite:
            final text = (step.payload['text'] as String?) ?? '';
            await writePayload(NdefPayload.text(text));
            break;
          case ActionType.nfcMifareClassicWrite:
            final rawHex = (step.payload['hex'] as String?) ?? '';
            final sanitized = rawHex.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
            if (sanitized.length < 32) {
              throw Exception(
                  'MifareClassic write payload requires at least 16 bytes (32 hex digit)');
            }
            final blockIndex = (step.payload['blockIndex'] as int?) ?? 4;
            final blockData = Uint8List.fromList(List.generate(16, (i) {
              final start = i * 2;
              return int.parse(sanitized.substring(start, start + 2),
                  radix: 16);
            }));
            await writeMifareClassicBlock(blockIndex, blockData);
            break;
          case ActionType.nfcRead:
            await readTag();
            break;
          case ActionType.nfcEmulate:
            final profileId = (step.payload['profileId'] as String?) ?? '';
            final profiles = await _store.listProfiles();
            final profile = profiles.firstWhere((p) => p.id == profileId,
                orElse: () => TagProfile(
                      id: profileId,
                      label: 'Unknown',
                      payload: NdefPayload.custom({}),
                      updatedAt: DateTime.now(),
                    ));
            await emulate(profile);
            break;
        }
      }
      await _recordHistory(
          HistoryKind.emulate, 'Executed automation ${sequence.label}');
      return Result.success(null);
    } catch (e) {
      return Result.failure('Automation execution failed: $e');
    }
  }

  @override
  Future<void> exportBackup() async {
    final profiles = await _store.listProfiles();
    final history = await _store.history();
    final actions = await _store.listActions();
    final payload = jsonEncode({
      'exportedAt': DateTime.now().toIso8601String(),
      'profiles': profiles
          .map((p) => {
                'id': p.id,
                'label': p.label,
                'payload': {
                  'type': p.payload.type.index,
                  'data': p.payload.data,
                },
                'updatedAt': p.updatedAt.toIso8601String(),
                'isVirtual': p.isVirtual,
              })
          .toList(),
      'history': history
          .map((h) => {
                'id': h.id,
                'kind': h.kind.index,
                'summary': h.summary,
                'occurredAt': h.occurredAt.toIso8601String(),
              })
          .toList(),
      'actions': actions
          .map((a) => {
                'id': a.id,
                'label': a.label,
                'updatedAt': a.updatedAt.toIso8601String(),
                'steps': a.steps
                    .map((s) => {
                          'type': s.type.index,
                          'payload': s.payload,
                        })
                    .toList(),
              })
          .toList(),
    });

    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/nfcbox_backup.nfcbox');
    await file.writeAsString(payload);
  }

  @override
  Future<void> importBackup() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/nfcbox_backup.nfcbox');
    if (!await file.exists()) return;
    final content = await file.readAsString();
    final map = jsonDecode(content) as Map<String, dynamic>;
    final profiles = (map['profiles'] as List? ?? [])
        .cast<Map>()
        .map((p) => TagProfile(
              id: p['id'] as String,
              label: p['label'] as String? ?? 'Tag',
              payload: NdefPayload(
                NdefPayloadType.values[p['payload']['type'] as int? ?? 0],
                (p['payload']['data'] as Map?)?.cast<String, Object?>() ??
                    const {},
              ),
              updatedAt: DateTime.parse(p['updatedAt'] as String),
              isVirtual: p['isVirtual'] as bool? ?? false,
            ))
        .toList();
    for (final profile in profiles) {
      await _store.saveProfile(profile);
    }
    final history =
        (map['history'] as List? ?? []).cast<Map>().map((h) => HistoryEntry(
              id: h['id'] as String,
              kind: HistoryKind.values[h['kind'] as int? ?? 0],
              summary: h['summary'] as String? ?? '',
              occurredAt: DateTime.parse(h['occurredAt'] as String),
            ));
    for (final entry in history) {
      await _store.logHistory(entry);
    }
    final actions =
        (map['actions'] as List? ?? []).cast<Map>().map((a) => ActionSequence(
              id: a['id'] as String,
              label: a['label'] as String? ?? 'Automation',
              updatedAt: DateTime.parse(a['updatedAt'] as String),
              steps: (a['steps'] as List? ?? [])
                  .cast<Map>()
                  .map((s) => ActionStep(
                        type: ActionType.values[s['type'] as int? ?? 0],
                        payload:
                            (s['payload'] as Map?)?.cast<String, Object?>() ??
                                const {},
                      ))
                  .toList(),
            ));
    await _store.saveActions(actions.toList());
  }

  @override
  Future<void> eraseAll() async {
    await _store.clear();
  }
}
