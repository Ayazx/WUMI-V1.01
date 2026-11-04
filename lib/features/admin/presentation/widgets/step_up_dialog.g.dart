// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'step_up_dialog.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Tracks the last successful step-up (re-auth) time so the gate doesn't re-prompt
/// within the ~5-minute recent-auth window (D-39). Kept alive so it survives a
/// screen rebuild; a hot-restart / app relaunch clears it (re-auth required).
///
/// NOTE: Phase 1 (Plan 01-06) implements the PASSWORD step-up only. Biometric
/// step-up (local_auth) + the full step-up-gate test suite are Plan 01-09's
/// (step_up_gate_test.dart is the 4 currently-skipped tests). This provider is the
/// seam 01-09 extends.

@ProviderFor(RecentStepUp)
final recentStepUpProvider = RecentStepUpProvider._();

/// Tracks the last successful step-up (re-auth) time so the gate doesn't re-prompt
/// within the ~5-minute recent-auth window (D-39). Kept alive so it survives a
/// screen rebuild; a hot-restart / app relaunch clears it (re-auth required).
///
/// NOTE: Phase 1 (Plan 01-06) implements the PASSWORD step-up only. Biometric
/// step-up (local_auth) + the full step-up-gate test suite are Plan 01-09's
/// (step_up_gate_test.dart is the 4 currently-skipped tests). This provider is the
/// seam 01-09 extends.
final class RecentStepUpProvider
    extends $NotifierProvider<RecentStepUp, DateTime?> {
  /// Tracks the last successful step-up (re-auth) time so the gate doesn't re-prompt
  /// within the ~5-minute recent-auth window (D-39). Kept alive so it survives a
  /// screen rebuild; a hot-restart / app relaunch clears it (re-auth required).
  ///
  /// NOTE: Phase 1 (Plan 01-06) implements the PASSWORD step-up only. Biometric
  /// step-up (local_auth) + the full step-up-gate test suite are Plan 01-09's
  /// (step_up_gate_test.dart is the 4 currently-skipped tests). This provider is the
  /// seam 01-09 extends.
  RecentStepUpProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recentStepUpProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recentStepUpHash();

  @$internal
  @override
  RecentStepUp create() => RecentStepUp();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DateTime? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DateTime?>(value),
    );
  }
}

String _$recentStepUpHash() => r'1f1bd703ab88b03491bef3178ac05d02be33526c';

/// Tracks the last successful step-up (re-auth) time so the gate doesn't re-prompt
/// within the ~5-minute recent-auth window (D-39). Kept alive so it survives a
/// screen rebuild; a hot-restart / app relaunch clears it (re-auth required).
///
/// NOTE: Phase 1 (Plan 01-06) implements the PASSWORD step-up only. Biometric
/// step-up (local_auth) + the full step-up-gate test suite are Plan 01-09's
/// (step_up_gate_test.dart is the 4 currently-skipped tests). This provider is the
/// seam 01-09 extends.

abstract class _$RecentStepUp extends $Notifier<DateTime?> {
  DateTime? build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<DateTime?, DateTime?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<DateTime?, DateTime?>,
              DateTime?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
