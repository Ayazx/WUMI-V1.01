// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'prescribe_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [PrescribeRepository]. keepAlive — the shared convention.

@ProviderFor(prescribeRepository)
final prescribeRepositoryProvider = PrescribeRepositoryProvider._();

/// The injectable [PrescribeRepository]. keepAlive — the shared convention.

final class PrescribeRepositoryProvider
    extends
        $FunctionalProvider<
          PrescribeRepository,
          PrescribeRepository,
          PrescribeRepository
        >
    with $Provider<PrescribeRepository> {
  /// The injectable [PrescribeRepository]. keepAlive — the shared convention.
  PrescribeRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'prescribeRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$prescribeRepositoryHash();

  @$internal
  @override
  $ProviderElement<PrescribeRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PrescribeRepository create(Ref ref) {
    return prescribeRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PrescribeRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PrescribeRepository>(value),
    );
  }
}

String _$prescribeRepositoryHash() =>
    r'aeed6f36119dc3235e9822dfbccfd5e94c6783ac';

/// Whether the current caller holds `medication_request.write` — the LIVE, cosmetic
/// gate for the doctor-only prescribe surface (D4-03 / T-04-20; the DB is the real
/// boundary). Reads `public.api_has_permission` directly (the JWT carries NO
/// fine-grained permissions, D-37); a nurse gets false → the neutral permission-
/// denied copy. Fail-open on a null result is unsafe here, but the DB still blocks a
/// nurse's write, so a false-negative only hides the form from a doctor briefly.

@ProviderFor(canPrescribe)
final canPrescribeProvider = CanPrescribeProvider._();

/// Whether the current caller holds `medication_request.write` — the LIVE, cosmetic
/// gate for the doctor-only prescribe surface (D4-03 / T-04-20; the DB is the real
/// boundary). Reads `public.api_has_permission` directly (the JWT carries NO
/// fine-grained permissions, D-37); a nurse gets false → the neutral permission-
/// denied copy. Fail-open on a null result is unsafe here, but the DB still blocks a
/// nurse's write, so a false-negative only hides the form from a doctor briefly.

final class CanPrescribeProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// Whether the current caller holds `medication_request.write` — the LIVE, cosmetic
  /// gate for the doctor-only prescribe surface (D4-03 / T-04-20; the DB is the real
  /// boundary). Reads `public.api_has_permission` directly (the JWT carries NO
  /// fine-grained permissions, D-37); a nurse gets false → the neutral permission-
  /// denied copy. Fail-open on a null result is unsafe here, but the DB still blocks a
  /// nurse's write, so a false-negative only hides the form from a doctor briefly.
  CanPrescribeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'canPrescribeProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$canPrescribeHash();

  @$internal
  @override
  $FutureProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<bool> create(Ref ref) {
    return canPrescribe(ref);
  }
}

String _$canPrescribeHash() => r'31220c1f518bb64d6e08ea58fc9c8f7b5cfc420b';

/// The D6-09 prescribe-time RX-02 advisory check (candidate-set mode, H7). A plain
/// autoDispose future — a new (patient, drug) fires exactly one audited safety compute
/// and is cached until the drug changes. An error surfaces as [AsyncError] → the panel
/// renders its fail-CLOSED state (advisory: the doctor can still prescribe, the allergy
/// gate still applies). It never fabricates an all-clear.

@ProviderFor(prescribeSafety)
final prescribeSafetyProvider = PrescribeSafetyFamily._();

/// The D6-09 prescribe-time RX-02 advisory check (candidate-set mode, H7). A plain
/// autoDispose future — a new (patient, drug) fires exactly one audited safety compute
/// and is cached until the drug changes. An error surfaces as [AsyncError] → the panel
/// renders its fail-CLOSED state (advisory: the doctor can still prescribe, the allergy
/// gate still applies). It never fabricates an all-clear.

final class PrescribeSafetyProvider
    extends
        $FunctionalProvider<
          AsyncValue<MedicationSafetyResult>,
          MedicationSafetyResult,
          FutureOr<MedicationSafetyResult>
        >
    with
        $FutureModifier<MedicationSafetyResult>,
        $FutureProvider<MedicationSafetyResult> {
  /// The D6-09 prescribe-time RX-02 advisory check (candidate-set mode, H7). A plain
  /// autoDispose future — a new (patient, drug) fires exactly one audited safety compute
  /// and is cached until the drug changes. An error surfaces as [AsyncError] → the panel
  /// renders its fail-CLOSED state (advisory: the doctor can still prescribe, the allergy
  /// gate still applies). It never fabricates an all-clear.
  PrescribeSafetyProvider._({
    required PrescribeSafetyFamily super.from,
    required PrescribeSafetyArgs super.argument,
  }) : super(
         retry: null,
         name: r'prescribeSafetyProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$prescribeSafetyHash();

  @override
  String toString() {
    return r'prescribeSafetyProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<MedicationSafetyResult> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<MedicationSafetyResult> create(Ref ref) {
    final argument = this.argument as PrescribeSafetyArgs;
    return prescribeSafety(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is PrescribeSafetyProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$prescribeSafetyHash() => r'b724cb1c059b63cdffe04ba9b7ddcb8c9bac8f20';

/// The D6-09 prescribe-time RX-02 advisory check (candidate-set mode, H7). A plain
/// autoDispose future — a new (patient, drug) fires exactly one audited safety compute
/// and is cached until the drug changes. An error surfaces as [AsyncError] → the panel
/// renders its fail-CLOSED state (advisory: the doctor can still prescribe, the allergy
/// gate still applies). It never fabricates an all-clear.

final class PrescribeSafetyFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<MedicationSafetyResult>,
          PrescribeSafetyArgs
        > {
  PrescribeSafetyFamily._()
    : super(
        retry: null,
        name: r'prescribeSafetyProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The D6-09 prescribe-time RX-02 advisory check (candidate-set mode, H7). A plain
  /// autoDispose future — a new (patient, drug) fires exactly one audited safety compute
  /// and is cached until the drug changes. An error surfaces as [AsyncError] → the panel
  /// renders its fail-CLOSED state (advisory: the doctor can still prescribe, the allergy
  /// gate still applies). It never fabricates an all-clear.

  PrescribeSafetyProvider call(PrescribeSafetyArgs args) =>
      PrescribeSafetyProvider._(argument: args, from: this);

  @override
  String toString() => r'prescribeSafetyProvider';
}

/// Drives the e-prescribe form (RX-01). Online-only (NO outbox branch — a clinical
/// prescription needs a connection, D4-32). Holds the [PrescriptionDraft]; [prescribe]
/// calls `api_create_medication_request` once and keeps the draft on failure. The
/// drug↔allergen match + the CTA gate live in the screen (over the record's
/// allergies); this notifier holds the RECORDED override the screen sets.

@ProviderFor(PrescribeNotifier)
final prescribeProvider = PrescribeNotifierFamily._();

/// Drives the e-prescribe form (RX-01). Online-only (NO outbox branch — a clinical
/// prescription needs a connection, D4-32). Holds the [PrescriptionDraft]; [prescribe]
/// calls `api_create_medication_request` once and keeps the draft on failure. The
/// drug↔allergen match + the CTA gate live in the screen (over the record's
/// allergies); this notifier holds the RECORDED override the screen sets.
final class PrescribeNotifierProvider
    extends $NotifierProvider<PrescribeNotifier, PrescribeFormState> {
  /// Drives the e-prescribe form (RX-01). Online-only (NO outbox branch — a clinical
  /// prescription needs a connection, D4-32). Holds the [PrescriptionDraft]; [prescribe]
  /// calls `api_create_medication_request` once and keeps the draft on failure. The
  /// drug↔allergen match + the CTA gate live in the screen (over the record's
  /// allergies); this notifier holds the RECORDED override the screen sets.
  PrescribeNotifierProvider._({
    required PrescribeNotifierFamily super.from,
    required PrescribeArgs super.argument,
  }) : super(
         retry: null,
         name: r'prescribeProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$prescribeNotifierHash();

  @override
  String toString() {
    return r'prescribeProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PrescribeNotifier create() => PrescribeNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PrescribeFormState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PrescribeFormState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PrescribeNotifierProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$prescribeNotifierHash() => r'9e256b121350177bfd8bd9911a759ba2bd3dc88e';

/// Drives the e-prescribe form (RX-01). Online-only (NO outbox branch — a clinical
/// prescription needs a connection, D4-32). Holds the [PrescriptionDraft]; [prescribe]
/// calls `api_create_medication_request` once and keeps the draft on failure. The
/// drug↔allergen match + the CTA gate live in the screen (over the record's
/// allergies); this notifier holds the RECORDED override the screen sets.

final class PrescribeNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          PrescribeNotifier,
          PrescribeFormState,
          PrescribeFormState,
          PrescribeFormState,
          PrescribeArgs
        > {
  PrescribeNotifierFamily._()
    : super(
        retry: null,
        name: r'prescribeProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Drives the e-prescribe form (RX-01). Online-only (NO outbox branch — a clinical
  /// prescription needs a connection, D4-32). Holds the [PrescriptionDraft]; [prescribe]
  /// calls `api_create_medication_request` once and keeps the draft on failure. The
  /// drug↔allergen match + the CTA gate live in the screen (over the record's
  /// allergies); this notifier holds the RECORDED override the screen sets.

  PrescribeNotifierProvider call(PrescribeArgs args) =>
      PrescribeNotifierProvider._(argument: args, from: this);

  @override
  String toString() => r'prescribeProvider';
}

/// Drives the e-prescribe form (RX-01). Online-only (NO outbox branch — a clinical
/// prescription needs a connection, D4-32). Holds the [PrescriptionDraft]; [prescribe]
/// calls `api_create_medication_request` once and keeps the draft on failure. The
/// drug↔allergen match + the CTA gate live in the screen (over the record's
/// allergies); this notifier holds the RECORDED override the screen sets.

abstract class _$PrescribeNotifier extends $Notifier<PrescribeFormState> {
  late final _$args = ref.$arg as PrescribeArgs;
  PrescribeArgs get args => _$args;

  PrescribeFormState build(PrescribeArgs args);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<PrescribeFormState, PrescribeFormState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PrescribeFormState, PrescribeFormState>,
              PrescribeFormState,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
