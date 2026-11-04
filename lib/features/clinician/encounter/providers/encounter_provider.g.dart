// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'encounter_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [EncounterRepository]. keepAlive — the shared convention.

@ProviderFor(encounterRepository)
final encounterRepositoryProvider = EncounterRepositoryProvider._();

/// The injectable [EncounterRepository]. keepAlive — the shared convention.

final class EncounterRepositoryProvider
    extends
        $FunctionalProvider<
          EncounterRepository,
          EncounterRepository,
          EncounterRepository
        >
    with $Provider<EncounterRepository> {
  /// The injectable [EncounterRepository]. keepAlive — the shared convention.
  EncounterRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'encounterRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$encounterRepositoryHash();

  @$internal
  @override
  $ProviderElement<EncounterRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  EncounterRepository create(Ref ref) {
    return encounterRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EncounterRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EncounterRepository>(value),
    );
  }
}

String _$encounterRepositoryHash() =>
    r'e6636d855229a3d80dc7972b224c5e4831db15d4';

/// The injectable ENCRYPTED local draft store (D4-32). keepAlive.

@ProviderFor(encounterDraftStore)
final encounterDraftStoreProvider = EncounterDraftStoreProvider._();

/// The injectable ENCRYPTED local draft store (D4-32). keepAlive.

final class EncounterDraftStoreProvider
    extends
        $FunctionalProvider<
          EncounterDraftStore,
          EncounterDraftStore,
          EncounterDraftStore
        >
    with $Provider<EncounterDraftStore> {
  /// The injectable ENCRYPTED local draft store (D4-32). keepAlive.
  EncounterDraftStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'encounterDraftStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$encounterDraftStoreHash();

  @$internal
  @override
  $ProviderElement<EncounterDraftStore> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  EncounterDraftStore create(Ref ref) {
    return encounterDraftStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EncounterDraftStore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EncounterDraftStore>(value),
    );
  }
}

String _$encounterDraftStoreHash() =>
    r'4745949a9761799ebc86ab95bdd48f334b204258';

/// Drives the encounter documentation form (ENC-02). Online-only (NO outbox
/// branch — D4-32): the in-progress form auto-saves to an ENCRYPTED LOCAL draft
/// (Task 3), and the finalize/addendum server writes are online-only. On finalize
/// it persists the header (create/update → mints the …0038 grant), then every
/// diagnosis, then every entered vital, then flips to finished — a single terminal
/// commit (no double-persist; finalize is not repeatable).

@ProviderFor(EncounterNotifier)
final encounterProvider = EncounterNotifierFamily._();

/// Drives the encounter documentation form (ENC-02). Online-only (NO outbox
/// branch — D4-32): the in-progress form auto-saves to an ENCRYPTED LOCAL draft
/// (Task 3), and the finalize/addendum server writes are online-only. On finalize
/// it persists the header (create/update → mints the …0038 grant), then every
/// diagnosis, then every entered vital, then flips to finished — a single terminal
/// commit (no double-persist; finalize is not repeatable).
final class EncounterNotifierProvider
    extends $NotifierProvider<EncounterNotifier, EncounterFormState> {
  /// Drives the encounter documentation form (ENC-02). Online-only (NO outbox
  /// branch — D4-32): the in-progress form auto-saves to an ENCRYPTED LOCAL draft
  /// (Task 3), and the finalize/addendum server writes are online-only. On finalize
  /// it persists the header (create/update → mints the …0038 grant), then every
  /// diagnosis, then every entered vital, then flips to finished — a single terminal
  /// commit (no double-persist; finalize is not repeatable).
  EncounterNotifierProvider._({
    required EncounterNotifierFamily super.from,
    required EncounterArgs super.argument,
  }) : super(
         retry: null,
         name: r'encounterProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$encounterNotifierHash();

  @override
  String toString() {
    return r'encounterProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  EncounterNotifier create() => EncounterNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EncounterFormState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EncounterFormState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is EncounterNotifierProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$encounterNotifierHash() => r'd665a8c39cde3d3103c8c00b66ca229cf15d9bba';

/// Drives the encounter documentation form (ENC-02). Online-only (NO outbox
/// branch — D4-32): the in-progress form auto-saves to an ENCRYPTED LOCAL draft
/// (Task 3), and the finalize/addendum server writes are online-only. On finalize
/// it persists the header (create/update → mints the …0038 grant), then every
/// diagnosis, then every entered vital, then flips to finished — a single terminal
/// commit (no double-persist; finalize is not repeatable).

final class EncounterNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          EncounterNotifier,
          EncounterFormState,
          EncounterFormState,
          EncounterFormState,
          EncounterArgs
        > {
  EncounterNotifierFamily._()
    : super(
        retry: null,
        name: r'encounterProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Drives the encounter documentation form (ENC-02). Online-only (NO outbox
  /// branch — D4-32): the in-progress form auto-saves to an ENCRYPTED LOCAL draft
  /// (Task 3), and the finalize/addendum server writes are online-only. On finalize
  /// it persists the header (create/update → mints the …0038 grant), then every
  /// diagnosis, then every entered vital, then flips to finished — a single terminal
  /// commit (no double-persist; finalize is not repeatable).

  EncounterNotifierProvider call(EncounterArgs args) =>
      EncounterNotifierProvider._(argument: args, from: this);

  @override
  String toString() => r'encounterProvider';
}

/// Drives the encounter documentation form (ENC-02). Online-only (NO outbox
/// branch — D4-32): the in-progress form auto-saves to an ENCRYPTED LOCAL draft
/// (Task 3), and the finalize/addendum server writes are online-only. On finalize
/// it persists the header (create/update → mints the …0038 grant), then every
/// diagnosis, then every entered vital, then flips to finished — a single terminal
/// commit (no double-persist; finalize is not repeatable).

abstract class _$EncounterNotifier extends $Notifier<EncounterFormState> {
  late final _$args = ref.$arg as EncounterArgs;
  EncounterArgs get args => _$args;

  EncounterFormState build(EncounterArgs args);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<EncounterFormState, EncounterFormState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<EncounterFormState, EncounterFormState>,
              EncounterFormState,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
