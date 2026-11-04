// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reports_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [ReportsRepository] (PAT-04). keepAlive — mirrors
/// [trendsRepositoryProvider]'s convention.

@ProviderFor(reportsRepository)
final reportsRepositoryProvider = ReportsRepositoryProvider._();

/// The injectable [ReportsRepository] (PAT-04). keepAlive — mirrors
/// [trendsRepositoryProvider]'s convention.

final class ReportsRepositoryProvider
    extends
        $FunctionalProvider<
          ReportsRepository,
          ReportsRepository,
          ReportsRepository
        >
    with $Provider<ReportsRepository> {
  /// The injectable [ReportsRepository] (PAT-04). keepAlive — mirrors
  /// [trendsRepositoryProvider]'s convention.
  ReportsRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reportsRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reportsRepositoryHash();

  @$internal
  @override
  $ProviderElement<ReportsRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ReportsRepository create(Ref ref) {
    return reportsRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ReportsRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ReportsRepository>(value),
    );
  }
}

String _$reportsRepositoryHash() => r'28e4973346ad0570e6bc88208a97b8294d5fdd25';

/// Drives the Reports surface (UI-SPEC §3, PAT-04): loads the caller's OWN
/// report-file metadata via [ReportsRepository]. The list is a READ-ONLY
/// projection — there is no write path here (upload is Phase 4). The open /
/// download-for-offline / PDF-export ACTIONS are stateless one-shots invoked
/// directly on the repository from the screen (each returns its own result / may
/// throw a [ReportsException]), so they are not folded into this state.

@ProviderFor(ReportsNotifier)
final reportsProvider = ReportsNotifierProvider._();

/// Drives the Reports surface (UI-SPEC §3, PAT-04): loads the caller's OWN
/// report-file metadata via [ReportsRepository]. The list is a READ-ONLY
/// projection — there is no write path here (upload is Phase 4). The open /
/// download-for-offline / PDF-export ACTIONS are stateless one-shots invoked
/// directly on the repository from the screen (each returns its own result / may
/// throw a [ReportsException]), so they are not folded into this state.
final class ReportsNotifierProvider
    extends $AsyncNotifierProvider<ReportsNotifier, ReportsState> {
  /// Drives the Reports surface (UI-SPEC §3, PAT-04): loads the caller's OWN
  /// report-file metadata via [ReportsRepository]. The list is a READ-ONLY
  /// projection — there is no write path here (upload is Phase 4). The open /
  /// download-for-offline / PDF-export ACTIONS are stateless one-shots invoked
  /// directly on the repository from the screen (each returns its own result / may
  /// throw a [ReportsException]), so they are not folded into this state.
  ReportsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reportsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reportsNotifierHash();

  @$internal
  @override
  ReportsNotifier create() => ReportsNotifier();
}

String _$reportsNotifierHash() => r'48cc4da3e4de51a834997f108c962bacc5946e9c';

/// Drives the Reports surface (UI-SPEC §3, PAT-04): loads the caller's OWN
/// report-file metadata via [ReportsRepository]. The list is a READ-ONLY
/// projection — there is no write path here (upload is Phase 4). The open /
/// download-for-offline / PDF-export ACTIONS are stateless one-shots invoked
/// directly on the repository from the screen (each returns its own result / may
/// throw a [ReportsException]), so they are not folded into this state.

abstract class _$ReportsNotifier extends $AsyncNotifier<ReportsState> {
  FutureOr<ReportsState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<ReportsState>, ReportsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<ReportsState>, ReportsState>,
              AsyncValue<ReportsState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
