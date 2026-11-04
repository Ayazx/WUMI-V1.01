// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'record_sharing_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [RecordSharingRepository] (D4-13). keepAlive — mirrors
/// [vaultRepositoryProvider]/[consentRepositoryProvider].

@ProviderFor(recordSharingRepository)
final recordSharingRepositoryProvider = RecordSharingRepositoryProvider._();

/// The injectable [RecordSharingRepository] (D4-13). keepAlive — mirrors
/// [vaultRepositoryProvider]/[consentRepositoryProvider].

final class RecordSharingRepositoryProvider
    extends
        $FunctionalProvider<
          RecordSharingRepository,
          RecordSharingRepository,
          RecordSharingRepository
        >
    with $Provider<RecordSharingRepository> {
  /// The injectable [RecordSharingRepository] (D4-13). keepAlive — mirrors
  /// [vaultRepositoryProvider]/[consentRepositoryProvider].
  RecordSharingRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recordSharingRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recordSharingRepositoryHash();

  @$internal
  @override
  $ProviderElement<RecordSharingRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  RecordSharingRepository create(Ref ref) {
    return recordSharingRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(RecordSharingRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<RecordSharingRepository>(value),
    );
  }
}

String _$recordSharingRepositoryHash() =>
    r'2172a1bfaa362bff1732c3bff8bdbac71f7653e5';

/// Drives the patient Record-sharing section (UI-SPEC §10, comp ⑩). Loads the
/// current posture, then applies a step-up-gated posture change: the posture
/// switch is OPTIMISTIC (the card flips immediately) and RECONCILED — on the
/// server rejecting the step-up (or any error) the notifier REVERTS to the prior
/// posture and surfaces a localized [RecordSharingState.error]. The step-up proof
/// (the account password) is passed straight through to the RPC, which re-verifies
/// it server-side (the change is never a bare RPC call — D4-13 / DF-49).

@ProviderFor(RecordSharingNotifier)
final recordSharingProvider = RecordSharingNotifierProvider._();

/// Drives the patient Record-sharing section (UI-SPEC §10, comp ⑩). Loads the
/// current posture, then applies a step-up-gated posture change: the posture
/// switch is OPTIMISTIC (the card flips immediately) and RECONCILED — on the
/// server rejecting the step-up (or any error) the notifier REVERTS to the prior
/// posture and surfaces a localized [RecordSharingState.error]. The step-up proof
/// (the account password) is passed straight through to the RPC, which re-verifies
/// it server-side (the change is never a bare RPC call — D4-13 / DF-49).
final class RecordSharingNotifierProvider
    extends $AsyncNotifierProvider<RecordSharingNotifier, RecordSharingState> {
  /// Drives the patient Record-sharing section (UI-SPEC §10, comp ⑩). Loads the
  /// current posture, then applies a step-up-gated posture change: the posture
  /// switch is OPTIMISTIC (the card flips immediately) and RECONCILED — on the
  /// server rejecting the step-up (or any error) the notifier REVERTS to the prior
  /// posture and surfaces a localized [RecordSharingState.error]. The step-up proof
  /// (the account password) is passed straight through to the RPC, which re-verifies
  /// it server-side (the change is never a bare RPC call — D4-13 / DF-49).
  RecordSharingNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'recordSharingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$recordSharingNotifierHash();

  @$internal
  @override
  RecordSharingNotifier create() => RecordSharingNotifier();
}

String _$recordSharingNotifierHash() =>
    r'c3431376e106bfed2273b882f7542650ed9c6e00';

/// Drives the patient Record-sharing section (UI-SPEC §10, comp ⑩). Loads the
/// current posture, then applies a step-up-gated posture change: the posture
/// switch is OPTIMISTIC (the card flips immediately) and RECONCILED — on the
/// server rejecting the step-up (or any error) the notifier REVERTS to the prior
/// posture and surfaces a localized [RecordSharingState.error]. The step-up proof
/// (the account password) is passed straight through to the RPC, which re-verifies
/// it server-side (the change is never a bare RPC call — D4-13 / DF-49).

abstract class _$RecordSharingNotifier
    extends $AsyncNotifier<RecordSharingState> {
  FutureOr<RecordSharingState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<RecordSharingState>, RecordSharingState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<RecordSharingState>, RecordSharingState>,
              AsyncValue<RecordSharingState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
