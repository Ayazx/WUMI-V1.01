// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'clinician_record_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [ClinicianRecordRepository] (ENC-03). keepAlive — mirrors
/// [clinicianLookupRepositoryProvider]'s convention.

@ProviderFor(clinicianRecordRepository)
final clinicianRecordRepositoryProvider = ClinicianRecordRepositoryProvider._();

/// The injectable [ClinicianRecordRepository] (ENC-03). keepAlive — mirrors
/// [clinicianLookupRepositoryProvider]'s convention.

final class ClinicianRecordRepositoryProvider
    extends
        $FunctionalProvider<
          ClinicianRecordRepository,
          ClinicianRecordRepository,
          ClinicianRecordRepository
        >
    with $Provider<ClinicianRecordRepository> {
  /// The injectable [ClinicianRecordRepository] (ENC-03). keepAlive — mirrors
  /// [clinicianLookupRepositoryProvider]'s convention.
  ClinicianRecordRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'clinicianRecordRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$clinicianRecordRepositoryHash();

  @$internal
  @override
  $ProviderElement<ClinicianRecordRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ClinicianRecordRepository create(Ref ref) {
    return clinicianRecordRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ClinicianRecordRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ClinicianRecordRepository>(value),
    );
  }
}

String _$clinicianRecordRepositoryHash() =>
    r'1dd7f3d9cb289e610d5a6fdba42f33639e87faa8';

/// Loads the ENC-03 point-of-care summary + timeline for [patientId], THREADING
/// the open's [correlationId] so the summary read reuses the bootstrap's single
/// audited READ (D4-10). NO outbox — a cross-actor read is online-only (D4-32).
/// A failure surfaces as an [AsyncError] carrying [ClinicianRecordException] which
/// the screen renders as the specific error + Retry.

@ProviderFor(ClinicianRecordNotifier)
final clinicianRecordProvider = ClinicianRecordNotifierFamily._();

/// Loads the ENC-03 point-of-care summary + timeline for [patientId], THREADING
/// the open's [correlationId] so the summary read reuses the bootstrap's single
/// audited READ (D4-10). NO outbox — a cross-actor read is online-only (D4-32).
/// A failure surfaces as an [AsyncError] carrying [ClinicianRecordException] which
/// the screen renders as the specific error + Retry.
final class ClinicianRecordNotifierProvider
    extends $AsyncNotifierProvider<ClinicianRecordNotifier, ClinicianSummary> {
  /// Loads the ENC-03 point-of-care summary + timeline for [patientId], THREADING
  /// the open's [correlationId] so the summary read reuses the bootstrap's single
  /// audited READ (D4-10). NO outbox — a cross-actor read is online-only (D4-32).
  /// A failure surfaces as an [AsyncError] carrying [ClinicianRecordException] which
  /// the screen renders as the specific error + Retry.
  ClinicianRecordNotifierProvider._({
    required ClinicianRecordNotifierFamily super.from,
    required (String, String?) super.argument,
  }) : super(
         retry: null,
         name: r'clinicianRecordProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$clinicianRecordNotifierHash();

  @override
  String toString() {
    return r'clinicianRecordProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  ClinicianRecordNotifier create() => ClinicianRecordNotifier();

  @override
  bool operator ==(Object other) {
    return other is ClinicianRecordNotifierProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$clinicianRecordNotifierHash() =>
    r'd2d251a60e95cb5c0b7c2d778cea9d3582dd8343';

/// Loads the ENC-03 point-of-care summary + timeline for [patientId], THREADING
/// the open's [correlationId] so the summary read reuses the bootstrap's single
/// audited READ (D4-10). NO outbox — a cross-actor read is online-only (D4-32).
/// A failure surfaces as an [AsyncError] carrying [ClinicianRecordException] which
/// the screen renders as the specific error + Retry.

final class ClinicianRecordNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          ClinicianRecordNotifier,
          AsyncValue<ClinicianSummary>,
          ClinicianSummary,
          FutureOr<ClinicianSummary>,
          (String, String?)
        > {
  ClinicianRecordNotifierFamily._()
    : super(
        retry: null,
        name: r'clinicianRecordProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Loads the ENC-03 point-of-care summary + timeline for [patientId], THREADING
  /// the open's [correlationId] so the summary read reuses the bootstrap's single
  /// audited READ (D4-10). NO outbox — a cross-actor read is online-only (D4-32).
  /// A failure surfaces as an [AsyncError] carrying [ClinicianRecordException] which
  /// the screen renders as the specific error + Retry.

  ClinicianRecordNotifierProvider call(
    String patientId,
    String? correlationId,
  ) => ClinicianRecordNotifierProvider._(
    argument: (patientId, correlationId),
    from: this,
  );

  @override
  String toString() => r'clinicianRecordProvider';
}

/// Loads the ENC-03 point-of-care summary + timeline for [patientId], THREADING
/// the open's [correlationId] so the summary read reuses the bootstrap's single
/// audited READ (D4-10). NO outbox — a cross-actor read is online-only (D4-32).
/// A failure surfaces as an [AsyncError] carrying [ClinicianRecordException] which
/// the screen renders as the specific error + Retry.

abstract class _$ClinicianRecordNotifier
    extends $AsyncNotifier<ClinicianSummary> {
  late final _$args = ref.$arg as (String, String?);
  String get patientId => _$args.$1;
  String? get correlationId => _$args.$2;

  FutureOr<ClinicianSummary> build(String patientId, String? correlationId);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<ClinicianSummary>, ClinicianSummary>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<ClinicianSummary>, ClinicianSummary>,
              AsyncValue<ClinicianSummary>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args.$1, _$args.$2));
  }
}

/// Resolves the patient's identity (name / DoB / CNIC) for a DEEP-LINK open (the
/// debug jump-menu), where the bootstrap's identity projection was not passed via
/// GoRouter `extra`. In the real lookup→open flow the identity arrives with the
/// bootstrap so this provider is never read (keeping the open to one READ).

@ProviderFor(clinicianIdentity)
final clinicianIdentityProvider = ClinicianIdentityFamily._();

/// Resolves the patient's identity (name / DoB / CNIC) for a DEEP-LINK open (the
/// debug jump-menu), where the bootstrap's identity projection was not passed via
/// GoRouter `extra`. In the real lookup→open flow the identity arrives with the
/// bootstrap so this provider is never read (keeping the open to one READ).

final class ClinicianIdentityProvider
    extends
        $FunctionalProvider<
          AsyncValue<Map<String, dynamic>>,
          Map<String, dynamic>,
          FutureOr<Map<String, dynamic>>
        >
    with
        $FutureModifier<Map<String, dynamic>>,
        $FutureProvider<Map<String, dynamic>> {
  /// Resolves the patient's identity (name / DoB / CNIC) for a DEEP-LINK open (the
  /// debug jump-menu), where the bootstrap's identity projection was not passed via
  /// GoRouter `extra`. In the real lookup→open flow the identity arrives with the
  /// bootstrap so this provider is never read (keeping the open to one READ).
  ClinicianIdentityProvider._({
    required ClinicianIdentityFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'clinicianIdentityProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$clinicianIdentityHash();

  @override
  String toString() {
    return r'clinicianIdentityProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<Map<String, dynamic>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Map<String, dynamic>> create(Ref ref) {
    final argument = this.argument as String;
    return clinicianIdentity(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is ClinicianIdentityProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$clinicianIdentityHash() => r'e92698a4ce357f9c4e8f7bb68fccbc4ecc41004b';

/// Resolves the patient's identity (name / DoB / CNIC) for a DEEP-LINK open (the
/// debug jump-menu), where the bootstrap's identity projection was not passed via
/// GoRouter `extra`. In the real lookup→open flow the identity arrives with the
/// bootstrap so this provider is never read (keeping the open to one READ).

final class ClinicianIdentityFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<Map<String, dynamic>>, String> {
  ClinicianIdentityFamily._()
    : super(
        retry: null,
        name: r'clinicianIdentityProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Resolves the patient's identity (name / DoB / CNIC) for a DEEP-LINK open (the
  /// debug jump-menu), where the bootstrap's identity projection was not passed via
  /// GoRouter `extra`. In the real lookup→open flow the identity arrives with the
  /// bootstrap so this provider is never read (keeping the open to one READ).

  ClinicianIdentityProvider call(String patientId) =>
      ClinicianIdentityProvider._(argument: patientId, from: this);

  @override
  String toString() => r'clinicianIdentityProvider';
}
