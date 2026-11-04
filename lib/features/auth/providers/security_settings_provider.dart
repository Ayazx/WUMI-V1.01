import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/prefs/wumi_prefs.dart';
import 'session_guard_provider.dart';

part 'security_settings_provider.freezed.dart';
part 'security_settings_provider.g.dart';

/// How the user unlocks the always-on Vault (D-53). The Vault LOCK itself can
/// never be disabled (PDPB sensitive-data duty); the user only picks the method.
enum VaultUnlockMethod {
  /// Biometric (fingerprint / face) — the preferred method (D-52).
  biometric,

  /// A 6-digit email/SMS code fallback (D-53).
  code,
}

/// The Security-Settings state (UI-SPEC §5.1, D-55). Backs the toggles/pickers
/// on the Security Settings screen.
///
/// NOTE the Vault: there is NO "vault enabled" boolean here — the lock is
/// always-on (D-53). Only [vaultUnlockMethod] is user-controlled.
@freezed
abstract class SecuritySettingsState with _$SecuritySettingsState {
  const factory SecuritySettingsState({
    /// Biometric app-unlock enabled (D-52).
    @Default(false) bool biometricEnabled,

    /// Session mode = lock/log-out on app close (D-54). false = stay signed in.
    @Default(false) bool sessionLockEnabled,

    /// Idle-timeout in minutes before re-lock (D-54).
    @Default(kDefaultIdleTimeoutMinutes) int idleTimeoutMinutes,

    /// The chosen Vault unlock method (D-53). The lock is not toggleable.
    @Default(VaultUnlockMethod.biometric) VaultUnlockMethod vaultUnlockMethod,
  }) = _SecuritySettingsState;
}

/// Owns the Security-Settings preferences (D-55). Reads/writes the non-secret UX
/// prefs in [WumiPrefs] (SharedPreferences) — NOT `flutter_secure_storage`:
/// Keystore is unavailable on biometric-required devices before first unlock
/// (Review M-1 / 01-09 precedent), and these are UX toggles, not secrets.
///
/// The `biometricProvider` / `sessionGuardControllerProvider` notifiers do NOT
/// expose `setEnabled` / `updateIdleTimeout` setters (verified against 01-09):
/// the lock state they hold is derived from these prefs at build time. So this
/// notifier is the single writer of the prefs, and after a change that affects
/// the live session guard (biometric toggle, session-lock toggle, idle-timeout)
/// it invalidates [sessionGuardControllerProvider] so the guard rebuilds from the
/// new values immediately.
@riverpod
class SecuritySettings extends _$SecuritySettings {
  @override
  Future<SecuritySettingsState> build() async {
    final prefs = await WumiPrefs.load();
    return SecuritySettingsState(
      biometricEnabled: prefs.getBool(WumiPrefs.kBiometricEnabled),
      sessionLockEnabled: _sessionModeIsLock(
        prefs.getString(WumiPrefs.kSessionMode),
      ),
      idleTimeoutMinutes: prefs.getInt(
        WumiPrefs.kIdleTimeoutMinutes,
        defaultValue: kDefaultIdleTimeoutMinutes,
      ),
      // DF-33: Phase 1 offers ONLY biometric — the 6-digit "code" method is
      // gated "Coming soon" (full PIN capture/unlock is Phase 3 / DF-09). So the
      // method is always biometric here and the picker can never persist `.code`
      // (a legacy persisted 'code' coerces to biometric). Phase 3 restores the
      // real picker by reading the persisted value again (see [setVaultUnlockMethod]).
      vaultUnlockMethod: VaultUnlockMethod.biometric,
    );
  }

  SecuritySettingsState get _state =>
      state.value ?? const SecuritySettingsState();

  /// Toggle biometric app-unlock (D-52). Persists, then rebuilds the session
  /// guard so lock-on-resume reflects the new value.
  Future<void> setBiometricEnabled(bool enabled) async {
    final prefs = await WumiPrefs.load();
    await prefs.setBool(WumiPrefs.kBiometricEnabled, enabled);
    state = AsyncData(_state.copyWith(biometricEnabled: enabled));
    _rebuildSessionGuard();
  }

  /// Toggle session-lock-on-close (D-54). Persists the session mode string and
  /// rebuilds the session guard.
  Future<void> setSessionLockEnabled(bool enabled) async {
    final prefs = await WumiPrefs.load();
    await prefs.setString(
      WumiPrefs.kSessionMode,
      enabled ? _sessionModeLock : _sessionModePersistent,
    );
    state = AsyncData(_state.copyWith(sessionLockEnabled: enabled));
    _rebuildSessionGuard();
  }

  /// Set the idle-timeout in minutes (D-54). A non-positive value means "never".
  /// Persists, then rebuilds the session guard so the new countdown is armed.
  Future<void> setIdleTimeout(int minutes) async {
    final prefs = await WumiPrefs.load();
    await prefs.setInt(WumiPrefs.kIdleTimeoutMinutes, minutes);
    state = AsyncData(_state.copyWith(idleTimeoutMinutes: minutes));
    _rebuildSessionGuard();
  }

  /// Choose the Vault unlock method (D-53). The lock stays on; only the method
  /// changes. Persists to secure-UX prefs.
  Future<void> setVaultUnlockMethod(VaultUnlockMethod method) async {
    final prefs = await WumiPrefs.load();
    await prefs.setString(WumiPrefs.kVaultUnlockMethod, method.name);
    state = AsyncData(_state.copyWith(vaultUnlockMethod: method));
  }

  /// Invalidate the session guard so it re-reads the prefs and re-arms its
  /// idle-timer / lock-on-resume policy from the new values.
  void _rebuildSessionGuard() =>
      ref.invalidate(sessionGuardControllerProvider);

  // ── Session-mode string mapping (matches the SessionGuard pref) ───────────
  static const String _sessionModeLock = 'lock_on_close';
  static const String _sessionModePersistent = 'persistent';

  static bool _sessionModeIsLock(String? raw) => raw == _sessionModeLock;
}
