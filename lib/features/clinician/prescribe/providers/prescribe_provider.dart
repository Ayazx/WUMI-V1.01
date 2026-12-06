import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../../../pharmacist/domain/medication_safety.dart';
import '../data/prescribe_repository.dart';
import '../domain/market_medication.dart';
import '../domain/prescription_draft.dart';

// The medicine picker reuses the shared CodedCatalogRepository (the "search, not
// free-type" catalog lookup) — re-exported so the prescribe slice imports it from
// one place, exactly like the order slice re-exports it.
export '../../../medical_info/providers/medical_info_provider.dart'
    show codedCatalogRepositoryProvider;

part 'prescribe_provider.g.dart';

/// The identifying argument for one prescribe form (the family key): the in-progress
/// [encounterId] the prescription attaches to (the RPC derives patient/facility FROM it).
/// [priorPrescriptionId] + [partOfEncounterId] + [episodeOfCareId] are the D4-35/36
/// care-thread links — non-null only when this is a REFILL FROM a source visit;
/// threaded silently to the write RPC (the refill→original + follow-up→visit links).
typedef PrescribeArgs = ({
  String encounterId,
  String? priorPrescriptionId,
  String? partOfEncounterId,
  String? episodeOfCareId,
});

/// The injectable [PrescribeRepository]. keepAlive — the shared convention.
@Riverpod(keepAlive: true)
PrescribeRepository prescribeRepository(Ref ref) =>
    PrescribeRepository(ref.watch(supabaseClientProvider));

/// Whether the current caller holds `medication_request.write` — the LIVE, cosmetic
/// gate for the doctor-only prescribe surface (D4-03 / T-04-20; the DB is the real
/// boundary). Reads `public.api_has_permission` directly (the JWT carries NO
/// fine-grained permissions, D-37); a nurse gets false → the neutral permission-
/// denied copy. Fail-open on a null result is unsafe here, but the DB still blocks a
/// nurse's write, so a false-negative only hides the form from a doctor briefly.
@riverpod
Future<bool> canPrescribe(Ref ref) async {
  final supabase = ref.watch(supabaseClientProvider);
  final result = await supabase.rpc(
    'api_has_permission',
    params: {'p_permission': 'medication_request.write', 'p_facility_id': null},
  );
  return result as bool? ?? false;
}

/// The candidate ingredient rxcui the D6-09 prescribe-time RX-02 check names for
/// [med] — its RxNorm code (the candidate-set safety RPC resolves the code to its
/// ingredient set server-side). NULL when the pick is formulary-coded or free-text:
/// there is no RxNorm code to resolve, so the DDI/duplicate compute cannot run in
/// candidate mode, and the advisory panel is simply not shown — the D4-26 allergy
/// engine (which works on the display string) remains the active gate. A miss here
/// never fabricates safety; it declines to advise on an unidentified product.
String? candidateRxcuiFor(SelectedMedication? med) {
  if (med == null) return null;
  if (med.codeSystem != PrescribeRepository.rxnormSystem) return null;
  final code = med.codeCode?.trim();
  return (code == null || code.isEmpty) ? null : code;
}

/// The identifying argument for the prescribe-time safety preview: the [patientId]
/// whose records the check reads (the prescriber holds has_patient_access on an
/// in-progress encounter) + the proposed drug's single RxNorm [rxcui] (the candidate).
typedef PrescribeSafetyArgs = ({String patientId, String rxcui});

/// The D6-09 prescribe-time RX-02 advisory check (candidate-set mode, H7). A plain
/// autoDispose future — a new (patient, drug) fires exactly one audited safety compute
/// and is cached until the drug changes. An error surfaces as [AsyncError] → the panel
/// renders its fail-CLOSED state (advisory: the doctor can still prescribe, the allergy
/// gate still applies). It never fabricates an all-clear.
@riverpod
Future<MedicationSafetyResult> prescribeSafety(
  Ref ref,
  PrescribeSafetyArgs args,
) {
  return ref
      .watch(prescribeRepositoryProvider)
      .checkCandidateSafety(
        patientId: args.patientId,
        candidateIngredientRxcuis: [args.rxcui],
      );
}

/// The immutable state of the prescribe form (composition ⑧): the [draft] (medicine +
/// structured dosage + the recorded override) + write-flow flags. [prescribed] pulses
/// true after a successful write; [actionError] carries the last localized failure
/// (the draft is always kept).
class PrescribeFormState {
  const PrescribeFormState({
    this.draft = const PrescriptionDraft(),
    this.submitting = false,
    this.actionError,
    this.prescribed = false,
    this.visibilityScope = 'global',
    this.targetPharmacyIds = const [],
    this.availablePharmacies,
    this.interactionAcks = const {},
    this.marketProduct,
    this.marketProductReviewed = false,
    this.dispenseUnit = '',
  });

  final PrescriptionDraft draft;
  final bool submitting;
  final PrescribeErrorKind? actionError;
  final bool prescribed;
  final MarketMedication? marketProduct;
  final bool marketProductReviewed;
  final String dispenseUnit;

  bool get marketDosageReady {
    if (marketProduct == null) return true;
    return marketProductReviewed &&
        dispenseUnit.trim().isNotEmpty &&
        draft.frequency.trim().isNotEmpty &&
        _positiveQuantity(draft.dispenseQuantity) &&
        _positiveQuantity(draft.doseQuantity);
  }

  static bool _positiveQuantity(String value) {
    final quantity = num.tryParse(value.trim());
    return quantity != null && quantity.isFinite && quantity > 0;
  }

  /// D6-01 pharmacy-visibility scope: 'global' (any pharmacy — the default) /
  /// 'targeted' (a selected set) / 'named' (one pharmacy).
  final String visibilityScope;

  /// The addressed pharmacy facility ids (empty for 'global'; ≥1 required otherwise).
  final List<String> targetPharmacyIds;

  /// The pickable pharmacies (loaded lazily when a non-global scope is first chosen;
  /// null = not yet loaded).
  final List<PharmacyFacilityOption>? availablePharmacies;

  /// D6-46 prescribe-time interaction acknowledgements, keyed by finding_id (H8) —
  /// the coded reason (+ optional note) the doctor records for a Major/unresolved
  /// advisory finding; persisted with the prescription and surfaced to the pharmacist.
  final Map<String, InteractionAck> interactionAcks;

  /// The non-global scope has at least one target — the RPC RAISEs `no_valid_targets`
  /// otherwise, so this gates the CTA (a real form-validity condition, additive to the
  /// existing allergy gate).
  bool get visibilityValid =>
      visibilityScope == 'global' || targetPharmacyIds.isNotEmpty;

  PrescribeFormState copyWith({
    PrescriptionDraft? draft,
    bool? submitting,
    PrescribeErrorKind? actionError,
    bool clearActionError = false,
    bool? prescribed,
    String? visibilityScope,
    List<String>? targetPharmacyIds,
    List<PharmacyFacilityOption>? availablePharmacies,
    Map<String, InteractionAck>? interactionAcks,
    MarketMedication? marketProduct,
    bool clearMarketProduct = false,
    bool? marketProductReviewed,
    String? dispenseUnit,
  }) => PrescribeFormState(
    draft: draft ?? this.draft,
    submitting: submitting ?? this.submitting,
    actionError: clearActionError ? null : (actionError ?? this.actionError),
    prescribed: prescribed ?? this.prescribed,
    visibilityScope: visibilityScope ?? this.visibilityScope,
    targetPharmacyIds: targetPharmacyIds ?? this.targetPharmacyIds,
    availablePharmacies: availablePharmacies ?? this.availablePharmacies,
    interactionAcks: interactionAcks ?? this.interactionAcks,
    marketProduct: clearMarketProduct
        ? null
        : (marketProduct ?? this.marketProduct),
    marketProductReviewed: marketProductReviewed ?? this.marketProductReviewed,
    dispenseUnit: dispenseUnit ?? this.dispenseUnit,
  );
}

/// Drives the e-prescribe form (RX-01). Online-only (NO outbox branch — a clinical
/// prescription needs a connection, D4-32). Holds the [PrescriptionDraft]; [prescribe]
/// calls `api_create_medication_request` once and keeps the draft on failure. The
/// drug↔allergen match + the CTA gate live in the screen (over the record's
/// allergies); this notifier holds the RECORDED override the screen sets.
@riverpod
class PrescribeNotifier extends _$PrescribeNotifier {
  late PrescribeArgs _args;
  String? _marketRequestKey;

  @override
  PrescribeFormState build(PrescribeArgs args) {
    _args = args;
    return const PrescribeFormState();
  }

  /// Picks a medication. Changing the drug RESETS any prior allergy override AND the
  /// recorded RX-02 interaction acks — a new drug re-opens both the D4-26 gate and the
  /// D6-09 advisory findings (the previous acknowledgements no longer apply, and a
  /// stale ack must never persist against a different drug).
  void selectMedication(SelectedMedication medication) {
    _marketRequestKey = null;
    state = state.copyWith(
      draft: state.draft.copyWith(
        medication: medication,
        allergyOverride: false,
        overrideReason: null,
      ),
      interactionAcks: const {},
      clearMarketProduct: true,
      marketProductReviewed: false,
      dispenseUnit: '',
      clearActionError: true,
      prescribed: false,
    );
  }

  void selectMarketMedication(MarketMedication product) {
    selectMedication(
      SelectedMedication(
        codeSystem: PrescribeRepository.formularySystem,
        codeCode: product.formularyCode,
        display: product.display,
      ),
    );
    state = state.copyWith(marketProduct: product);
  }

  void setMarketProductReviewed(bool reviewed) => state = state.copyWith(
    marketProductReviewed: reviewed,
    clearActionError: true,
  );

  void setDispenseUnit(String value) =>
      state = state.copyWith(dispenseUnit: value, clearActionError: true);

  void clearMedication() {
    _marketRequestKey = null;
    state = state.copyWith(
      draft: state.draft.copyWith(
        medication: null,
        allergyOverride: false,
        overrideReason: null,
      ),
      interactionAcks: const {},
      clearMarketProduct: true,
      marketProductReviewed: false,
      dispenseUnit: '',
      clearActionError: true,
      prescribed: false,
    );
  }

  /// Sets the D6-01 pharmacy-visibility scope. Switching back to 'global' clears any
  /// picked targets (they are meaningless without a non-global scope).
  void setVisibilityScope(String scope) {
    state = state.copyWith(
      visibilityScope: scope,
      targetPharmacyIds: scope == 'global' ? const [] : null,
      clearActionError: true,
    );
  }

  /// Adds/removes a pharmacy from the targeting set. For 'named' (one pharmacy) a pick
  /// REPLACES the prior single selection; for 'targeted' it toggles a multi-select.
  void toggleTargetPharmacy(String pharmacyId) {
    final current = state.targetPharmacyIds;
    final List<String> next;
    if (current.contains(pharmacyId)) {
      next = current.where((id) => id != pharmacyId).toList(growable: false);
    } else if (state.visibilityScope == 'named') {
      next = [pharmacyId];
    } else {
      next = [...current, pharmacyId];
    }
    state = state.copyWith(targetPharmacyIds: next, clearActionError: true);
  }

  /// Loads the pickable pharmacy facilities for the targeting selector (once).
  Future<void> loadPharmacyFacilities() async {
    if (state.availablePharmacies != null) return;
    try {
      final options = await ref
          .read(prescribeRepositoryProvider)
          .listPharmacyFacilities();
      if (!ref.mounted) return;
      state = state.copyWith(availablePharmacies: options);
    } catch (_) {
      // A load failure leaves the picker unpopulated; the doctor can keep the default
      // 'global' scope (the RPC's own default), so a directory hiccup never blocks
      // prescribing.
    }
  }

  /// Records (or replaces) the D6-46 coded reason + optional note for one advisory
  /// finding (keyed by finding_id — H8). A re-edit overwrites the prior value.
  void recordInteractionAck(String findingId, InteractionAck ack) {
    state = state.copyWith(
      interactionAcks: {...state.interactionAcks, findingId: ack},
      clearActionError: true,
    );
  }

  void setDoseQuantity(String v) =>
      _patch(state.draft.copyWith(doseQuantity: v));
  void setDoseUnit(String v) => _patch(state.draft.copyWith(doseUnit: v));
  void setRoute(String v) => _patch(state.draft.copyWith(route: v));
  void setFrequency(String v) => _patch(state.draft.copyWith(frequency: v));
  void setDurationDays(String v) =>
      _patch(state.draft.copyWith(durationDays: v));
  void setDispenseQuantity(String v) =>
      _patch(state.draft.copyWith(dispenseQuantity: v));
  void setRefillsAllowed(String v) =>
      _patch(state.draft.copyWith(refillsAllowed: v));
  void setInstructions(String v) =>
      _patch(state.draft.copyWith(instructions: v));

  /// Records (or clears) the D4-26 allergy override — the [reason] names the matched
  /// allergen(s) so the persisted override is meaningful, never UI-only.
  void setAllergyOverride(bool checked, {String? reason}) {
    state = state.copyWith(
      draft: state.draft.copyWith(
        allergyOverride: checked,
        overrideReason: checked ? reason : null,
      ),
      clearActionError: true,
    );
  }

  void _patch(PrescriptionDraft draft) => state = state.copyWith(
    draft: draft,
    clearActionError: true,
    prescribed: false,
  );

  /// Creates the MedicationRequest. Returns true on success; on failure it surfaces
  /// the typed error and KEEPS the draft. The screen owns the required-dosage +
  /// allergy-gate enablement — [prescribe] trusts the recorded override on the draft.
  ///
  /// [allergiesResolved] is the defense-in-depth allergy-safety gate (D4-26): the
  /// screen passes `true` ONLY once the patient's allergy summary has actually loaded
  /// (data, possibly empty). While it is still loading or has errored, this is `false`
  /// and the write REFUSES — the RPC is never called with the allergy state unknown
  /// (a loading/error state must never masquerade as "no allergies on file"). This
  /// does NOT rely on the screen's `submitEnabled` alone.
  Future<bool> prescribe({
    required bool allergiesResolved,
    List<Map<String, String>>? interactionAck,
    String? interactionOverride,
  }) async {
    final s = state;
    if (s.submitting ||
        !s.draft.hasRequiredDosage ||
        !s.marketDosageReady ||
        !allergiesResolved ||
        !s.visibilityValid) {
      return false;
    }
    state = s.copyWith(
      submitting: true,
      clearActionError: true,
      prescribed: false,
    );

    final repo = ref.read(prescribeRepositoryProvider);
    final d = s.draft;
    try {
      await repo.createPrescription(
        encounterId: _args.encounterId,
        system: d.medication!.codeSystem,
        code: d.medication!.codeCode,
        display: d.medication!.display,
        doseQuantity: _numOrNull(d.doseQuantity),
        doseUnit: _strOrNull(d.doseUnit),
        route: s.marketProduct?.route ?? _strOrNull(d.route),
        frequency: _strOrNull(d.frequency),
        durationDays: _intOrNull(d.durationDays),
        dispenseQuantity: _numOrNull(d.dispenseQuantity),
        refillsAllowed: _intOrNull(d.refillsAllowed),
        instructions: _strOrNull(d.instructions),
        // D4-35/36 silent care-thread links (a refill FROM a visit).
        priorPrescriptionId: _args.priorPrescriptionId,
        partOfEncounterId: _args.partOfEncounterId,
        episodeOfCareId: _args.episodeOfCareId,
        allergyOverride: d.allergyOverride,
        allergyOverrideReason: d.overrideReason,
        // D6-01 pharmacy targeting + D6-09/D6-46 prescribe-time interaction override.
        visibilityScope: s.visibilityScope,
        targetPharmacyIds: s.targetPharmacyIds,
        prescribeInteractionAck: interactionAck,
        prescribeInteractionOverride: interactionOverride,
        marketProduct: s.marketProduct,
        requestKey: s.marketProduct == null
            ? null
            : (_marketRequestKey ??= _newRequestKey()),
        dispenseUnit: s.marketProduct == null
            ? null
            : _strOrNull(s.dispenseUnit),
      );
      if (!ref.mounted) return true;
      state = state.copyWith(submitting: false, prescribed: true);
      return true;
    } on PrescribeException catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(submitting: false, actionError: e.kind);
      return false;
    }
  }

  static String _newRequestKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}'
        '-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static num? _numOrNull(String s) =>
      s.trim().isEmpty ? null : num.tryParse(s.trim());
  static int? _intOrNull(String s) =>
      s.trim().isEmpty ? null : int.tryParse(s.trim());
  static String? _strOrNull(String s) => s.trim().isEmpty ? null : s.trim();
}
