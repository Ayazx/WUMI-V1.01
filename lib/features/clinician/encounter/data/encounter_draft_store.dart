import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/encounter_draft.dart';

/// The ENCRYPTED-AT-REST local draft store (D4-32, Review HIGH). The in-progress
/// encounter form auto-saves here so it survives backgrounding / app-close, and is
/// PURGED on logout.
///
/// **Why flutter_secure_storage, never plaintext SharedPreferences OR plaintext
/// drift** (ENGINEERING §11): the draft holds narrative PHI (reason/note/assessment) at
/// rest on the device. flutter_secure_storage routes every read/write through the
/// OS keystore (Android Keystore / iOS Keychain), so the serialized draft blob is
/// encrypted at rest and hardware-backed on supported devices — the same adapter
/// the Supabase session uses ([SecureLocalStorage]). A plaintext store would leave
/// PHI readable on a rooted device (the named prior-build defect).
///
/// **Logout purge (registration with LocalPurgeService)**: every key here shares
/// the flutter_secure_storage namespace that `LocalPurgeService.purge()` wipes with
/// `deleteAll()` (step 3 of the D-40 order) — so a draft is scrubbed on logout with
/// zero extra wiring. [purgeAll] is the explicit hook (used by a targeted purge /
/// the logout-purge test); the shared-namespace `deleteAll()` is the belt.
class EncounterDraftStore {
  EncounterDraftStore({
    required this.ownerId,
    required this.currentOwner,
    FlutterSecureStorage? storage,
  }) : _storage =
           storage ?? const FlutterSecureStorage(aOptions: AndroidOptions());

  final FlutterSecureStorage _storage;
  final String? ownerId;
  final String? Function() currentOwner;
  bool get _active => ownerId != null && ownerId == currentOwner();

  /// The namespaced key prefix — every encounter draft key starts with this so
  /// [purgeAll] can find them, and so `deleteAll()` on logout wipes them too.
  static const String keyPrefix = 'wumi_encounter_draft_';

  String _key(String patientId, String? encounterId) =>
      '$keyPrefix${ownerId}_${patientId}_${encounterId ?? 'new'}';

  /// Serializes [draft] to an encrypted secure-storage blob.
  Future<void> save(EncounterDraft draft) => _saveAt(draft, draft.encounterId);

  /// Preserves the original entry point when a new encounter receives a server
  /// id during a save and a later step of signing fails.
  Future<void> saveFromNewEncounter(EncounterDraft draft) =>
      _saveAt(draft, null);

  Future<void> _saveAt(EncounterDraft draft, String? entryEncounterId) async {
    if (!_active) throw StateError('Encounter draft account changed');
    await _storage.write(
      key: _key(draft.patientId, entryEncounterId),
      value: jsonEncode(draft.toJson()),
    );
  }

  /// Loads a saved draft for [patientId] + [encounterId] (null → the `new`
  /// fast-path key), or null if none / on a corrupt blob (never throws into the UI).
  Future<EncounterDraft?> load(String patientId, String? encounterId) async {
    if (!_active) return null;
    final raw = await _storage.read(key: _key(patientId, encounterId));
    if (!_active || raw == null) return null;
    try {
      return EncounterDraft.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Clears the saved draft for one encounter (after finalize or discard).
  Future<void> clear(String patientId, String? encounterId) async {
    if (!_active) return;
    await _storage.delete(key: _key(patientId, encounterId));
  }

  /// Purges EVERY encounter draft — the explicit logout hook (the shared-namespace
  /// `deleteAll()` in LocalPurgeService also covers this).
  Future<void> purgeAll() async {
    final all = await _storage.readAll();
    for (final key in all.keys) {
      if (key.startsWith(keyPrefix)) {
        await _storage.delete(key: key);
      }
    }
  }
}
