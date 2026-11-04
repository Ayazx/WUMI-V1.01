// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'medical_info_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [MedicalInfoRepository] (PAT-02/PAT-05). keepAlive — mirrors
/// [timelineRepositoryProvider]'s convention.

@ProviderFor(medicalInfoRepository)
final medicalInfoRepositoryProvider = MedicalInfoRepositoryProvider._();

/// The injectable [MedicalInfoRepository] (PAT-02/PAT-05). keepAlive — mirrors
/// [timelineRepositoryProvider]'s convention.

final class MedicalInfoRepositoryProvider
    extends
        $FunctionalProvider<
          MedicalInfoRepository,
          MedicalInfoRepository,
          MedicalInfoRepository
        >
    with $Provider<MedicalInfoRepository> {
  /// The injectable [MedicalInfoRepository] (PAT-02/PAT-05). keepAlive — mirrors
  /// [timelineRepositoryProvider]'s convention.
  MedicalInfoRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'medicalInfoRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$medicalInfoRepositoryHash();

  @$internal
  @override
  $ProviderElement<MedicalInfoRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  MedicalInfoRepository create(Ref ref) {
    return medicalInfoRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MedicalInfoRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MedicalInfoRepository>(value),
    );
  }
}

String _$medicalInfoRepositoryHash() =>
    r'656f0009c0f0727a6838fc450d2692baac518432';

/// The injectable [CodedCatalogRepository] (the shared search-not-free-type
/// catalog lookup, D3-14/15). keepAlive — the same convention.

@ProviderFor(codedCatalogRepository)
final codedCatalogRepositoryProvider = CodedCatalogRepositoryProvider._();

/// The injectable [CodedCatalogRepository] (the shared search-not-free-type
/// catalog lookup, D3-14/15). keepAlive — the same convention.

final class CodedCatalogRepositoryProvider
    extends
        $FunctionalProvider<
          CodedCatalogRepository,
          CodedCatalogRepository,
          CodedCatalogRepository
        >
    with $Provider<CodedCatalogRepository> {
  /// The injectable [CodedCatalogRepository] (the shared search-not-free-type
  /// catalog lookup, D3-14/15). keepAlive — the same convention.
  CodedCatalogRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'codedCatalogRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$codedCatalogRepositoryHash();

  @$internal
  @override
  $ProviderElement<CodedCatalogRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  CodedCatalogRepository create(Ref ref) {
    return codedCatalogRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CodedCatalogRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CodedCatalogRepository>(value),
    );
  }
}

String _$codedCatalogRepositoryHash() =>
    r'00221b3ca1b7cf8b9bd3f6b375f760cc3e78fd8d';

/// Drives the medical-info surface (UI-SPEC §6, PAT-02/PAT-05): loads the
/// caller's two-layer medical info via [MedicalInfoRepository] and exposes
/// [addFact]/[updateFact]/[deleteFact], each calling the …0051 write RPCs and
/// refreshing on success. Writes are outbox-eligible (D3-34) when [isOnline] is
/// false — the DB still enforces asserter='patient' (PAT-05) on replay, never a
/// queued payload.

@ProviderFor(MedicalInfoNotifier)
final medicalInfoProvider = MedicalInfoNotifierProvider._();

/// Drives the medical-info surface (UI-SPEC §6, PAT-02/PAT-05): loads the
/// caller's two-layer medical info via [MedicalInfoRepository] and exposes
/// [addFact]/[updateFact]/[deleteFact], each calling the …0051 write RPCs and
/// refreshing on success. Writes are outbox-eligible (D3-34) when [isOnline] is
/// false — the DB still enforces asserter='patient' (PAT-05) on replay, never a
/// queued payload.
final class MedicalInfoNotifierProvider
    extends $AsyncNotifierProvider<MedicalInfoNotifier, MedicalInfoState> {
  /// Drives the medical-info surface (UI-SPEC §6, PAT-02/PAT-05): loads the
  /// caller's two-layer medical info via [MedicalInfoRepository] and exposes
  /// [addFact]/[updateFact]/[deleteFact], each calling the …0051 write RPCs and
  /// refreshing on success. Writes are outbox-eligible (D3-34) when [isOnline] is
  /// false — the DB still enforces asserter='patient' (PAT-05) on replay, never a
  /// queued payload.
  MedicalInfoNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'medicalInfoProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$medicalInfoNotifierHash();

  @$internal
  @override
  MedicalInfoNotifier create() => MedicalInfoNotifier();
}

String _$medicalInfoNotifierHash() =>
    r'1cdb4b46bbb83be5fc27990c15155ed42f889d1b';

/// Drives the medical-info surface (UI-SPEC §6, PAT-02/PAT-05): loads the
/// caller's two-layer medical info via [MedicalInfoRepository] and exposes
/// [addFact]/[updateFact]/[deleteFact], each calling the …0051 write RPCs and
/// refreshing on success. Writes are outbox-eligible (D3-34) when [isOnline] is
/// false — the DB still enforces asserter='patient' (PAT-05) on replay, never a
/// queued payload.

abstract class _$MedicalInfoNotifier extends $AsyncNotifier<MedicalInfoState> {
  FutureOr<MedicalInfoState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<MedicalInfoState>, MedicalInfoState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<MedicalInfoState>, MedicalInfoState>,
              AsyncValue<MedicalInfoState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
