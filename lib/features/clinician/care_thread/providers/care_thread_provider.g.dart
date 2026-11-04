// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'care_thread_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [CareThreadRepository] (D4-35/36). keepAlive — mirrors
/// [clinicianRecordRepositoryProvider]'s convention.

@ProviderFor(careThreadRepository)
final careThreadRepositoryProvider = CareThreadRepositoryProvider._();

/// The injectable [CareThreadRepository] (D4-35/36). keepAlive — mirrors
/// [clinicianRecordRepositoryProvider]'s convention.

final class CareThreadRepositoryProvider
    extends
        $FunctionalProvider<
          CareThreadRepository,
          CareThreadRepository,
          CareThreadRepository
        >
    with $Provider<CareThreadRepository> {
  /// The injectable [CareThreadRepository] (D4-35/36). keepAlive — mirrors
  /// [clinicianRecordRepositoryProvider]'s convention.
  CareThreadRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'careThreadRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$careThreadRepositoryHash();

  @$internal
  @override
  $ProviderElement<CareThreadRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  CareThreadRepository create(Ref ref) {
    return careThreadRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CareThreadRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CareThreadRepository>(value),
    );
  }
}

String _$careThreadRepositoryHash() =>
    r'6018239d49faa4333612fd07af2388d287b9a619';

/// Loads the D4-35/36 care thread for the anchor [encounterId]. NO outbox — a
/// cross-actor read is online-only (D4-32). A failure surfaces as an [AsyncError]
/// carrying [CareThreadException] which the screen renders as the specific error +
/// Retry.

@ProviderFor(CareThreadNotifier)
final careThreadProvider = CareThreadNotifierFamily._();

/// Loads the D4-35/36 care thread for the anchor [encounterId]. NO outbox — a
/// cross-actor read is online-only (D4-32). A failure surfaces as an [AsyncError]
/// carrying [CareThreadException] which the screen renders as the specific error +
/// Retry.
final class CareThreadNotifierProvider
    extends $AsyncNotifierProvider<CareThreadNotifier, CareThread> {
  /// Loads the D4-35/36 care thread for the anchor [encounterId]. NO outbox — a
  /// cross-actor read is online-only (D4-32). A failure surfaces as an [AsyncError]
  /// carrying [CareThreadException] which the screen renders as the specific error +
  /// Retry.
  CareThreadNotifierProvider._({
    required CareThreadNotifierFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'careThreadProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$careThreadNotifierHash();

  @override
  String toString() {
    return r'careThreadProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  CareThreadNotifier create() => CareThreadNotifier();

  @override
  bool operator ==(Object other) {
    return other is CareThreadNotifierProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$careThreadNotifierHash() =>
    r'04da6035af14a1e3202ca8dea42bb782f2fd2268';

/// Loads the D4-35/36 care thread for the anchor [encounterId]. NO outbox — a
/// cross-actor read is online-only (D4-32). A failure surfaces as an [AsyncError]
/// carrying [CareThreadException] which the screen renders as the specific error +
/// Retry.

final class CareThreadNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          CareThreadNotifier,
          AsyncValue<CareThread>,
          CareThread,
          FutureOr<CareThread>,
          String
        > {
  CareThreadNotifierFamily._()
    : super(
        retry: null,
        name: r'careThreadProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Loads the D4-35/36 care thread for the anchor [encounterId]. NO outbox — a
  /// cross-actor read is online-only (D4-32). A failure surfaces as an [AsyncError]
  /// carrying [CareThreadException] which the screen renders as the specific error +
  /// Retry.

  CareThreadNotifierProvider call(String encounterId) =>
      CareThreadNotifierProvider._(argument: encounterId, from: this);

  @override
  String toString() => r'careThreadProvider';
}

/// Loads the D4-35/36 care thread for the anchor [encounterId]. NO outbox — a
/// cross-actor read is online-only (D4-32). A failure surfaces as an [AsyncError]
/// carrying [CareThreadException] which the screen renders as the specific error +
/// Retry.

abstract class _$CareThreadNotifier extends $AsyncNotifier<CareThread> {
  late final _$args = ref.$arg as String;
  String get encounterId => _$args;

  FutureOr<CareThread> build(String encounterId);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<CareThread>, CareThread>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<CareThread>, CareThread>,
              AsyncValue<CareThread>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
