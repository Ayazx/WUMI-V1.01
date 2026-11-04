// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'security_settings_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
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

@ProviderFor(SecuritySettings)
final securitySettingsProvider = SecuritySettingsProvider._();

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
final class SecuritySettingsProvider
    extends $AsyncNotifierProvider<SecuritySettings, SecuritySettingsState> {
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
  SecuritySettingsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'securitySettingsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$securitySettingsHash();

  @$internal
  @override
  SecuritySettings create() => SecuritySettings();
}

String _$securitySettingsHash() => r'32e59bbab18c69b600747c18834a84fc793c4685';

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

abstract class _$SecuritySettings
    extends $AsyncNotifier<SecuritySettingsState> {
  FutureOr<SecuritySettingsState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<SecuritySettingsState>, SecuritySettingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<SecuritySettingsState>,
                SecuritySettingsState
              >,
              AsyncValue<SecuritySettingsState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
