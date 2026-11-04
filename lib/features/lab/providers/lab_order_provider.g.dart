// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'lab_order_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [LabOrderRepository]. keepAlive — the shared convention, and the
/// **keepAlive surface the order-detail Accept / Reject / Put-on-hold route
/// through** (never an autoDispose notifier method invoked from a button/sheet — the
/// DF-56/DF-63 disposed-`Ref` foot-gun, T-05-16). Mirrors [labInboxRepositoryProvider]
/// / `worklistRepositoryProvider`. The order-detail open is a request→response the
/// screen drives imperatively (mirroring the clinician `_openRecord` bootstrap,
/// which captures handles before awaits) rather than a stream, so no notifier is
/// needed here — the pre-claim → accept → audited-reveal sequence is stateful.

@ProviderFor(labOrderRepository)
final labOrderRepositoryProvider = LabOrderRepositoryProvider._();

/// The injectable [LabOrderRepository]. keepAlive — the shared convention, and the
/// **keepAlive surface the order-detail Accept / Reject / Put-on-hold route
/// through** (never an autoDispose notifier method invoked from a button/sheet — the
/// DF-56/DF-63 disposed-`Ref` foot-gun, T-05-16). Mirrors [labInboxRepositoryProvider]
/// / `worklistRepositoryProvider`. The order-detail open is a request→response the
/// screen drives imperatively (mirroring the clinician `_openRecord` bootstrap,
/// which captures handles before awaits) rather than a stream, so no notifier is
/// needed here — the pre-claim → accept → audited-reveal sequence is stateful.

final class LabOrderRepositoryProvider
    extends
        $FunctionalProvider<
          LabOrderRepository,
          LabOrderRepository,
          LabOrderRepository
        >
    with $Provider<LabOrderRepository> {
  /// The injectable [LabOrderRepository]. keepAlive — the shared convention, and the
  /// **keepAlive surface the order-detail Accept / Reject / Put-on-hold route
  /// through** (never an autoDispose notifier method invoked from a button/sheet — the
  /// DF-56/DF-63 disposed-`Ref` foot-gun, T-05-16). Mirrors [labInboxRepositoryProvider]
  /// / `worklistRepositoryProvider`. The order-detail open is a request→response the
  /// screen drives imperatively (mirroring the clinician `_openRecord` bootstrap,
  /// which captures handles before awaits) rather than a stream, so no notifier is
  /// needed here — the pre-claim → accept → audited-reveal sequence is stateful.
  LabOrderRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'labOrderRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$labOrderRepositoryHash();

  @$internal
  @override
  $ProviderElement<LabOrderRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  LabOrderRepository create(Ref ref) {
    return labOrderRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LabOrderRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LabOrderRepository>(value),
    );
  }
}

String _$labOrderRepositoryHash() =>
    r'6a1a1585e5b25562de5a7fcd478de308b3489fbd';
