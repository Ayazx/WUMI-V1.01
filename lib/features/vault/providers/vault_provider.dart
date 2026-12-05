import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/biometric_service.dart';
import '../../../core/auth/supabase_provider.dart';
import '../../../core/auth/account_scope.dart';
import '../../auth/providers/biometric_provider.dart' show biometricServiceProvider;
import '../../timeline/providers/timeline_provider.dart';
import '../data/vault_repository.dart';
import '../domain/vault_item.dart';

part 'vault_provider.g.dart';

/// The injectable [VaultRepository] (DF-09/DF-33). keepAlive — mirrors
/// [consentRepositoryProvider]/[timelineRepositoryProvider].
@Riverpod(keepAlive: true)
VaultRepository vaultRepository(Ref ref) =>
    VaultRepository(ref.watch(supabaseClientProvider), ownerId: ref.watch(localAccountIdProvider));

/// The immutable state of the Vault surface (UI-SPEC §9).
///
/// [unlock] holds the live grant phase (locked / unlocked-until-expiry); [items]
/// is the curated membership list (populated only once unlocked); [pinSet]
/// mirrors the client "PIN set?" hint (drives whether the ladder falls to a
/// set-now flow); [failedPinAttempts] counts this-session wrong-PIN tries (so
/// the repo can derive "N tries left"); [loadingItems] pulses while the list
/// (re)loads; [error] carries a localized action failure.
class VaultState {
  const VaultState({
    this.unlock = const VaultUnlockState(),
    this.items = const [],
    this.pinSet = false,
    this.failedPinAttempts = 0,
    this.loadingItems = false,
    this.error,
    this.wrongPinTriesLeft,
  });

  final VaultUnlockState unlock;
  final List<VaultItem> items;
  final bool pinSet;
  final int failedPinAttempts;
  final bool loadingItems;
  final String? error;

  /// For a plain wrong PIN, the remaining tries before the server lockout
  /// (the gate composes the localized "N tries left" plural from this). Null
  /// when the last action wasn't a wrong-PIN mismatch.
  final int? wrongPinTriesLeft;

  /// True iff a live (unexpired) grant is held — the list is shown, else the
  /// gate. Re-evaluated on read so an expired grant re-shows the gate.
  bool get isUnlocked => unlock.isUnlocked;

  VaultState copyWith({
    VaultUnlockState? unlock,
    List<VaultItem>? items,
    bool? pinSet,
    int? failedPinAttempts,
    bool? loadingItems,
    String? error,
    bool clearError = false,
    int? wrongPinTriesLeft,
    bool clearWrongPin = false,
  }) {
    return VaultState(
      unlock: unlock ?? this.unlock,
      items: items ?? this.items,
      pinSet: pinSet ?? this.pinSet,
      failedPinAttempts: failedPinAttempts ?? this.failedPinAttempts,
      loadingItems: loadingItems ?? false,
      error: clearError ? null : (error ?? this.error),
      wrongPinTriesLeft:
          clearWrongPin ? null : (wrongPinTriesLeft ?? this.wrongPinTriesLeft),
    );
  }
}

/// Drives the Vault surface (UI-SPEC §9, DF-09/DF-33): the biometric→PIN→reset
/// unlock ladder over Plan 10's server grant, and the step-up-gated curated
/// list. The Vault is NEVER unlocked by this notifier alone — every unlock goes
/// through `api_vault_unlock` (the server grant); this state only decides gate
/// vs list (a router overlay is not a data boundary, D3-09).
///
/// NOT keepAlive: the grant is intentionally session/nav-scoped — when the last
/// listener drops (leaving `/vault`) the state resets to locked, so re-entering
/// re-shows the gate (the "re-locks on app-close / navigate-away" behavior). The
/// server grant also expires after 5 minutes regardless.
@riverpod
class VaultNotifier extends _$VaultNotifier {
  @override
  Future<VaultState> build() async {
    final pinSet = await ref.watch(vaultRepositoryProvider).pinIsSet();
    return VaultState(pinSet: pinSet);
  }

  VaultState get _state => state.value ?? const VaultState();

  /// Attempts a biometric step-up (forced true biometric — no device-PIN escape,
  /// D-53). Under Option A (DF-49) biometric NEVER mints a server grant by
  /// itself: on a successful biometric it releases the keystore PIN and submits
  /// it to the SAME server verify. Returns the [BiometricResult] so the gate can
  /// decide whether to fall to the PIN keypad — unavailable / cancelled / failed,
  /// OR success-with-no-stored-PIN (a fresh install where the user never opted
  /// in), all fall through to the keypad by returning [BiometricResult.failed].
  /// [reason] is the localized OS-prompt string.
  Future<BiometricResult> tryBiometric({
    required String reason,
    required String wrongPinMessage,
    required String lockedMessage,
    required String notSetMessage,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    final repo = ref.read(vaultRepositoryProvider);
    final service = ref.read(biometricServiceProvider);
    final available = await service.isAvailable();
    if (!available || !ref.mounted || !identical(repo, ref.read(vaultRepositoryProvider))) return BiometricResult.failed;
    final result = await service.authenticate(
          reason,
          biometricOnly: true,
        );
    if (result != BiometricResult.success) return result;

    // Biometric proved the device-owner; now release the stored PIN and verify it
    // server-side (the grant is minted ONLY by the PIN-verified unlock — DF-49).
    final storedPin = await repo.readStoredPin();
    if (!ref.mounted || !identical(repo, ref.read(vaultRepositoryProvider))) return BiometricResult.failed;
    if (storedPin == null || storedPin.isEmpty) {
      // Biometric enabled but no PIN stored on THIS device → fall to the keypad.
      return BiometricResult.failed;
    }
    try {
      await _unlockWithPin(
        pin: storedPin,
        method: 'biometric',
        wrongPinMessage: wrongPinMessage,
        lockedMessage: lockedMessage,
        notSetMessage: notSetMessage,
        errorMessage: errorMessage,
        offlineMessage: offlineMessage,
      );
      return BiometricResult.success;
    } on VaultException {
      // The stored PIN no longer verifies (e.g. changed on another device) or the
      // account is locked → clear the stale copy and fall to the keypad.
      await repo.clearStoredPin();
      return BiometricResult.failed;
    }
  }

  /// Submits the 6-digit [pin] to the server-verified unlock; on success mints
  /// the grant. A wrong PIN sets a localized [error] ("N tries left") and
  /// increments the session failure counter; the lockout / not-set signals set
  /// [error] + are re-thrown as a [VaultException] so the gate can branch (to
  /// reset / set-now).
  Future<void> submitPin(
    String pin, {
    required String wrongPinMessage,
    required String lockedMessage,
    required String notSetMessage,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    await _unlockWithPin(
      pin: pin,
      method: 'pin',
      wrongPinMessage: wrongPinMessage,
      lockedMessage: lockedMessage,
      notSetMessage: notSetMessage,
      errorMessage: errorMessage,
      offlineMessage: offlineMessage,
    );
  }

  /// Sets, changes, or resets the PIN. A first-time set needs no proof; a change
  /// requires [currentPin]; the forgot-PIN reset requires [accountPassword]
  /// (DF-49 (2)). On success flips `pinSet` true; if the user opts into biometric
  /// unlock ([enableBiometric]) the PIN is stored in the device keystore.
  Future<void> setPin(
    String pin, {
    String? currentPin,
    String? accountPassword,
    bool enableBiometric = false,
    required String errorMessage,
    required String offlineMessage,
    String? needsProofMessage,
  }) async {
    final repo = ref.read(vaultRepositoryProvider);
    await repo.setPin(
          pin,
          currentPin: currentPin,
          accountPassword: accountPassword,
          errorMessage: errorMessage,
          offlineMessage: offlineMessage,
          needsProofMessage: needsProofMessage,
        );
    if (!ref.mounted || !identical(repo, ref.read(vaultRepositoryProvider))) return;
    if (enableBiometric) {
      await repo.storePinForBiometric(pin);
    }
    if (!ref.mounted) return;
    state = AsyncData(_state.copyWith(pinSet: true, clearError: true));
  }

  /// The single server-verified unlock path (shared by the PIN keypad + the
  /// biometric-releases-PIN legs). Verifies the PIN and mints the grant in ONE
  /// atomic RPC (DF-49) — there is no client-side "verify then separately mint".
  Future<void> _unlockWithPin({
    required String pin,
    required String method,
    required String wrongPinMessage,
    required String lockedMessage,
    required String notSetMessage,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    final repo = ref.read(vaultRepositoryProvider);
    final current = _state;
    try {
      final expires = await repo.unlock(
            pin: pin,
            method: method,
            attemptsAlreadyFailed: current.failedPinAttempts,
            wrongPinMessage: wrongPinMessage,
            lockedMessage: lockedMessage,
            notSetMessage: notSetMessage,
            errorMessage: errorMessage,
            offlineMessage: offlineMessage,
          );
      if (!ref.mounted || !identical(repo, ref.read(vaultRepositoryProvider))) return;
      // Correct PIN → reset the counter + flip to unlocked, then load the list.
      state = AsyncData(_state.copyWith(
        unlock: VaultUnlockState(
          phase: VaultUnlockPhase.unlocked,
          grantExpiresAt: expires,
        ),
        failedPinAttempts: 0,
        clearError: true,
        clearWrongPin: true,
      ));
      await loadItems(errorMessage: errorMessage, offlineMessage: offlineMessage);
      // A fresh grant changes what the timeline returns for vaulted rows (their
      // real content now) — refetch so the Vault screen shows real titles and can
      // open details (founder issues 1/2, 2026-07-10). Records' own reveal flow
      // re-refetches after marking the tapped item revealed; harmless overlap.
      if (ref.mounted) ref.invalidate(timelineProvider);
    } on VaultException catch (e) {
      if (!ref.mounted || !identical(repo, ref.read(vaultRepositoryProvider))) return;
      if (e.triesLeft != null) {
        // A plain wrong PIN — the only failure carrying a tries-left count.
        // Store the remaining tries so the gate composes the localized "N tries
        // left" plural; bump the session failure counter.
        state = AsyncData(current.copyWith(
          failedPinAttempts: current.failedPinAttempts + 1,
          wrongPinTriesLeft: e.triesLeft,
          clearError: true,
        ));
      } else {
        // Lockout / not-set / offline / generic — surface the localized message
        // (lockout / not-set also steer the gate to reset / set-now). None is a
        // wrong-PIN attempt, so don't bump the counter or fake a "0 tries left".
        state = AsyncData(current.copyWith(
          error: e.message,
          clearWrongPin: true,
        ));
      }
      rethrow;
    }
  }

  /// Loads (or reloads) the curated Vault list. A no-op unless a live grant is
  /// held (the list is only meaningful unlocked).
  Future<void> loadItems({
    required String errorMessage,
    required String offlineMessage,
  }) async {
    final repo = ref.read(vaultRepositoryProvider);
    final current = _state;
    if (!current.isUnlocked) return;
    state = AsyncData(current.copyWith(loadingItems: true, clearError: true));
    try {
      final items = await repo.loadItems(
            errorMessage: errorMessage,
            offlineMessage: offlineMessage,
          );
      if (!ref.mounted || !identical(repo, ref.read(vaultRepositoryProvider))) return;
      state = AsyncData(_state.copyWith(items: items));
    } on VaultException catch (e) {
      if (!ref.mounted || !identical(repo, ref.read(vaultRepositoryProvider))) return;
      state = AsyncData(_state.copyWith(error: e.message));
    }
  }

  /// Removes [item] from the Vault (step-up-gated server-side). On success the
  /// list is reloaded. If the grant expired the RPC raises `vault_locked` → the
  /// error surfaces and the caller re-shows the gate.
  Future<void> removeItem(
    VaultItem item, {
    required String lockedMessage,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    try {
      await ref.read(vaultRepositoryProvider).removeFromVault(
            resourceType: item.resourceType,
            resourceId: item.resourceId,
            lockedMessage: lockedMessage,
            errorMessage: errorMessage,
            offlineMessage: offlineMessage,
          );
      await loadItems(errorMessage: errorMessage, offlineMessage: offlineMessage);
      // The record's vault membership changed → the timeline's cached `is_vaulted`
      // is now stale (it stays alive via the always-mounted Home tab). Invalidate so
      // Records/Home refetch: a removed row un-masks (opens its detail), an added row
      // masks. Fix-everywhere chokepoint (ENGINEERING.md §2.8) — both add + remove.
      if (ref.mounted) ref.invalidate(timelineProvider);
    } on VaultException catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(_state.copyWith(error: e.message));
    }
  }
}
