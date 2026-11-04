// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'trends_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [TrendsRepository] (PAT-03). keepAlive — mirrors
/// [timelineRepositoryProvider]'s convention.

@ProviderFor(trendsRepository)
final trendsRepositoryProvider = TrendsRepositoryProvider._();

/// The injectable [TrendsRepository] (PAT-03). keepAlive — mirrors
/// [timelineRepositoryProvider]'s convention.

final class TrendsRepositoryProvider
    extends
        $FunctionalProvider<
          TrendsRepository,
          TrendsRepository,
          TrendsRepository
        >
    with $Provider<TrendsRepository> {
  /// The injectable [TrendsRepository] (PAT-03). keepAlive — mirrors
  /// [timelineRepositoryProvider]'s convention.
  TrendsRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'trendsRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$trendsRepositoryHash();

  @$internal
  @override
  $ProviderElement<TrendsRepository> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  TrendsRepository create(Ref ref) {
    return trendsRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TrendsRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TrendsRepository>(value),
    );
  }
}

String _$trendsRepositoryHash() => r'c467367a9ce803d47cf9a1fcc2a9c709ab1f7ba4';

/// Drives the trends hub (UI-SPEC §4, PAT-03): loads the chartable-metric grid
/// via [TrendsRepository], auto-features the first metric (loading its series),
/// and exposes [selectMetric] (feature a different card) + [setRange] (change
/// the detail window — client-side). The trends surface is a READ-ONLY
/// projection; there is no write path here (D3-34 online-first).

@ProviderFor(TrendsNotifier)
final trendsProvider = TrendsNotifierProvider._();

/// Drives the trends hub (UI-SPEC §4, PAT-03): loads the chartable-metric grid
/// via [TrendsRepository], auto-features the first metric (loading its series),
/// and exposes [selectMetric] (feature a different card) + [setRange] (change
/// the detail window — client-side). The trends surface is a READ-ONLY
/// projection; there is no write path here (D3-34 online-first).
final class TrendsNotifierProvider
    extends $AsyncNotifierProvider<TrendsNotifier, TrendsState> {
  /// Drives the trends hub (UI-SPEC §4, PAT-03): loads the chartable-metric grid
  /// via [TrendsRepository], auto-features the first metric (loading its series),
  /// and exposes [selectMetric] (feature a different card) + [setRange] (change
  /// the detail window — client-side). The trends surface is a READ-ONLY
  /// projection; there is no write path here (D3-34 online-first).
  TrendsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'trendsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$trendsNotifierHash();

  @$internal
  @override
  TrendsNotifier create() => TrendsNotifier();
}

String _$trendsNotifierHash() => r'073ac316c55c65a57a7a67c4f12d01849768b03f';

/// Drives the trends hub (UI-SPEC §4, PAT-03): loads the chartable-metric grid
/// via [TrendsRepository], auto-features the first metric (loading its series),
/// and exposes [selectMetric] (feature a different card) + [setRange] (change
/// the detail window — client-side). The trends surface is a READ-ONLY
/// projection; there is no write path here (D3-34 online-first).

abstract class _$TrendsNotifier extends $AsyncNotifier<TrendsState> {
  FutureOr<TrendsState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<TrendsState>, TrendsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<TrendsState>, TrendsState>,
              AsyncValue<TrendsState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
