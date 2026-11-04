// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'worklist_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [WorklistRepository] (D4-02). keepAlive — the shared convention.

@ProviderFor(worklistRepository)
final worklistRepositoryProvider = WorklistRepositoryProvider._();

/// The injectable [WorklistRepository] (D4-02). keepAlive — the shared convention.

final class WorklistRepositoryProvider
    extends
        $FunctionalProvider<
          WorklistRepository,
          WorklistRepository,
          WorklistRepository
        >
    with $Provider<WorklistRepository> {
  /// The injectable [WorklistRepository] (D4-02). keepAlive — the shared convention.
  WorklistRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'worklistRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$worklistRepositoryHash();

  @$internal
  @override
  $ProviderElement<WorklistRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  WorklistRepository create(Ref ref) {
    return worklistRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WorklistRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WorklistRepository>(value),
    );
  }
}

String _$worklistRepositoryHash() =>
    r'aab4ec0117b3d2dae73a8482577bfdbb2736d6d6';

/// Loads the D4-02 clinician worklist for the acting facility ([organizationId] —
/// null defaults to the primary membership server-side). The read is AUDITED +
/// posture/vault-scoped; NO outbox (a cross-actor read is online-only, D4-32). A
/// failure surfaces as an [AsyncError] carrying [WorklistException] which the home
/// renders as the specific error + Retry.

@ProviderFor(WorklistNotifier)
final worklistProvider = WorklistNotifierFamily._();

/// Loads the D4-02 clinician worklist for the acting facility ([organizationId] —
/// null defaults to the primary membership server-side). The read is AUDITED +
/// posture/vault-scoped; NO outbox (a cross-actor read is online-only, D4-32). A
/// failure surfaces as an [AsyncError] carrying [WorklistException] which the home
/// renders as the specific error + Retry.
final class WorklistNotifierProvider
    extends $AsyncNotifierProvider<WorklistNotifier, WorklistSummary> {
  /// Loads the D4-02 clinician worklist for the acting facility ([organizationId] —
  /// null defaults to the primary membership server-side). The read is AUDITED +
  /// posture/vault-scoped; NO outbox (a cross-actor read is online-only, D4-32). A
  /// failure surfaces as an [AsyncError] carrying [WorklistException] which the home
  /// renders as the specific error + Retry.
  WorklistNotifierProvider._({
    required WorklistNotifierFamily super.from,
    required String? super.argument,
  }) : super(
         retry: null,
         name: r'worklistProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$worklistNotifierHash();

  @override
  String toString() {
    return r'worklistProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  WorklistNotifier create() => WorklistNotifier();

  @override
  bool operator ==(Object other) {
    return other is WorklistNotifierProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$worklistNotifierHash() => r'd50c32f197ffcc4ded84bfab67009fe0ac1ff610';

/// Loads the D4-02 clinician worklist for the acting facility ([organizationId] —
/// null defaults to the primary membership server-side). The read is AUDITED +
/// posture/vault-scoped; NO outbox (a cross-actor read is online-only, D4-32). A
/// failure surfaces as an [AsyncError] carrying [WorklistException] which the home
/// renders as the specific error + Retry.

final class WorklistNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          WorklistNotifier,
          AsyncValue<WorklistSummary>,
          WorklistSummary,
          FutureOr<WorklistSummary>,
          String?
        > {
  WorklistNotifierFamily._()
    : super(
        retry: null,
        name: r'worklistProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Loads the D4-02 clinician worklist for the acting facility ([organizationId] —
  /// null defaults to the primary membership server-side). The read is AUDITED +
  /// posture/vault-scoped; NO outbox (a cross-actor read is online-only, D4-32). A
  /// failure surfaces as an [AsyncError] carrying [WorklistException] which the home
  /// renders as the specific error + Retry.

  WorklistNotifierProvider call(String? organizationId) =>
      WorklistNotifierProvider._(argument: organizationId, from: this);

  @override
  String toString() => r'worklistProvider';
}

/// Loads the D4-02 clinician worklist for the acting facility ([organizationId] —
/// null defaults to the primary membership server-side). The read is AUDITED +
/// posture/vault-scoped; NO outbox (a cross-actor read is online-only, D4-32). A
/// failure surfaces as an [AsyncError] carrying [WorklistException] which the home
/// renders as the specific error + Retry.

abstract class _$WorklistNotifier extends $AsyncNotifier<WorklistSummary> {
  late final _$args = ref.$arg as String?;
  String? get organizationId => _$args;

  FutureOr<WorklistSummary> build(String? organizationId);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<WorklistSummary>, WorklistSummary>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<WorklistSummary>, WorklistSummary>,
              AsyncValue<WorklistSummary>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
