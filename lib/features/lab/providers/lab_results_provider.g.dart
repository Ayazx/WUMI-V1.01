// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'lab_results_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [LabResultsRepository]. keepAlive by the shared convention (no
/// socket, no claim path here — this is a plain read).

@ProviderFor(labResultsRepository)
final labResultsRepositoryProvider = LabResultsRepositoryProvider._();

/// The injectable [LabResultsRepository]. keepAlive by the shared convention (no
/// socket, no claim path here — this is a plain read).

final class LabResultsRepositoryProvider
    extends
        $FunctionalProvider<
          LabResultsRepository,
          LabResultsRepository,
          LabResultsRepository
        >
    with $Provider<LabResultsRepository> {
  /// The injectable [LabResultsRepository]. keepAlive by the shared convention (no
  /// socket, no claim path here — this is a plain read).
  LabResultsRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'labResultsRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$labResultsRepositoryHash();

  @$internal
  @override
  $ProviderElement<LabResultsRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  LabResultsRepository create(Ref ref) {
    return labResultsRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LabResultsRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LabResultsRepository>(value),
    );
  }
}

String _$labResultsRepositoryHash() =>
    r'542967431486bad3eca9cd5290abaa520b94a08b';

/// The "My results" read (LAB-03, D5-27) — **request-response**, NOT
/// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
/// on view and disposed with it). Family-keyed by the [statusFilter] GROUP key so a
/// filter-chip change refetches; search is applied client-side over the loaded page
/// (`LabResultsList.search`), so typing never spams the RPC. Pull-to-refresh / Retry
/// = `ref.invalidate(labResultsProvider(statusFilter: …))`.

@ProviderFor(labResults)
final labResultsProvider = LabResultsFamily._();

/// The "My results" read (LAB-03, D5-27) — **request-response**, NOT
/// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
/// on view and disposed with it). Family-keyed by the [statusFilter] GROUP key so a
/// filter-chip change refetches; search is applied client-side over the loaded page
/// (`LabResultsList.search`), so typing never spams the RPC. Pull-to-refresh / Retry
/// = `ref.invalidate(labResultsProvider(statusFilter: …))`.

final class LabResultsProvider
    extends
        $FunctionalProvider<
          AsyncValue<LabResultsList>,
          LabResultsList,
          FutureOr<LabResultsList>
        >
    with $FutureModifier<LabResultsList>, $FutureProvider<LabResultsList> {
  /// The "My results" read (LAB-03, D5-27) — **request-response**, NOT
  /// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
  /// on view and disposed with it). Family-keyed by the [statusFilter] GROUP key so a
  /// filter-chip change refetches; search is applied client-side over the loaded page
  /// (`LabResultsList.search`), so typing never spams the RPC. Pull-to-refresh / Retry
  /// = `ref.invalidate(labResultsProvider(statusFilter: …))`.
  LabResultsProvider._({
    required LabResultsFamily super.from,
    required String? super.argument,
  }) : super(
         retry: null,
         name: r'labResultsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$labResultsHash();

  @override
  String toString() {
    return r'labResultsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<LabResultsList> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<LabResultsList> create(Ref ref) {
    final argument = this.argument as String?;
    return labResults(ref, statusFilter: argument);
  }

  @override
  bool operator ==(Object other) {
    return other is LabResultsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$labResultsHash() => r'61834b9fc4269352ce6f9165fc6b9a2982adfc5d';

/// The "My results" read (LAB-03, D5-27) — **request-response**, NOT
/// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
/// on view and disposed with it). Family-keyed by the [statusFilter] GROUP key so a
/// filter-chip change refetches; search is applied client-side over the loaded page
/// (`LabResultsList.search`), so typing never spams the RPC. Pull-to-refresh / Retry
/// = `ref.invalidate(labResultsProvider(statusFilter: …))`.

final class LabResultsFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<LabResultsList>, String?> {
  LabResultsFamily._()
    : super(
        retry: null,
        name: r'labResultsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The "My results" read (LAB-03, D5-27) — **request-response**, NOT
  /// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
  /// on view and disposed with it). Family-keyed by the [statusFilter] GROUP key so a
  /// filter-chip change refetches; search is applied client-side over the loaded page
  /// (`LabResultsList.search`), so typing never spams the RPC. Pull-to-refresh / Retry
  /// = `ref.invalidate(labResultsProvider(statusFilter: …))`.

  LabResultsProvider call({String? statusFilter}) =>
      LabResultsProvider._(argument: statusFilter, from: this);

  @override
  String toString() => r'labResultsProvider';
}
