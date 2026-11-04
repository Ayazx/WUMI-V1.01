import '../../clinician/orders/domain/service_order.dart' show OrderPriority;
import 'dispense_fill.dart';
import 'medication_safety.dart';
import 'pharmacy_prescription_detail.dart';

/// The draftable dispense-form model (RX-04, UI-SPEC §3) — a plain-immutable class
/// (NOT `@freezed`, the Freezed-3 manual-fromJson delegation trap; mirrors
/// [PharmacyPrescriptionDetail] / [LabResultDraft]) assembled by
/// [PharmacyDispenseRepository.loadDraft] from THREE reads:
///   1. `api_get_pharmacy_prescription_detail` (…0101) → the revealed header
///      (drug + PLAIN structured dosage + decrypted instructions + age/sex + refills);
///   2. `api_get_dispense_draft` (…0106) → the fill-episode state (the next fill,
///      the balance owed within it, the dispense count, the canonical unit);
///   3. `api_check_medication_safety` (…0104/…0111) → the safety preview the RX-02
///      panel renders and the CTA gate reads.
///
/// It also carries the in-progress dispense-FORM entries (quantity / unit /
/// substitution) and the interaction acks (keyed by finding_id — H8), all held in the
/// **keepAlive** provider so they survive backgrounding / a failed write / a re-auth
/// failure (never-lose-input, FND-07). The dispense form has no per-field server
/// write-through (unlike the labs per-row upsert) — the ONLY write is the final
/// `api_dispense_medication`, so the draft is always current in memory and the
/// [dirtyKeys] set tracks which fields were edited/re-edited since load (the C-1
/// flush concept: a re-edited value is the DIRTY value the submit sends — M-024).
class DispenseDraft {
  const DispenseDraft({
    required this.medicationRequestId,
    required this.detail,
    required this.idempotencyKey,
    this.scriptDispenseUnit,
    this.fillsAuthorized = 1,
    this.fillNumberNext = 1,
    this.dispenseCount = 0,
    this.dispensedTotal = 0,
    this.balanceThisFill,
    this.prescriptionStatus,
    this.fills = const [],
    this.quantityValue,
    this.quantityUnit,
    this.dispensedBrandText,
    this.dispensedIngredientRxcuis = const [],
    this.safety,
    this.safetyFailed = false,
    this.acks = const {},
    this.dirtyKeys = const {},
  });

  /// The `medication_requests` id (the route `:id`) — the claimed script.
  final String medicationRequestId;

  /// The revealed prescription header (drug + structured dosage + instructions +
  /// age/sex + refills), from the audited post-claim read (…0101).
  final PharmacyPrescriptionDetail detail;

  /// A client-generated, per-draft-session STABLE idempotency key (H2). A retry of the
  /// same dispense (a dropped connection after the write) reuses it → idempotent
  /// replay, never a double dispense.
  final String idempotencyKey;

  // ── Fill-episode state (api_get_dispense_draft, …0106) ─────────────────────
  /// The canonical dispense unit the script established (null until the first
  /// completed dispense sets it). When set, [quantityUnit] must match it.
  final String? scriptDispenseUnit;

  /// The total authorised fills (`refills_allowed + 1`).
  final int fillsAuthorized;

  /// The fill episode the NEXT dispense joins.
  final int fillNumberNext;

  /// The count of completed dispenses so far (D6-16 "dispensed n×", open-ended scripts).
  final int dispenseCount;

  /// The total quantity dispensed so far across completed dispenses.
  final num dispensedTotal;

  /// The balance owed WITHIN the next fill (the number the Resume screen pre-fills).
  /// NULL, never 0, on an open-ended script (the balance is genuinely unknown).
  final num? balanceThisFill;

  /// The current prescription status (active / on-hold / …).
  final String? prescriptionStatus;

  /// The dispense ROWS so far on this script (the RPC's `dispenses` array) — the fill
  /// history rendered on the dispense screen, each carrying its `medication_dispenses.id`
  /// so the D6-17 "Correct a dispense" affordance has a target. Corrected rows are
  /// present, flagged `entered-in-error`, never hidden (D6-17).
  final List<DispenseFill> fills;

  // ── Dispense-form entries ──────────────────────────────────────────────────
  /// The quantity to dispense NOW (partial fills supported — D6-12).
  final num? quantityValue;

  /// The unit `dispense_quantity` is counted in (e.g. "tablet"). NOT the dose
  /// strength unit (`dose_unit` = "mg").
  final String? quantityUnit;

  /// The actually-dispensed product, if substituted (D6-14 — an honest free-text
  /// brand; NO fabricated DRAP code, DF-50).
  final String? dispensedBrandText;

  /// The dispensed product's ingredient RXCUIs, for the H4 re-preview against the
  /// actually-dispensed product. Empty in v1 (a free-text brand is not client-
  /// resolvable — the brand→ingredient catalog is deferred, DF-50); the mechanism is
  /// wired so a future coded substitution flows straight through.
  final List<String> dispensedIngredientRxcuis;

  // ── Safety preview + acks ──────────────────────────────────────────────────
  /// The RX-02 safety result the panel renders. Null while loading OR when the check
  /// could not run (see [safetyFailed]).
  final MedicationSafetyResult? safety;

  /// True iff the safety check could NOT run (engine/dataset error, offline) — the
  /// panel fails CLOSED (CTA blocked + Retry), never a blind dispense.
  final bool safetyFailed;

  /// The recorded coded reasons + optional notes, keyed by `finding_id` (H8).
  final Map<String, InteractionAck> acks;

  /// The form/ack keys edited since load (the C-1 dirty-flush concept, M-024).
  final Set<String> dirtyKeys;

  // ── Convenience ────────────────────────────────────────────────────────────
  OrderPriority get priority => detail.priority;

  /// The safety-gate decision the Dispense CTA reads — MIRRORS the server's
  /// fail-CLOSED contract. Fails closed when the check could not run.
  bool get safetyGateOk =>
      !safetyFailed && canDispense(safety, acks);

  /// The `p_expected_result_digest` sent on submit — H8 preview→submit drift
  /// detection (`safety_findings_changed`).
  String? get resultDigest => safety?.resultDigest;

  /// The effective unit for the dispense (the pharmacist-entered unit, else the
  /// script's established unit).
  String? get effectiveUnit {
    final u = quantityUnit?.trim();
    if (u != null && u.isNotEmpty) return u;
    return scriptDispenseUnit;
  }

  DispenseDraft copyWith({
    String? scriptDispenseUnit,
    int? fillsAuthorized,
    int? fillNumberNext,
    int? dispenseCount,
    num? dispensedTotal,
    num? balanceThisFill,
    bool clearBalance = false,
    String? prescriptionStatus,
    List<DispenseFill>? fills,
    num? quantityValue,
    bool clearQuantity = false,
    String? quantityUnit,
    bool clearUnit = false,
    String? dispensedBrandText,
    bool clearBrand = false,
    List<String>? dispensedIngredientRxcuis,
    MedicationSafetyResult? safety,
    bool clearSafety = false,
    bool? safetyFailed,
    Map<String, InteractionAck>? acks,
    Set<String>? dirtyKeys,
  }) =>
      DispenseDraft(
        medicationRequestId: medicationRequestId,
        detail: detail,
        idempotencyKey: idempotencyKey,
        scriptDispenseUnit: scriptDispenseUnit ?? this.scriptDispenseUnit,
        fillsAuthorized: fillsAuthorized ?? this.fillsAuthorized,
        fillNumberNext: fillNumberNext ?? this.fillNumberNext,
        dispenseCount: dispenseCount ?? this.dispenseCount,
        dispensedTotal: dispensedTotal ?? this.dispensedTotal,
        balanceThisFill:
            clearBalance ? null : (balanceThisFill ?? this.balanceThisFill),
        prescriptionStatus: prescriptionStatus ?? this.prescriptionStatus,
        fills: fills ?? this.fills,
        quantityValue:
            clearQuantity ? null : (quantityValue ?? this.quantityValue),
        quantityUnit: clearUnit ? null : (quantityUnit ?? this.quantityUnit),
        dispensedBrandText:
            clearBrand ? null : (dispensedBrandText ?? this.dispensedBrandText),
        dispensedIngredientRxcuis:
            dispensedIngredientRxcuis ?? this.dispensedIngredientRxcuis,
        safety: clearSafety ? null : (safety ?? this.safety),
        safetyFailed: safetyFailed ?? this.safetyFailed,
        acks: acks ?? this.acks,
        dirtyKeys: dirtyKeys ?? this.dirtyKeys,
      );
}
