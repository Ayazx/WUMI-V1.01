// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'patient_identity_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [PatientRepository] (AUTH-05). keepAlive — identity is
/// account-global, mirrors [mfaRepositoryProvider]'s convention.

@ProviderFor(patientRepository)
final patientRepositoryProvider = PatientRepositoryProvider._();

/// The injectable [PatientRepository] (AUTH-05). keepAlive — identity is
/// account-global, mirrors [mfaRepositoryProvider]'s convention.

final class PatientRepositoryProvider
    extends
        $FunctionalProvider<
          PatientRepository,
          PatientRepository,
          PatientRepository
        >
    with $Provider<PatientRepository> {
  /// The injectable [PatientRepository] (AUTH-05). keepAlive — identity is
  /// account-global, mirrors [mfaRepositoryProvider]'s convention.
  PatientRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'patientRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$patientRepositoryHash();

  @$internal
  @override
  $ProviderElement<PatientRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PatientRepository create(Ref ref) {
    return patientRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PatientRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PatientRepository>(value),
    );
  }
}

String _$patientRepositoryHash() => r'49baad08ed794f97ec59e0b878bd48ad498a9ab4';

/// Drives the identity-capture screen (Plan 05 §A1): loads the caller's
/// current identity and exposes [saveIdentity], which calls
/// `api_save_patient_identity` via [PatientRepository] and, on the
/// [cnicMatchesExisting] signal, surfaces the claim-probe routing state
/// instead of a generic error.

@ProviderFor(PatientIdentityNotifier)
final patientIdentityProvider = PatientIdentityNotifierProvider._();

/// Drives the identity-capture screen (Plan 05 §A1): loads the caller's
/// current identity and exposes [saveIdentity], which calls
/// `api_save_patient_identity` via [PatientRepository] and, on the
/// [cnicMatchesExisting] signal, surfaces the claim-probe routing state
/// instead of a generic error.
final class PatientIdentityNotifierProvider
    extends
        $AsyncNotifierProvider<PatientIdentityNotifier, PatientIdentityState> {
  /// Drives the identity-capture screen (Plan 05 §A1): loads the caller's
  /// current identity and exposes [saveIdentity], which calls
  /// `api_save_patient_identity` via [PatientRepository] and, on the
  /// [cnicMatchesExisting] signal, surfaces the claim-probe routing state
  /// instead of a generic error.
  PatientIdentityNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'patientIdentityProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$patientIdentityNotifierHash();

  @$internal
  @override
  PatientIdentityNotifier create() => PatientIdentityNotifier();
}

String _$patientIdentityNotifierHash() =>
    r'a5e759902a304dcd5fecd9d22f247c0f10f1eeaf';

/// Drives the identity-capture screen (Plan 05 §A1): loads the caller's
/// current identity and exposes [saveIdentity], which calls
/// `api_save_patient_identity` via [PatientRepository] and, on the
/// [cnicMatchesExisting] signal, surfaces the claim-probe routing state
/// instead of a generic error.

abstract class _$PatientIdentityNotifier
    extends $AsyncNotifier<PatientIdentityState> {
  FutureOr<PatientIdentityState> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<PatientIdentityState>, PatientIdentityState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<PatientIdentityState>,
                PatientIdentityState
              >,
              AsyncValue<PatientIdentityState>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
