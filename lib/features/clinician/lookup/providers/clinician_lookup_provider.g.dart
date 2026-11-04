// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'clinician_lookup_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [ClinicianLookupRepository] (ENC-01). keepAlive — mirrors
/// [medicalInfoRepositoryProvider]'s convention.

@ProviderFor(clinicianLookupRepository)
final clinicianLookupRepositoryProvider = ClinicianLookupRepositoryProvider._();

/// The injectable [ClinicianLookupRepository] (ENC-01). keepAlive — mirrors
/// [medicalInfoRepositoryProvider]'s convention.

final class ClinicianLookupRepositoryProvider
    extends
        $FunctionalProvider<
          ClinicianLookupRepository,
          ClinicianLookupRepository,
          ClinicianLookupRepository
        >
    with $Provider<ClinicianLookupRepository> {
  /// The injectable [ClinicianLookupRepository] (ENC-01). keepAlive — mirrors
  /// [medicalInfoRepositoryProvider]'s convention.
  ClinicianLookupRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'clinicianLookupRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$clinicianLookupRepositoryHash();

  @$internal
  @override
  $ProviderElement<ClinicianLookupRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ClinicianLookupRepository create(Ref ref) {
    return clinicianLookupRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ClinicianLookupRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ClinicianLookupRepository>(value),
    );
  }
}

String _$clinicianLookupRepositoryHash() =>
    r'e53971843311e022f53a32ec2f47debf29987b21';

/// Drives the patient-lookup surface (UI-SPEC §2, ENC-01): resolves a CNIC or a
/// scanned card_token to an identity-only [PatientLookupResult], and OPENs the
/// record through the non-circular treatment bootstrap. There is NO outbox branch —
/// clinical lookups/opens are online-only (D4-32); the DB is the boundary.

@ProviderFor(ClinicianLookupNotifier)
final clinicianLookupProvider = ClinicianLookupNotifierProvider._();

/// Drives the patient-lookup surface (UI-SPEC §2, ENC-01): resolves a CNIC or a
/// scanned card_token to an identity-only [PatientLookupResult], and OPENs the
/// record through the non-circular treatment bootstrap. There is NO outbox branch —
/// clinical lookups/opens are online-only (D4-32); the DB is the boundary.
final class ClinicianLookupNotifierProvider
    extends $NotifierProvider<ClinicianLookupNotifier, ClinicianLookupState> {
  /// Drives the patient-lookup surface (UI-SPEC §2, ENC-01): resolves a CNIC or a
  /// scanned card_token to an identity-only [PatientLookupResult], and OPENs the
  /// record through the non-circular treatment bootstrap. There is NO outbox branch —
  /// clinical lookups/opens are online-only (D4-32); the DB is the boundary.
  ClinicianLookupNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'clinicianLookupProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$clinicianLookupNotifierHash();

  @$internal
  @override
  ClinicianLookupNotifier create() => ClinicianLookupNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ClinicianLookupState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ClinicianLookupState>(value),
    );
  }
}

String _$clinicianLookupNotifierHash() =>
    r'1165d5c99f2bd2b717213c2f6c28584d94a574e7';

/// Drives the patient-lookup surface (UI-SPEC §2, ENC-01): resolves a CNIC or a
/// scanned card_token to an identity-only [PatientLookupResult], and OPENs the
/// record through the non-circular treatment bootstrap. There is NO outbox branch —
/// clinical lookups/opens are online-only (D4-32); the DB is the boundary.

abstract class _$ClinicianLookupNotifier
    extends $Notifier<ClinicianLookupState> {
  ClinicianLookupState build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<ClinicianLookupState, ClinicianLookupState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ClinicianLookupState, ClinicianLookupState>,
              ClinicianLookupState,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

/// Drives the register-new-patient surface (UI-SPEC §3, ENC-01/D4-07): submits the
/// minimal capture through the explicit provider-registration RPC and routes the
/// outcome — a duplicate CLAIMED CNIC to `alreadyActive` (open existing), a
/// duplicate UNCLAIMED CNIC to `duplicateUnclaimed` (claim-probe). Online-only
/// (D4-32) — NO outbox branch.

@ProviderFor(ClinicianRegisterNotifier)
final clinicianRegisterProvider = ClinicianRegisterNotifierProvider._();

/// Drives the register-new-patient surface (UI-SPEC §3, ENC-01/D4-07): submits the
/// minimal capture through the explicit provider-registration RPC and routes the
/// outcome — a duplicate CLAIMED CNIC to `alreadyActive` (open existing), a
/// duplicate UNCLAIMED CNIC to `duplicateUnclaimed` (claim-probe). Online-only
/// (D4-32) — NO outbox branch.
final class ClinicianRegisterNotifierProvider
    extends
        $NotifierProvider<ClinicianRegisterNotifier, ClinicianRegisterState> {
  /// Drives the register-new-patient surface (UI-SPEC §3, ENC-01/D4-07): submits the
  /// minimal capture through the explicit provider-registration RPC and routes the
  /// outcome — a duplicate CLAIMED CNIC to `alreadyActive` (open existing), a
  /// duplicate UNCLAIMED CNIC to `duplicateUnclaimed` (claim-probe). Online-only
  /// (D4-32) — NO outbox branch.
  ClinicianRegisterNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'clinicianRegisterProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$clinicianRegisterNotifierHash();

  @$internal
  @override
  ClinicianRegisterNotifier create() => ClinicianRegisterNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ClinicianRegisterState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ClinicianRegisterState>(value),
    );
  }
}

String _$clinicianRegisterNotifierHash() =>
    r'fa9ce3d4e5ab7adaab821aa33a5e61be6b60486d';

/// Drives the register-new-patient surface (UI-SPEC §3, ENC-01/D4-07): submits the
/// minimal capture through the explicit provider-registration RPC and routes the
/// outcome — a duplicate CLAIMED CNIC to `alreadyActive` (open existing), a
/// duplicate UNCLAIMED CNIC to `duplicateUnclaimed` (claim-probe). Online-only
/// (D4-32) — NO outbox branch.

abstract class _$ClinicianRegisterNotifier
    extends $Notifier<ClinicianRegisterState> {
  ClinicianRegisterState build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<ClinicianRegisterState, ClinicianRegisterState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ClinicianRegisterState, ClinicianRegisterState>,
              ClinicianRegisterState,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
