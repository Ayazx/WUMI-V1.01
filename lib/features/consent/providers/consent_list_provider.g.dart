// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'consent_list_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [ConsentRepository] (CONSENT-01/02). keepAlive — mirrors
/// [patientRepositoryProvider]'s convention.

@ProviderFor(consentRepository)
final consentRepositoryProvider = ConsentRepositoryProvider._();

/// The injectable [ConsentRepository] (CONSENT-01/02). keepAlive — mirrors
/// [patientRepositoryProvider]'s convention.

final class ConsentRepositoryProvider
    extends
        $FunctionalProvider<
          ConsentRepository,
          ConsentRepository,
          ConsentRepository
        >
    with $Provider<ConsentRepository> {
  /// The injectable [ConsentRepository] (CONSENT-01/02). keepAlive — mirrors
  /// [patientRepositoryProvider]'s convention.
  ConsentRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'consentRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$consentRepositoryHash();

  @$internal
  @override
  $ProviderElement<ConsentRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ConsentRepository create(Ref ref) {
    return consentRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ConsentRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ConsentRepository>(value),
    );
  }
}

String _$consentRepositoryHash() => r'd579891fc4ac5f48c8bec262705d05481a90484d';

/// Drives the consent grant/revoke list (Plan 06 §A3): loads the caller's
/// consents and exposes [grant]/[revoke]/[approveRequest]/[denyRequest], each
/// calling the Plan-03 RPCs via [ConsentRepository] and refreshing [grants] on
/// success. Grant/revoke are outbox-eligible (D2-25) when [isOnline] is false.

@ProviderFor(ConsentListNotifier)
final consentListProvider = ConsentListNotifierProvider._();

/// Drives the consent grant/revoke list (Plan 06 §A3): loads the caller's
/// consents and exposes [grant]/[revoke]/[approveRequest]/[denyRequest], each
/// calling the Plan-03 RPCs via [ConsentRepository] and refreshing [grants] on
/// success. Grant/revoke are outbox-eligible (D2-25) when [isOnline] is false.
final class ConsentListNotifierProvider
    extends $AsyncNotifierProvider<ConsentListNotifier, ConsentListState> {
  /// Drives the consent grant/revoke list (Plan 06 §A3): loads the caller's
  /// consents and exposes [grant]/[revoke]/[approveRequest]/[denyRequest], each
  /// calling the Plan-03 RPCs via [ConsentRepository] and refreshing [grants] on
  /// success. Grant/revoke are outbox-eligible (D2-25) when [isOnline] is false.
  ConsentListNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'consentListProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$consentListNotifierHash();

  @$internal
  @override
  ConsentListNotifier create() => ConsentListNotifier();
}

String _$consentListNotifierHash() =>
    r'00df59e73714564a35efada582166f19c70539f0';

/// Drives the consent grant/revoke list (Plan 06 §A3): loads the caller's
/// consents and exposes [grant]/[revoke]/[approveRequest]/[denyRequest], each
/// calling the Plan-03 RPCs via [ConsentRepository] and refreshing [grants] on
/// success. Grant/revoke are outbox-eligible (D2-25) when [isOnline] is false.

abstract class _$ConsentListNotifier extends $AsyncNotifier<ConsentListState> {
  FutureOr<ConsentListState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<ConsentListState>, ConsentListState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<ConsentListState>, ConsentListState>,
              AsyncValue<ConsentListState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
