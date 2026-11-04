import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/biometric_service.dart';
import '../../../core/auth/supabase_provider.dart';
import 'auth_actions_provider.dart';

part 'biometric_provider.freezed.dart';
part 'biometric_provider.g.dart';

/// The biometric-lock state (AUTH-11 / D-52). Drives the lock overlay in
/// `app.dart` and the lock screen.
///
/// Invariants enforced by [BiometricNotifier]:
///   * [isUnlocking] is the re-entry guard — `unlock()` returns immediately if it
///     is already true, so a router redirect + an `AppLifecycleListener` resume
///     can't fire two concurrent OS prompts (T-01-43).
///   * [failCount] counts ONLY `PlatformException`-class failures
///     ([BiometricResult.failed]); a user cancel ([BiometricResult.cancelled])
///     never increments it (T-01-46).
@freezed
abstract class BiometricState with _$BiometricState {
  const factory BiometricState({
    /// Whether the app is currently locked behind the biometric gate.
    @Default(false) bool isLocked,

    /// GUARD: an `authenticate()` call is in flight. Prevents re-entrant unlock
    /// calls from the router / lifecycle listener.
    @Default(false) bool isUnlocking,

    /// Cumulative hardware-failure count this lock session. 3 → sign-out.
    @Default(0) int failCount,

    /// Whether the device can do biometrics at all (resolved in `build()`).
    @Default(false) bool isAvailable,
  }) = _BiometricState;
}

/// Provides the [BiometricService]. Overridable in tests
/// (`overrideWithValue(MockBiometricService())`) so the biometric flow is
/// unit-testable without platform hardware (VALIDATION.md §Manual-Only AUTH-11).
@riverpod
BiometricService biometricService(Ref ref) => BiometricService();

/// Controls the biometric lock (AUTH-11 / D-52). `keepAlive: true` — the lock
/// state is app-global (the overlay in `app.dart` watches it) and must survive
/// when no widget is listening.
///
/// FAILURE PROTOCOL (the security invariant of this plan — T-01-42):
///   * success   → unlock (clear `isLocked`), reset `failCount`, audit
///                 `biometric_unlock`.
///   * cancelled → no increment, no sign-out; the lock screen stays visible.
///   * failed    → increment `failCount`, audit `biometric_failure`; on the 3rd
///                 cumulative failure, full sign-out via [authActionsProvider]
///                 (which owns the D-40 purge order — never inlined here).
@Riverpod(keepAlive: true)
class Biometric extends _$Biometric {
  @override
  Future<BiometricState> build() async {
    final available = await ref.read(biometricServiceProvider).isAvailable();
    return BiometricState(isAvailable: available);
  }

  BiometricState get _state => state.value ?? const BiometricState();

  /// Engage the lock (called by the session guard on a long-background resume,
  /// D-54). No-op if biometrics are unavailable — there would be no way to
  /// unlock, so locking would strand the user (the password escape still exists,
  /// but we only auto-lock when we can actually prompt).
  void lock() {
    final current = _state;
    if (!current.isAvailable || current.isLocked) return;
    state = AsyncData(current.copyWith(isLocked: true, failCount: 0));
  }

  /// Attempt to unlock via biometrics.
  ///
  /// Re-entry guard first: if an attempt is in flight, or the app is not locked,
  /// return immediately (T-01-43) — this runs BEFORE any async work.
  Future<void> unlock() async {
    final current = _state;
    if (current.isUnlocking || !current.isLocked) return;

    state = AsyncData(current.copyWith(isUnlocking: true));

    final result = await ref.read(biometricServiceProvider).authenticate(
          'Unlock Wumi Health',
          // Allow the OS PIN/passcode as a fallback for the MAIN unlock (not the
          // Vault step-up, which forces biometricOnly — D-53).
          biometricOnly: false,
        );

    switch (result) {
      case BiometricResult.success:
        await _recordSecurityEvent('biometric_unlock', const {});
        state = AsyncData(
          _state.copyWith(isLocked: false, isUnlocking: false, failCount: 0),
        );
      case BiometricResult.cancelled:
        // User dismissed the prompt — NO increment, NO sign-out. The lock screen
        // stays visible (isLocked unchanged); just clear the in-flight guard.
        state = AsyncData(_state.copyWith(isUnlocking: false));
      case BiometricResult.failed:
        final newCount = current.failCount + 1;
        await _recordSecurityEvent('biometric_failure', {'attempt': newCount});
        state = AsyncData(
          _state.copyWith(isUnlocking: false, failCount: newCount),
        );
        if (newCount >= 3) {
          // 3 cumulative hardware failures → full sign-out. authActionsProvider
          // owns the D-40 purge order; we never inline a different signOut here.
          await ref.read(authActionsProvider.notifier).signOut();
        }
    }
  }

  /// Records a security audit event (AUTH-07). Best-effort: audit must never
  /// throw into the unlock flow, so any RPC/network error is swallowed. The RPC
  /// param names are `p_event_type` / `p_metadata` (migration 014).
  Future<void> _recordSecurityEvent(
    String eventType,
    Map<String, dynamic> metadata,
  ) async {
    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.rpc(
        'api_record_security_event',
        params: {
          'p_event_type': eventType,
          'p_metadata': metadata,
        },
      );
    } catch (_) {
      // Non-fatal — the audit write is best-effort (T-01-44).
    }
  }
}
