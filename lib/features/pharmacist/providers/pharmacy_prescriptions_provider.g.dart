// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pharmacy_prescriptions_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [PharmacyPrescriptionsRepository]. keepAlive by the shared
/// convention (no socket, no claim path here — this is a plain read).

@ProviderFor(pharmacyPrescriptionsRepository)
final pharmacyPrescriptionsRepositoryProvider =
    PharmacyPrescriptionsRepositoryProvider._();

/// The injectable [PharmacyPrescriptionsRepository]. keepAlive by the shared
/// convention (no socket, no claim path here — this is a plain read).

final class PharmacyPrescriptionsRepositoryProvider
    extends
        $FunctionalProvider<
          PharmacyPrescriptionsRepository,
          PharmacyPrescriptionsRepository,
          PharmacyPrescriptionsRepository
        >
    with $Provider<PharmacyPrescriptionsRepository> {
  /// The injectable [PharmacyPrescriptionsRepository]. keepAlive by the shared
  /// convention (no socket, no claim path here — this is a plain read).
  PharmacyPrescriptionsRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pharmacyPrescriptionsRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pharmacyPrescriptionsRepositoryHash();

  @$internal
  @override
  $ProviderElement<PharmacyPrescriptionsRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PharmacyPrescriptionsRepository create(Ref ref) {
    return pharmacyPrescriptionsRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PharmacyPrescriptionsRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PharmacyPrescriptionsRepository>(
        value,
      ),
    );
  }
}

String _$pharmacyPrescriptionsRepositoryHash() =>
    r'b2493a6be87b6ccab9f9d89d65ab24c6c78ede3f';

/// The "My prescriptions" read (RX-04, D6-24) — **request-response**, NOT
/// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
/// on view and disposed with it). Family-keyed by the [laneFilter] so a filter-chip
/// change refetches; search is applied client-side over the loaded page
/// (`PharmacyPrescriptionsList.search`), so typing never spams the RPC.
/// Pull-to-refresh / Retry = `ref.invalidate(pharmacyPrescriptionsProvider(laneFilter: …))`.

@ProviderFor(pharmacyPrescriptions)
final pharmacyPrescriptionsProvider = PharmacyPrescriptionsFamily._();

/// The "My prescriptions" read (RX-04, D6-24) — **request-response**, NOT
/// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
/// on view and disposed with it). Family-keyed by the [laneFilter] so a filter-chip
/// change refetches; search is applied client-side over the loaded page
/// (`PharmacyPrescriptionsList.search`), so typing never spams the RPC.
/// Pull-to-refresh / Retry = `ref.invalidate(pharmacyPrescriptionsProvider(laneFilter: …))`.

final class PharmacyPrescriptionsProvider
    extends
        $FunctionalProvider<
          AsyncValue<PharmacyPrescriptionsList>,
          PharmacyPrescriptionsList,
          FutureOr<PharmacyPrescriptionsList>
        >
    with
        $FutureModifier<PharmacyPrescriptionsList>,
        $FutureProvider<PharmacyPrescriptionsList> {
  /// The "My prescriptions" read (RX-04, D6-24) — **request-response**, NOT
  /// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
  /// on view and disposed with it). Family-keyed by the [laneFilter] so a filter-chip
  /// change refetches; search is applied client-side over the loaded page
  /// (`PharmacyPrescriptionsList.search`), so typing never spams the RPC.
  /// Pull-to-refresh / Retry = `ref.invalidate(pharmacyPrescriptionsProvider(laneFilter: …))`.
  PharmacyPrescriptionsProvider._({
    required PharmacyPrescriptionsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'pharmacyPrescriptionsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pharmacyPrescriptionsHash();

  @override
  String toString() {
    return r'pharmacyPrescriptionsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<PharmacyPrescriptionsList> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<PharmacyPrescriptionsList> create(Ref ref) {
    final argument = this.argument as String;
    return pharmacyPrescriptions(ref, laneFilter: argument);
  }

  @override
  bool operator ==(Object other) {
    return other is PharmacyPrescriptionsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pharmacyPrescriptionsHash() =>
    r'986f0eb667dc5d749a0cff8ecb16068a991b4978';

/// The "My prescriptions" read (RX-04, D6-24) — **request-response**, NOT
/// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
/// on view and disposed with it). Family-keyed by the [laneFilter] so a filter-chip
/// change refetches; search is applied client-side over the loaded page
/// (`PharmacyPrescriptionsList.search`), so typing never spams the RPC.
/// Pull-to-refresh / Retry = `ref.invalidate(pharmacyPrescriptionsProvider(laneFilter: …))`.

final class PharmacyPrescriptionsFamily extends $Family
    with
        $FunctionalFamilyOverride<FutureOr<PharmacyPrescriptionsList>, String> {
  PharmacyPrescriptionsFamily._()
    : super(
        retry: null,
        name: r'pharmacyPrescriptionsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The "My prescriptions" read (RX-04, D6-24) — **request-response**, NOT
  /// keepAlive/realtime (this is "my work", not the incoming queue, so it is fetched
  /// on view and disposed with it). Family-keyed by the [laneFilter] so a filter-chip
  /// change refetches; search is applied client-side over the loaded page
  /// (`PharmacyPrescriptionsList.search`), so typing never spams the RPC.
  /// Pull-to-refresh / Retry = `ref.invalidate(pharmacyPrescriptionsProvider(laneFilter: …))`.

  PharmacyPrescriptionsProvider call({required String laneFilter}) =>
      PharmacyPrescriptionsProvider._(argument: laneFilter, from: this);

  @override
  String toString() => r'pharmacyPrescriptionsProvider';
}
