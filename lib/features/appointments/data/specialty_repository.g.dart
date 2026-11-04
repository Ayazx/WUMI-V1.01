// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'specialty_repository.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(specialtyRepository)
final specialtyRepositoryProvider = SpecialtyRepositoryProvider._();

final class SpecialtyRepositoryProvider
    extends
        $FunctionalProvider<
          SpecialtyRepository,
          SpecialtyRepository,
          SpecialtyRepository
        >
    with $Provider<SpecialtyRepository> {
  SpecialtyRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'specialtyRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$specialtyRepositoryHash();

  @$internal
  @override
  $ProviderElement<SpecialtyRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SpecialtyRepository create(Ref ref) {
    return specialtyRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SpecialtyRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SpecialtyRepository>(value),
    );
  }
}

String _$specialtyRepositoryHash() =>
    r'5f95b654527517c564f49d80f563c3bdedc69dba';

/// The full catalogue, fetched once and cached.
///
/// keepAlive because it is immutable reference data seeded by a migration — a
/// per-screen refetch of 57 unchanging government-published rows would be waste
/// on the Pakistani networks this app targets.

@ProviderFor(specialtyCatalog)
final specialtyCatalogProvider = SpecialtyCatalogProvider._();

/// The full catalogue, fetched once and cached.
///
/// keepAlive because it is immutable reference data seeded by a migration — a
/// per-screen refetch of 57 unchanging government-published rows would be waste
/// on the Pakistani networks this app targets.

final class SpecialtyCatalogProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<Specialty>>,
          List<Specialty>,
          FutureOr<List<Specialty>>
        >
    with $FutureModifier<List<Specialty>>, $FutureProvider<List<Specialty>> {
  /// The full catalogue, fetched once and cached.
  ///
  /// keepAlive because it is immutable reference data seeded by a migration — a
  /// per-screen refetch of 57 unchanging government-published rows would be waste
  /// on the Pakistani networks this app targets.
  SpecialtyCatalogProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'specialtyCatalogProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$specialtyCatalogHash();

  @$internal
  @override
  $FutureProviderElement<List<Specialty>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<Specialty>> create(Ref ref) {
    return specialtyCatalog(ref);
  }
}

String _$specialtyCatalogHash() => r'7e4b79a916697b144ff5b809cb0720d01b2e472c';
