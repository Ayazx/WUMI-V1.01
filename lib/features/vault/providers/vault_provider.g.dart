// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'vault_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [VaultRepository] (DF-09/DF-33). keepAlive — mirrors
/// [consentRepositoryProvider]/[timelineRepositoryProvider].

@ProviderFor(vaultRepository)
final vaultRepositoryProvider = VaultRepositoryProvider._();

/// The injectable [VaultRepository] (DF-09/DF-33). keepAlive — mirrors
/// [consentRepositoryProvider]/[timelineRepositoryProvider].

final class VaultRepositoryProvider
    extends
        $FunctionalProvider<VaultRepository, VaultRepository, VaultRepository>
    with $Provider<VaultRepository> {
  /// The injectable [VaultRepository] (DF-09/DF-33). keepAlive — mirrors
  /// [consentRepositoryProvider]/[timelineRepositoryProvider].
  VaultRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vaultRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vaultRepositoryHash();

  @$internal
  @override
  $ProviderElement<VaultRepository> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  VaultRepository create(Ref ref) {
    return vaultRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VaultRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VaultRepository>(value),
    );
  }
}

String _$vaultRepositoryHash() => r'b1919a84e0383f786cc2bc70e1289a415430e63e';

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

@ProviderFor(VaultNotifier)
final vaultProvider = VaultNotifierProvider._();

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
final class VaultNotifierProvider
    extends $AsyncNotifierProvider<VaultNotifier, VaultState> {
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
  VaultNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'vaultProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$vaultNotifierHash();

  @$internal
  @override
  VaultNotifier create() => VaultNotifier();
}

String _$vaultNotifierHash() => r'c395533215e5547ca975c6859ddff68857f26d0b';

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

abstract class _$VaultNotifier extends $AsyncNotifier<VaultState> {
  FutureOr<VaultState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<VaultState>, VaultState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<VaultState>, VaultState>,
              AsyncValue<VaultState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
