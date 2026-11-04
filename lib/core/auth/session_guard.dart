import 'dart:async';

import 'package:flutter/foundation.dart';

/// A plain-Dart session guard implementing the idle-timeout + lock-on-resume
/// policy (AUTH-11 / D-54). Deliberately NOT a Riverpod object so it is trivially
/// unit-testable and reusable; the Riverpod wiring lives in
/// `session_guard_provider.dart`, which constructs one of these and forwards
/// lifecycle events from the root `AppLifecycleListener`.
///
/// Two behaviors:
///   1. **Idle timeout** — after [durationMinutes] of no interaction, [onTimeout]
///      fires (the provider maps it to a full sign-out). [resetTimer] is called
///      on user interaction (a root-level pointer listener) to restart the
///      countdown.
///   2. **Lock-on-resume** — when the app is backgrounded, [onAppPaused] stamps
///      the time; on resume, if more than [gracePeriodSeconds] elapsed,
///      [onLockRequired] fires (the provider maps it to the biometric lock) when
///      biometric lock is enabled, otherwise the idle countdown is (re)started.
///
/// The grace period avoids re-locking on a momentary app-switch (e.g. copying an
/// OTP from another app). The OS can freeze a Dart [Timer] while backgrounded,
/// so the resume-time elapsed check — not the timer — is the real backstop
/// (threat-model: "Dart Timer can be suspended by OS backgrounding").
class SessionGuard {
  SessionGuard({
    required this.durationMinutes,
    required this.onTimeout,
    required this.onLockRequired,
    required this.biometricLockEnabled,
  });

  /// Minutes of inactivity before [onTimeout] fires.
  final int durationMinutes;

  /// Called when the idle timer elapses (provider → full sign-out, D-40).
  final VoidCallback onTimeout;

  /// Called when a resume after the grace period should re-lock the app
  /// (provider → biometric lock). Only invoked when [biometricLockEnabled].
  final VoidCallback onLockRequired;

  /// Whether the user enabled biometric lock-on-close (D-52/D-54). When false,
  /// a long background resumes into the idle countdown instead of a lock.
  final bool biometricLockEnabled;

  Timer? _idleTimer;
  DateTime? _pausedAt;

  /// (Re)starts the idle countdown from zero. A non-positive [durationMinutes]
  /// disables the timer (treated as "never auto-timeout").
  void startIdleTimer() {
    _idleTimer?.cancel();
    if (durationMinutes <= 0) return;
    _idleTimer = Timer(Duration(minutes: durationMinutes), onTimeout);
  }

  /// Restarts the countdown on user interaction. No-op when the timer is
  /// disabled (non-positive duration).
  void resetTimer() => startIdleTimer();

  /// Cancels the idle timer (e.g. on sign-out / dispose).
  void cancel() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  /// Records the moment the app was backgrounded and stops the idle timer (a
  /// suspended timer is unreliable; the resume elapsed-check is authoritative).
  void onAppPaused() {
    _pausedAt = DateTime.now();
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  /// Handles a return to the foreground.
  ///
  /// If the app was backgrounded for longer than [gracePeriodSeconds]: when
  /// biometric lock is enabled, request a re-lock ([onLockRequired]); otherwise
  /// restart the idle countdown (the time away counts toward the timeout). A
  /// short background (within the grace period) just restarts the countdown
  /// without locking.
  void onAppResumed({int gracePeriodSeconds = 30}) {
    final pausedAt = _pausedAt;
    _pausedAt = null;

    final awaySeconds =
        pausedAt == null ? 0 : DateTime.now().difference(pausedAt).inSeconds;

    if (awaySeconds > gracePeriodSeconds) {
      if (biometricLockEnabled) {
        onLockRequired();
        return;
      }
      startIdleTimer();
      return;
    }

    // Short background — resume the countdown as if interaction occurred.
    startIdleTimer();
  }
}
