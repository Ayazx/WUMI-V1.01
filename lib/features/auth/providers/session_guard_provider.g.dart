// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'session_guard_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Riverpod wiring for the session idle-timeout + lock-on-resume policy
/// (AUTH-11 / D-54). Constructs a [SessionGuard] from the user's preferences and
/// bridges its callbacks into the auth + biometric providers.
///
/// PREFERENCE SOURCE (deviation from the plan's interface — see SUMMARY): the
/// biometric-lock toggle and idle-timeout minutes are read from [WumiPrefs]
/// (SharedPreferences), NOT `flutter_secure_storage`. These are non-secret UX
/// prefs, and Keystore-backed storage is unavailable on biometric-required
/// devices *before first unlock* (Review M-1) — exactly the moment the lock
/// policy must already be known. WumiPrefs already defines `kBiometricEnabled`,
/// `kIdleTimeoutMinutes`, and `kSessionMode` for precisely this purpose.
///
/// Callbacks:
///   * onTimeout      → `authActionsProvider.signOut()` (D-40 purge).
///   * onLockRequired → `biometricProvider.lock()` (show the lock overlay).
///
/// `keepAlive: true` — the guard lives for the whole app session. The root
/// `AppLifecycleListener` (app.dart) forwards paused/resumed; a root pointer
/// listener forwards interaction to [resetTimer].

@ProviderFor(SessionGuardController)
final sessionGuardControllerProvider = SessionGuardControllerProvider._();

/// Riverpod wiring for the session idle-timeout + lock-on-resume policy
/// (AUTH-11 / D-54). Constructs a [SessionGuard] from the user's preferences and
/// bridges its callbacks into the auth + biometric providers.
///
/// PREFERENCE SOURCE (deviation from the plan's interface — see SUMMARY): the
/// biometric-lock toggle and idle-timeout minutes are read from [WumiPrefs]
/// (SharedPreferences), NOT `flutter_secure_storage`. These are non-secret UX
/// prefs, and Keystore-backed storage is unavailable on biometric-required
/// devices *before first unlock* (Review M-1) — exactly the moment the lock
/// policy must already be known. WumiPrefs already defines `kBiometricEnabled`,
/// `kIdleTimeoutMinutes`, and `kSessionMode` for precisely this purpose.
///
/// Callbacks:
///   * onTimeout      → `authActionsProvider.signOut()` (D-40 purge).
///   * onLockRequired → `biometricProvider.lock()` (show the lock overlay).
///
/// `keepAlive: true` — the guard lives for the whole app session. The root
/// `AppLifecycleListener` (app.dart) forwards paused/resumed; a root pointer
/// listener forwards interaction to [resetTimer].
final class SessionGuardControllerProvider
    extends $AsyncNotifierProvider<SessionGuardController, void> {
  /// Riverpod wiring for the session idle-timeout + lock-on-resume policy
  /// (AUTH-11 / D-54). Constructs a [SessionGuard] from the user's preferences and
  /// bridges its callbacks into the auth + biometric providers.
  ///
  /// PREFERENCE SOURCE (deviation from the plan's interface — see SUMMARY): the
  /// biometric-lock toggle and idle-timeout minutes are read from [WumiPrefs]
  /// (SharedPreferences), NOT `flutter_secure_storage`. These are non-secret UX
  /// prefs, and Keystore-backed storage is unavailable on biometric-required
  /// devices *before first unlock* (Review M-1) — exactly the moment the lock
  /// policy must already be known. WumiPrefs already defines `kBiometricEnabled`,
  /// `kIdleTimeoutMinutes`, and `kSessionMode` for precisely this purpose.
  ///
  /// Callbacks:
  ///   * onTimeout      → `authActionsProvider.signOut()` (D-40 purge).
  ///   * onLockRequired → `biometricProvider.lock()` (show the lock overlay).
  ///
  /// `keepAlive: true` — the guard lives for the whole app session. The root
  /// `AppLifecycleListener` (app.dart) forwards paused/resumed; a root pointer
  /// listener forwards interaction to [resetTimer].
  SessionGuardControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'sessionGuardControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sessionGuardControllerHash();

  @$internal
  @override
  SessionGuardController create() => SessionGuardController();
}

String _$sessionGuardControllerHash() =>
    r'66e9583934b5d1e000a003dc96aa2fde73067683';

/// Riverpod wiring for the session idle-timeout + lock-on-resume policy
/// (AUTH-11 / D-54). Constructs a [SessionGuard] from the user's preferences and
/// bridges its callbacks into the auth + biometric providers.
///
/// PREFERENCE SOURCE (deviation from the plan's interface — see SUMMARY): the
/// biometric-lock toggle and idle-timeout minutes are read from [WumiPrefs]
/// (SharedPreferences), NOT `flutter_secure_storage`. These are non-secret UX
/// prefs, and Keystore-backed storage is unavailable on biometric-required
/// devices *before first unlock* (Review M-1) — exactly the moment the lock
/// policy must already be known. WumiPrefs already defines `kBiometricEnabled`,
/// `kIdleTimeoutMinutes`, and `kSessionMode` for precisely this purpose.
///
/// Callbacks:
///   * onTimeout      → `authActionsProvider.signOut()` (D-40 purge).
///   * onLockRequired → `biometricProvider.lock()` (show the lock overlay).
///
/// `keepAlive: true` — the guard lives for the whole app session. The root
/// `AppLifecycleListener` (app.dart) forwards paused/resumed; a root pointer
/// listener forwards interaction to [resetTimer].

abstract class _$SessionGuardController extends $AsyncNotifier<void> {
  FutureOr<void> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<void>, void>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<void>, void>,
              AsyncValue<void>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
