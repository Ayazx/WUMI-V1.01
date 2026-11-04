import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/session_guard.dart';
import '../../../core/prefs/wumi_prefs.dart';
import 'auth_actions_provider.dart';
import 'biometric_provider.dart';

part 'session_guard_provider.g.dart';

/// Default idle-timeout when the user hasn't chosen one (D-54). 30 minutes.
const int kDefaultIdleTimeoutMinutes = 30;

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
@Riverpod(keepAlive: true)
class SessionGuardController extends _$SessionGuardController {
  SessionGuard? _guard;

  @override
  Future<void> build() async {
    final prefs = await WumiPrefs.load();
    final biometricEnabled = prefs.getBool(WumiPrefs.kBiometricEnabled);
    final idleMinutes = prefs.getInt(
      WumiPrefs.kIdleTimeoutMinutes,
      defaultValue: kDefaultIdleTimeoutMinutes,
    );

    final guard = SessionGuard(
      durationMinutes: idleMinutes,
      biometricLockEnabled: biometricEnabled,
      onTimeout: () {
        ref.read(authActionsProvider.notifier).signOut();
      },
      onLockRequired: () {
        ref.read(biometricProvider.notifier).lock();
      },
    );
    _guard = guard;
    ref.onDispose(guard.cancel);

    // Start the idle countdown immediately for an authenticated session.
    guard.startIdleTimer();
  }

  /// Forward a foreground→background transition (root AppLifecycleListener).
  void onAppPaused() => _guard?.onAppPaused();

  /// Forward a background→foreground transition (root AppLifecycleListener).
  void onAppResumed() => _guard?.onAppResumed();

  /// Reset the idle countdown on user interaction (root pointer listener).
  void resetTimer() => _guard?.resetTimer();
}
