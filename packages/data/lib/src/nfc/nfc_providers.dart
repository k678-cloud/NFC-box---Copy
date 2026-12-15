import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:core/core.dart';

import '../storage/local_store.dart';
import 'nfc_repository_impl.dart';

NfcRepository? _repository;

Future<void> initializeDataLayer() async {
  if (_repository != null) return;
  final store = await HiveStore.create();
  _repository = DeviceNfcRepository(store: store);
}

final nfcRepositoryProvider = Provider<NfcRepository>((ref) {
  final repo = _repository;
  if (repo == null) {
    throw StateError('initializeDataLayer() must be awaited before runApp.');
  }
  return repo;
});

final nfcCapabilityProvider = Provider<Capability>((ref) {
  return ref.watch(nfcRepositoryProvider).capability;
});

final nfcHistoryProvider = FutureProvider<List<HistoryEntry>>((ref) {
  return ref.watch(nfcRepositoryProvider).history();
});

final nfcProfilesProvider = FutureProvider<List<TagProfile>>((ref) {
  return ref.watch(nfcRepositoryProvider).listProfiles();
});
