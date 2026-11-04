import 'package:freezed_annotation/freezed_annotation.dart';

part 'prescription_draft.freezed.dart';

/// One medication the clinician has picked to prescribe (RX-01, composition ⑧) —
/// either a coded RxNorm-generic / local-formulary pick ([codeSystem] + [codeCode]
/// both set) or the honest free-text fallback ([codeCode] null + a [display]).
/// Mirrors [SelectedTest] (order slice) — pure in-memory data, no JSON round-trip.
@freezed
abstract class SelectedMedication with _$SelectedMedication {
  const SelectedMedication._();

  const factory SelectedMedication({
    /// The FHIR CodeSystem URI (RxNorm or `urn:wumi:formulary`) — null for free text.
    String? codeSystem,

    /// The RxNorm / formulary code — null/empty for the free-text fallback.
    String? codeCode,

    /// The human-readable medication name shown on the selected-medicine row.
    required String display,
  }) = _SelectedMedication;

  /// True iff this is the "not listed" free-text fallback (no coded pick).
  bool get isFreeText => codeCode == null || codeCode!.isEmpty;

  /// The dedup identity — a coded pick by (system, code); free text by its display.
  String get key =>
      isFreeText ? 'free:${display.toLowerCase()}' : '$codeSystem|$codeCode';
}

/// The e-prescribe form draft (RX-01, composition ⑧) — the picked [medication] +
/// the STRUCTURED dosage (typed fields, stored PLAIN so the Phase-6 interaction
/// checks can read them) + the free-text [instructions] (encrypted server-side) +
/// the PERSISTED allergy override ([allergyOverride] + [overrideReason]).
///
/// The dosage numerics are held as raw strings (form-friendly) and parsed at the
/// repository boundary — an empty string means "not specified" (nullable on the RPC).
@freezed
abstract class PrescriptionDraft with _$PrescriptionDraft {
  const PrescriptionDraft._();

  const factory PrescriptionDraft({
    SelectedMedication? medication,
    @Default('') String doseQuantity,
    @Default('') String doseUnit,
    @Default('') String route,
    @Default('') String frequency,
    @Default('') String durationDays,
    @Default('') String dispenseQuantity,
    @Default('') String refillsAllowed,
    @Default('') String instructions,
    @Default(false) bool allergyOverride,
    String? overrideReason,
  }) = _PrescriptionDraft;

  /// The minimum to prescribe: a medication + a dose quantity + unit (composition ⑧
  /// requires the structured dosage; the free-text instructions stay optional).
  bool get hasRequiredDosage =>
      medication != null &&
      doseQuantity.trim().isNotEmpty &&
      doseUnit.trim().isNotEmpty;
}

/// Curated cross-reactivity groups (D4-26) — the two most common clinical allergy
/// CLASSES a patient names by class rather than by the exact molecule. Each maps a
/// class keyword (as the patient may have recorded the allergy) → the member-
/// ingredient keywords a drug display may contain. This is the well-established
/// β-lactam / sulfonamide cross-sensitivity that a plain substring match MISSES
/// (e.g. "amoxicillin" contains no "penicillin" substring). It is NOT full drug-drug
/// interaction (RX-02, Phase 6) — it is a small, curated, honest safety net drawn
/// from standard clinical knowledge (never fabricated); the free-text fallback and
/// the Phase-6 DDI engine cover the long tail.
const Map<String, List<String>> kAllergenCrossReactivity = {
  'penicillin': [
    'amoxicillin', 'ampicillin', 'co-amoxiclav', 'clavulanate', 'cloxacillin',
    'flucloxacillin', 'piperacillin', 'benzylpenicillin', 'phenoxymethylpenicillin',
    'augmentin', 'penicillin',
  ],
  'sulfa': [
    'sulfamethoxazole', 'co-trimoxazole', 'cotrimoxazole', 'sulfadiazine',
    'sulfasalazine', 'sulfonamide', 'sulfa',
  ],
};

/// Client-side drug↔allergen match (D4-26) over ALREADY-AUTHORIZED data — the
/// patient's AllergyIntolerance substances (from `api_get_clinician_summary`, Plan
/// 03) vs the picked medication's display/ingredient. Full drug-drug interaction
/// (RX-02) is Phase 6 — this is allergy-match ONLY.
///
/// Returns the list of the patient's [allergenSubstances] that the picked
/// [medication] may react with (empty = no match). A non-empty result raises the
/// active red "Allergy risk" banner + gates the Prescribe CTA behind the recorded
/// override (composition ⑧). A match is either a direct name overlap OR a curated
/// cross-reactivity class hit ([kAllergenCrossReactivity]) — the latter catches
/// amoxicillin↔Penicillin, which a substring-only check would miss.
List<String> matchedAllergens(
  SelectedMedication? medication,
  List<String> allergenSubstances,
) {
  if (medication == null) return const [];
  final drug = medication.display.toLowerCase();
  final matches = <String>[];
  for (final allergen in allergenSubstances) {
    final a = allergen.toLowerCase().trim();
    if (a.isEmpty) continue;
    // Direct substring (either direction): a "Metformin" allergy ↔ "Metformin 850mg
    // tablet"; a "Clavulanate" allergy ↔ "Amoxicillin/clavulanate". Case-insensitive.
    final direct = drug.contains(a) || a.contains(drug);
    // Class cross-reactivity: the allergen names a class whose member the drug is.
    final classMatch = !direct &&
        kAllergenCrossReactivity.entries.any(
          (e) => a.contains(e.key) && e.value.any(drug.contains),
        );
    if (direct || classMatch) matches.add(allergen);
  }
  return matches;
}
