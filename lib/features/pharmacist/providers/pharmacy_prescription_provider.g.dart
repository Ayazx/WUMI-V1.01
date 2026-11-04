// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pharmacy_prescription_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [PharmacyPrescriptionRepository]. keepAlive — the shared
/// convention, and the **keepAlive surface the prescription-detail Accept / Decline
/// / Put-on-hold route through** (never an autoDispose notifier method invoked from
/// a button/sheet — the DF-56/DF-63 disposed-`Ref` foot-gun, T-06-24). Mirrors
/// [pharmacyInboxRepositoryProvider] / [labOrderRepositoryProvider]. The detail open
/// is a request→response the screen drives imperatively (capturing handles before
/// awaits) rather than a stream, so no notifier is needed here — the pre-claim →
/// accept → audited-reveal sequence is stateful.

@ProviderFor(pharmacyPrescriptionRepository)
final pharmacyPrescriptionRepositoryProvider =
    PharmacyPrescriptionRepositoryProvider._();

/// The injectable [PharmacyPrescriptionRepository]. keepAlive — the shared
/// convention, and the **keepAlive surface the prescription-detail Accept / Decline
/// / Put-on-hold route through** (never an autoDispose notifier method invoked from
/// a button/sheet — the DF-56/DF-63 disposed-`Ref` foot-gun, T-06-24). Mirrors
/// [pharmacyInboxRepositoryProvider] / [labOrderRepositoryProvider]. The detail open
/// is a request→response the screen drives imperatively (capturing handles before
/// awaits) rather than a stream, so no notifier is needed here — the pre-claim →
/// accept → audited-reveal sequence is stateful.

final class PharmacyPrescriptionRepositoryProvider
    extends
        $FunctionalProvider<
          PharmacyPrescriptionRepository,
          PharmacyPrescriptionRepository,
          PharmacyPrescriptionRepository
        >
    with $Provider<PharmacyPrescriptionRepository> {
  /// The injectable [PharmacyPrescriptionRepository]. keepAlive — the shared
  /// convention, and the **keepAlive surface the prescription-detail Accept / Decline
  /// / Put-on-hold route through** (never an autoDispose notifier method invoked from
  /// a button/sheet — the DF-56/DF-63 disposed-`Ref` foot-gun, T-06-24). Mirrors
  /// [pharmacyInboxRepositoryProvider] / [labOrderRepositoryProvider]. The detail open
  /// is a request→response the screen drives imperatively (capturing handles before
  /// awaits) rather than a stream, so no notifier is needed here — the pre-claim →
  /// accept → audited-reveal sequence is stateful.
  PharmacyPrescriptionRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pharmacyPrescriptionRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pharmacyPrescriptionRepositoryHash();

  @$internal
  @override
  $ProviderElement<PharmacyPrescriptionRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PharmacyPrescriptionRepository create(Ref ref) {
    return pharmacyPrescriptionRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PharmacyPrescriptionRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PharmacyPrescriptionRepository>(
        value,
      ),
    );
  }
}

String _$pharmacyPrescriptionRepositoryHash() =>
    r'221810607bfe381727c2def45182418731081925';
