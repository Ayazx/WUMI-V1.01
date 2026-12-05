import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/vault_item.dart';

/// A typed failure for the Vault unlock/curation flows (DF-09/DF-33/DF-49).
/// Carries a user-safe, already-localized [message] plus discriminating flags the
/// UI acts on distinctly — mirrors [ClaimException]'s shape.
///
/// - [pinLocked] — the server refused the unlock because the 5-try lockout is
///   active (`pin_locked`); the UI steers the user to the reset path.
/// - [pinNotSet] — no PIN exists yet (`pin_not_set`); the UI forces the set-now
///   flow before it can unlock.
/// - [needsProof] — an existing PIN cannot be changed without proof
///   (`pin_change_requires_proof`, DF-49 (2)); the UI routes to the proof path
///   (current-PIN change, or account-password reset).
/// - [triesLeft] — for a plain wrong PIN, how many attempts remain before the
///   lockout (derived client-side from the server's 5-try threshold, since
///   `api_vault_unlock` RAISEs `wrong_pin` without a counter).
/// - [offline] — a connectivity failure (a live grant can't be verified offline).
class VaultException implements Exception {
  const VaultException(
    this.message, {
    this.pinLocked = false,
    this.pinNotSet = false,
    this.needsProof = false,
    this.triesLeft,
    this.offline = false,
  });

  /// User-facing, localized message (the caller passes the localized string).
  final String message;
  final bool pinLocked;
  final bool pinNotSet;
  final bool needsProof;
  final int? triesLeft;
  final bool offline;

  @override
  String toString() => 'VaultException: $message';
}

/// Thin wrapper over the Vault boundary (…0055 + the DF-49 hardening …0056):
///   * `api_vault_unlock(p_pin, p_method)` — server-VERIFY the PIN + mint the
///     5-minute grant atomically (DF-49: the grant is minted ONLY on a correct
///     PIN — biometric merely releases the stored PIN to this same verify).
///   * `api_set_vault_pin(p_pin, p_current_pin, p_account_password)` — set /
///     change / reset the PIN; changing an existing PIN REQUIRES proof.
///   * `api_has_vault_pin()` — the SERVER truth for "is a PIN set?" (DF-49 (3),
///     replacing the old local secure-storage hint that misrouted a fresh
///     install / new device into a silent overwrite).
///   * `api_add_to_vault(...)` / `api_remove_from_vault(...)` — step-up-gated
///     curation (each re-verifies a live grant server-side → `vault_locked`).
///   * a self-scoped `vault_items` SELECT — the unlocked curated list.
///
/// NO business logic, NO Riverpod (mirrors [ConsentRepository]/[PatientRepository]).
/// The PIN is NEVER stored client-side EXCEPT, under Option A, an opt-in
/// biometric convenience copy in [FlutterSecureStorage] ([kBiometricPinKey]) that
/// biometric unlock releases to the server verify; it is scrubbed on logout by
/// [LocalPurgeService.purge]'s `deleteAll()` (which wipes ALL secure-storage keys).
class VaultRepository {
  VaultRepository(this._supabase, {required this.ownerId, FlutterSecureStorage? secureStorage})
      : _secureStorage = secureStorage ??
            const FlutterSecureStorage(aOptions: AndroidOptions());

  final SupabaseClient _supabase;
  final String? ownerId;
  bool get _active => ownerId != null && ownerId == _supabase.auth.currentUser?.id;
  String get _pinStorageKey => '${kBiometricPinKey}_$ownerId';
  final FlutterSecureStorage _secureStorage;

  /// The secure-storage key holding the PIN for biometric convenience unlock
  /// (Option A, DF-49). Written ONLY when the user opts into biometric unlock;
  /// read after a successful biometric to submit to the server verify. Scrubbed
  /// on logout by `deleteAll()`. This is NOT authoritative for "is a PIN set?" —
  /// [pinIsSet] reads the server ([api_has_vault_pin]).
  static const String kBiometricPinKey = 'wumi_vault_biometric_pin';

  /// The server's consecutive-wrong-PIN lockout threshold (mirrors …0056's
  /// `v_lock_after = 5`). Used to derive "N tries left" client-side, since
  /// `api_vault_unlock` RAISEs `wrong_pin` without a counter.
  static const int lockoutThreshold = 5;

  // ── Unlock ladder ────────────────────────────────────────────────────────

  /// Server-verifies the 6-digit [pin] and, on success, mints the short grant
  /// ([method] is `'biometric'` or `'pin'` — metadata only; the PIN proof is
  /// mandatory either way, DF-49 Option A). Returns the grant's `expires_at` so
  /// the caller can re-lock the UI on expiry.
  ///
  /// A wrong PIN throws a [VaultException] carrying [triesLeft] (derived from
  /// [attemptsAlreadyFailed] and [lockoutThreshold]); the server lockout throws
  /// with [pinLocked]; no PIN set throws with [pinNotSet]. [errorMessage]/
  /// [offlineMessage] are already-localized strings.
  Future<DateTime> unlock({
    required String pin,
    required String method,
    required int attemptsAlreadyFailed,
    required String wrongPinMessage,
    required String lockedMessage,
    required String notSetMessage,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_vault_unlock',
        params: {'p_pin': pin, 'p_method': method},
      );
      final map = Map<String, dynamic>.from(result as Map);
      return DateTime.parse(map['expires_at'] as String);
    } on PostgrestException catch (e) {
      if (e.message.contains('wrong_pin')) {
        // Tries-left = threshold − (prior failures + this one).
        final left = lockoutThreshold - (attemptsAlreadyFailed + 1);
        throw VaultException(wrongPinMessage, triesLeft: left < 0 ? 0 : left);
      }
      if (e.message.contains('pin_locked')) {
        throw VaultException(lockedMessage, pinLocked: true);
      }
      if (e.message.contains('pin_not_set')) {
        throw VaultException(notSetMessage, pinNotSet: true);
      }
      throw VaultException(errorMessage);
    } catch (e) {
      if (e is VaultException) rethrow;
      if (looksOffline(e)) {
        throw VaultException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }

  /// Sets, changes, or resets the 6-digit PIN server-side (`api_set_vault_pin`,
  /// bcrypt). A first-time set needs no proof; CHANGING an existing PIN REQUIRES
  /// either [currentPin] or [accountPassword] (DF-49 (2)) — absent proof, the
  /// server RAISEs `pin_change_requires_proof` (surfaced as [needsProof]). NEVER
  /// stores the PIN (biometric opt-in is a separate explicit call).
  Future<void> setPin(
    String pin, {
    String? currentPin,
    String? accountPassword,
    required String errorMessage,
    required String offlineMessage,
    String? needsProofMessage,
  }) async {
    try {
      await _supabase.rpc('api_set_vault_pin', params: {
        'p_pin': pin,
        'p_current_pin': currentPin,
        'p_account_password': accountPassword,
      });
    } on PostgrestException catch (e) {
      if (e.message.contains('pin_change_requires_proof')) {
        throw VaultException(
          needsProofMessage ?? errorMessage,
          needsProof: true,
        );
      }
      throw VaultException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw VaultException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }

  /// Whether a Vault PIN has been set — the SERVER source of truth
  /// (`api_has_vault_pin`, DF-49 (3)). Replaces the old local secure-storage hint
  /// that was absent on a fresh install / new device and misrouted the user into
  /// a silent-overwrite Set-PIN. The PIN itself never leaves the DB.
  Future<bool> pinIsSet() async {
    return await _supabase.rpc('api_has_vault_pin') as bool;
  }

  // ── Biometric keystore convenience (Option A, DF-49) ──────────────────────

  /// Stores [pin] in the device keystore for biometric unlock convenience. Called
  /// ONLY when the user opts into biometric unlock (after a successful set). The
  /// PIN is still verified server-side on every unlock — this only spares the
  /// keypad. Scrubbed on logout by `deleteAll()`.
  Future<void> storePinForBiometric(String pin) async {
    if (!_active) return;
    await _secureStorage.write(key: _pinStorageKey, value: pin);
  }

  /// Reads the biometric-convenience PIN from the keystore, or null if none is
  /// stored on this device (e.g. a fresh install where the user never opted in).
  Future<String?> readStoredPin() async {
    if (!_active) return null;
    final pin = await _secureStorage.read(key: _pinStorageKey);
    return _active ? pin : null;
  }

  /// Clears the biometric-convenience PIN from the keystore (used when the user
  /// disables biometric unlock; logout's `deleteAll()` also covers it).
  Future<void> clearStoredPin() async {
    if (_active) await _secureStorage.delete(key: _pinStorageKey);
  }

  // ── Curated list + step-up-gated curation ────────────────────────────────

  /// Loads the curated Vault membership (`vault_items`, self-scoped SELECT). Only
  /// readable while a live grant is NOT required for the membership table itself
  /// (the deny guards the CLINICAL rows, not the membership list) — but the list
  /// is only SHOWN once unlocked. Sorted most-recently-added first.
  Future<List<VaultItem>> loadItems({
    required String errorMessage,
    required String offlineMessage,
  }) async {
    try {
      final rows = await _supabase
          .from('vault_items')
          .select('id, resource_type, resource_id, added_at')
          .order('added_at', ascending: false) as List<dynamic>;
      return rows
          .cast<Map<String, dynamic>>()
          .map(VaultItem.fromJson)
          .toList(growable: false);
    } on PostgrestException {
      throw VaultException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw VaultException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }

  /// Adds a record to the Vault (`api_add_to_vault`, step-up-gated — re-verifies
  /// a live grant server-side, raising `vault_locked` without one).
  Future<void> addToVault({
    required VaultResourceType resourceType,
    required String resourceId,
    required String lockedMessage,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    try {
      await _supabase.rpc('api_add_to_vault', params: {
        'p_resource_type': VaultItem.resourceTypeToWire(resourceType),
        'p_resource_id': resourceId,
      });
    } on PostgrestException catch (e) {
      if (e.message.contains('vault_locked')) {
        throw VaultException(lockedMessage, pinLocked: false);
      }
      throw VaultException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw VaultException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }

  /// Removes a record from the Vault (`api_remove_from_vault`, step-up-gated).
  Future<void> removeFromVault({
    required VaultResourceType resourceType,
    required String resourceId,
    required String lockedMessage,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    try {
      await _supabase.rpc('api_remove_from_vault', params: {
        'p_resource_type': VaultItem.resourceTypeToWire(resourceType),
        'p_resource_id': resourceId,
      });
    } on PostgrestException catch (e) {
      if (e.message.contains('vault_locked')) {
        throw VaultException(lockedMessage, pinLocked: false);
      }
      throw VaultException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw VaultException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }

  /// Revokes the caller's live Vault grant(s) (`api_vault_lock`, …0074) so the
  /// Vault re-locks immediately (founder Option 1, 2026-07-10). Idempotent — a
  /// no-op when no grant is live; the clinical rows re-deny on the next read.
  Future<void> lockNow({
    required String errorMessage,
    required String offlineMessage,
  }) async {
    try {
      await _supabase.rpc('api_vault_lock');
    } on PostgrestException {
      throw VaultException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw VaultException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }
}
