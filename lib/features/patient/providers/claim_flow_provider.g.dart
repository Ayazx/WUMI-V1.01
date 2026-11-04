// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'claim_flow_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [ClaimRepository] (AUTH-05/06, D2-05/§A4). keepAlive — mirrors
/// [patientRepositoryProvider]'s convention.

@ProviderFor(claimRepository)
final claimRepositoryProvider = ClaimRepositoryProvider._();

/// The injectable [ClaimRepository] (AUTH-05/06, D2-05/§A4). keepAlive — mirrors
/// [patientRepositoryProvider]'s convention.

final class ClaimRepositoryProvider
    extends
        $FunctionalProvider<ClaimRepository, ClaimRepository, ClaimRepository>
    with $Provider<ClaimRepository> {
  /// The injectable [ClaimRepository] (AUTH-05/06, D2-05/§A4). keepAlive — mirrors
  /// [patientRepositoryProvider]'s convention.
  ClaimRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'claimRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$claimRepositoryHash();

  @$internal
  @override
  $ProviderElement<ClaimRepository> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ClaimRepository create(Ref ref) {
    return claimRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ClaimRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ClaimRepository>(value),
    );
  }
}

String _$claimRepositoryHash() => r'ea4e9dcb7e835bd693ea527c55f7e4e13a6da272';

/// Drives the A4b (`claim_redeem_screen.dart`) and A4c (`claim_probe_screen.dart`) claim
/// legs: probe → code entry → claim → complete-missing-info. The 2ND wrong code routes to
/// [ClaimStep.adminReview] — a terminal state with no further code field (T-02-40/41).

@ProviderFor(ClaimFlowNotifier)
final claimFlowProvider = ClaimFlowNotifierProvider._();

/// Drives the A4b (`claim_redeem_screen.dart`) and A4c (`claim_probe_screen.dart`) claim
/// legs: probe → code entry → claim → complete-missing-info. The 2ND wrong code routes to
/// [ClaimStep.adminReview] — a terminal state with no further code field (T-02-40/41).
final class ClaimFlowNotifierProvider
    extends $NotifierProvider<ClaimFlowNotifier, ClaimFlowState> {
  /// Drives the A4b (`claim_redeem_screen.dart`) and A4c (`claim_probe_screen.dart`) claim
  /// legs: probe → code entry → claim → complete-missing-info. The 2ND wrong code routes to
  /// [ClaimStep.adminReview] — a terminal state with no further code field (T-02-40/41).
  ClaimFlowNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'claimFlowProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$claimFlowNotifierHash();

  @$internal
  @override
  ClaimFlowNotifier create() => ClaimFlowNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ClaimFlowState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ClaimFlowState>(value),
    );
  }
}

String _$claimFlowNotifierHash() => r'1cbc557890749f84ecb2c30653bc0a071e90ce54';

/// Drives the A4b (`claim_redeem_screen.dart`) and A4c (`claim_probe_screen.dart`) claim
/// legs: probe → code entry → claim → complete-missing-info. The 2ND wrong code routes to
/// [ClaimStep.adminReview] — a terminal state with no further code field (T-02-40/41).

abstract class _$ClaimFlowNotifier extends $Notifier<ClaimFlowState> {
  ClaimFlowState build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<ClaimFlowState, ClaimFlowState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ClaimFlowState, ClaimFlowState>,
              ClaimFlowState,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
