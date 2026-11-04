// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pharmacy_dispense_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The injectable [PharmacyDispenseRepository]. keepAlive — the shared convention, and
/// the **keepAlive surface every preview/dispense routes through** (never an
/// autoDispose notifier method invoked from a transient re-auth sheet — the
/// DF-56/DF-63 disposed-`Ref` foot-gun, M-012). Mirrors [labResultRepositoryProvider].

@ProviderFor(pharmacyDispenseRepository)
final pharmacyDispenseRepositoryProvider =
    PharmacyDispenseRepositoryProvider._();

/// The injectable [PharmacyDispenseRepository]. keepAlive — the shared convention, and
/// the **keepAlive surface every preview/dispense routes through** (never an
/// autoDispose notifier method invoked from a transient re-auth sheet — the
/// DF-56/DF-63 disposed-`Ref` foot-gun, M-012). Mirrors [labResultRepositoryProvider].

final class PharmacyDispenseRepositoryProvider
    extends
        $FunctionalProvider<
          PharmacyDispenseRepository,
          PharmacyDispenseRepository,
          PharmacyDispenseRepository
        >
    with $Provider<PharmacyDispenseRepository> {
  /// The injectable [PharmacyDispenseRepository]. keepAlive — the shared convention, and
  /// the **keepAlive surface every preview/dispense routes through** (never an
  /// autoDispose notifier method invoked from a transient re-auth sheet — the
  /// DF-56/DF-63 disposed-`Ref` foot-gun, M-012). Mirrors [labResultRepositoryProvider].
  PharmacyDispenseRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pharmacyDispenseRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pharmacyDispenseRepositoryHash();

  @$internal
  @override
  $ProviderElement<PharmacyDispenseRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PharmacyDispenseRepository create(Ref ref) {
    return pharmacyDispenseRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PharmacyDispenseRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PharmacyDispenseRepository>(value),
    );
  }
}

String _$pharmacyDispenseRepositoryHash() =>
    r'c96e83060bc856cbb1d6987e704c5a0691b98882';

/// The draftable dispense-form notifier (RX-04, UI-SPEC §3) — the `lab_result_provider`
/// draftable shape, family-keyed by the `medication_requests` id, over a
/// [DispenseDraft] bootstrap (detail + fill state + safety preview). **keepAlive** so
/// the in-progress dispense form + the interaction acks survive backgrounding + a
/// failed dispense + a re-auth failure (never-lose-input, FND-07).
///
/// The dispense form has no per-field server write-through (unlike the labs per-row
/// upsert): the ONLY write is the final `api_dispense_medication`, done by the SCREEN
/// against the keepAlive [pharmacyDispenseRepositoryProvider] directly. This notifier
/// holds the form state (always current in memory) and reconciles the safety preview.

@ProviderFor(PharmacyDispenseNotifier)
final pharmacyDispenseProvider = PharmacyDispenseNotifierFamily._();

/// The draftable dispense-form notifier (RX-04, UI-SPEC §3) — the `lab_result_provider`
/// draftable shape, family-keyed by the `medication_requests` id, over a
/// [DispenseDraft] bootstrap (detail + fill state + safety preview). **keepAlive** so
/// the in-progress dispense form + the interaction acks survive backgrounding + a
/// failed dispense + a re-auth failure (never-lose-input, FND-07).
///
/// The dispense form has no per-field server write-through (unlike the labs per-row
/// upsert): the ONLY write is the final `api_dispense_medication`, done by the SCREEN
/// against the keepAlive [pharmacyDispenseRepositoryProvider] directly. This notifier
/// holds the form state (always current in memory) and reconciles the safety preview.
final class PharmacyDispenseNotifierProvider
    extends $AsyncNotifierProvider<PharmacyDispenseNotifier, DispenseDraft> {
  /// The draftable dispense-form notifier (RX-04, UI-SPEC §3) — the `lab_result_provider`
  /// draftable shape, family-keyed by the `medication_requests` id, over a
  /// [DispenseDraft] bootstrap (detail + fill state + safety preview). **keepAlive** so
  /// the in-progress dispense form + the interaction acks survive backgrounding + a
  /// failed dispense + a re-auth failure (never-lose-input, FND-07).
  ///
  /// The dispense form has no per-field server write-through (unlike the labs per-row
  /// upsert): the ONLY write is the final `api_dispense_medication`, done by the SCREEN
  /// against the keepAlive [pharmacyDispenseRepositoryProvider] directly. This notifier
  /// holds the form state (always current in memory) and reconciles the safety preview.
  PharmacyDispenseNotifierProvider._({
    required PharmacyDispenseNotifierFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'pharmacyDispenseProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$pharmacyDispenseNotifierHash();

  @override
  String toString() {
    return r'pharmacyDispenseProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PharmacyDispenseNotifier create() => PharmacyDispenseNotifier();

  @override
  bool operator ==(Object other) {
    return other is PharmacyDispenseNotifierProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$pharmacyDispenseNotifierHash() =>
    r'a1afe50268ff3c1b02d574622702d3458a6bea6f';

/// The draftable dispense-form notifier (RX-04, UI-SPEC §3) — the `lab_result_provider`
/// draftable shape, family-keyed by the `medication_requests` id, over a
/// [DispenseDraft] bootstrap (detail + fill state + safety preview). **keepAlive** so
/// the in-progress dispense form + the interaction acks survive backgrounding + a
/// failed dispense + a re-auth failure (never-lose-input, FND-07).
///
/// The dispense form has no per-field server write-through (unlike the labs per-row
/// upsert): the ONLY write is the final `api_dispense_medication`, done by the SCREEN
/// against the keepAlive [pharmacyDispenseRepositoryProvider] directly. This notifier
/// holds the form state (always current in memory) and reconciles the safety preview.

final class PharmacyDispenseNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          PharmacyDispenseNotifier,
          AsyncValue<DispenseDraft>,
          DispenseDraft,
          FutureOr<DispenseDraft>,
          String
        > {
  PharmacyDispenseNotifierFamily._()
    : super(
        retry: null,
        name: r'pharmacyDispenseProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// The draftable dispense-form notifier (RX-04, UI-SPEC §3) — the `lab_result_provider`
  /// draftable shape, family-keyed by the `medication_requests` id, over a
  /// [DispenseDraft] bootstrap (detail + fill state + safety preview). **keepAlive** so
  /// the in-progress dispense form + the interaction acks survive backgrounding + a
  /// failed dispense + a re-auth failure (never-lose-input, FND-07).
  ///
  /// The dispense form has no per-field server write-through (unlike the labs per-row
  /// upsert): the ONLY write is the final `api_dispense_medication`, done by the SCREEN
  /// against the keepAlive [pharmacyDispenseRepositoryProvider] directly. This notifier
  /// holds the form state (always current in memory) and reconciles the safety preview.

  PharmacyDispenseNotifierProvider call(String medicationRequestId) =>
      PharmacyDispenseNotifierProvider._(
        argument: medicationRequestId,
        from: this,
      );

  @override
  String toString() => r'pharmacyDispenseProvider';
}

/// The draftable dispense-form notifier (RX-04, UI-SPEC §3) — the `lab_result_provider`
/// draftable shape, family-keyed by the `medication_requests` id, over a
/// [DispenseDraft] bootstrap (detail + fill state + safety preview). **keepAlive** so
/// the in-progress dispense form + the interaction acks survive backgrounding + a
/// failed dispense + a re-auth failure (never-lose-input, FND-07).
///
/// The dispense form has no per-field server write-through (unlike the labs per-row
/// upsert): the ONLY write is the final `api_dispense_medication`, done by the SCREEN
/// against the keepAlive [pharmacyDispenseRepositoryProvider] directly. This notifier
/// holds the form state (always current in memory) and reconciles the safety preview.

abstract class _$PharmacyDispenseNotifier
    extends $AsyncNotifier<DispenseDraft> {
  late final _$args = ref.$arg as String;
  String get medicationRequestId => _$args;

  FutureOr<DispenseDraft> build(String medicationRequestId);
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<DispenseDraft>, DispenseDraft>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<DispenseDraft>, DispenseDraft>,
              AsyncValue<DispenseDraft>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, () => build(_$args));
  }
}
