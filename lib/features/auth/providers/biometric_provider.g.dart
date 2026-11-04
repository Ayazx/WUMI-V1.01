// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'biometric_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Provides the [BiometricService]. Overridable in tests
/// (`overrideWithValue(MockBiometricService())`) so the biometric flow is
/// unit-testable without platform hardware (VALIDATION.md §Manual-Only AUTH-11).

@ProviderFor(biometricService)
final biometricServiceProvider = BiometricServiceProvider._();

/// Provides the [BiometricService]. Overridable in tests
/// (`overrideWithValue(MockBiometricService())`) so the biometric flow is
/// unit-testable without platform hardware (VALIDATION.md §Manual-Only AUTH-11).

final class BiometricServiceProvider
    extends
        $FunctionalProvider<
          BiometricService,
          BiometricService,
          BiometricService
        >
    with $Provider<BiometricService> {
  /// Provides the [BiometricService]. Overridable in tests
  /// (`overrideWithValue(MockBiometricService())`) so the biometric flow is
  /// unit-testable without platform hardware (VALIDATION.md §Manual-Only AUTH-11).
  BiometricServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'biometricServiceProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$biometricServiceHash();

  @$internal
  @override
  $ProviderElement<BiometricService> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  BiometricService create(Ref ref) {
    return biometricService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BiometricService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BiometricService>(value),
    );
  }
}

String _$biometricServiceHash() => r'51ac852c4c43a4fb54e785cf2c4edb1c487ec173';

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

@ProviderFor(Biometric)
final biometricProvider = BiometricProvider._();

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
final class BiometricProvider
    extends $AsyncNotifierProvider<Biometric, BiometricState> {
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
  BiometricProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'biometricProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$biometricHash();

  @$internal
  @override
  Biometric create() => Biometric();
}

String _$biometricHash() => r'427a47970d3d0bc342b8d6143a52d83a2e269a6f';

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

abstract class _$Biometric extends $AsyncNotifier<BiometricState> {
  FutureOr<BiometricState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<BiometricState>, BiometricState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<BiometricState>, BiometricState>,
              AsyncValue<BiometricState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
