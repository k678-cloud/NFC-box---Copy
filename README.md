# NFC Box (offline-first)

Flutter project scaffold for an NFC toolbox that reads, writes, emulates (Android), and automates actions without any cloud storage or paywalls.

## Structure
- `apps/mobile/` – Flutter app (Material 3, GoRouter, Riverpod).
- `packages/core/` – Shared models and abstractions (`NfcRepository`, `Capability`, `TagProfile`, etc.).
- `packages/data/` – Platform adapters and storage stubs; replace stubs with real NFC and database code.
- `melos.yaml` – Workspace definition for managing packages (optional).

## Getting started
1) Install Flutter (3.41.x stable or newer) and Android/iOS toolchains.
2) Generate platform folders (only needed once): `cd apps/mobile && flutter create .`
3) Fetch packages: `flutter pub get` (in `apps/mobile` and optionally `packages/*`).
4) Run the app: `flutter run`.

## Next implementation steps
- Wire `StubNfcRepository` to `nfc_manager` for read/write and to Android HCE for tag emulation.
- Replace `InMemoryStore` with an on-device database (Isar/Hive/SQLite) and add encrypted backup export/import.
- Build real UI flows: scan session UI, tag templates, batch write queue, automation editor, history filters.
- Add platform channels for Android system toggles and iOS-friendly foreground scan flows.

All features remain free; donation is optional and local-only.
