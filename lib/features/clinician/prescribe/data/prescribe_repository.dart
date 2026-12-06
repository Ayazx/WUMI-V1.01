import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/net/offline_detection.dart';
import '../../../pharmacist/domain/medication_safety.dart';
import '../domain/market_medication.dart';

/// A pickable pharmacy facility for the D6-01 prescription-visibility selector (id +
/// name only). The prescribing clinician is NOT a member of the pharmacies, so the
/// list comes from the SECURITY DEFINER `api_list_pharmacy_facilities` (…0107), never
/// a direct `facilities` select (which is member-scoped → 0 rows). Mirrors the labs
/// `LabFacilityOption`.
typedef PharmacyFacilityOption = ({String id, String name});

/// The distinct server/connectivity failure the prescribe-write flow can hit — the
/// screen maps each to its own localized message (04-UI-SPEC §8): a prescribe on a
/// finalized/other encounter is [locked] (linked_encounter_locked_or_invalid); a
/// missing encounter is [notFound]; a capability failure (a nurse — prescribing is
/// doctor-only) is [permissionDenied]; a connectivity failure is [offline].
enum PrescribeErrorKind {
  offline,
  locked,
  notFound,
  permissionDenied,
  productUnavailable,
  catalogSafety,
  generic,
}

/// A typed failure carrying the [PrescribeErrorKind] the screen localizes. The
/// draft is NEVER lost on any of these (the form keeps the medicine + dosage).
class PrescribeException implements Exception {
  const PrescribeException(this.kind);

  final PrescribeErrorKind kind;

  @override
  String toString() => 'PrescribeException(${kind.name})';
}

/// Thin wrapper over the …0062 `api_create_medication_request` RPC (RX-01) — NO
/// business logic, NO Riverpod (mirrors [OrderRepository]). Every prescription
/// funnels through the SECURITY DEFINER wrapper (never a direct `medication_requests`
/// insert — the instructions narrative is encrypted server-side; the client has no
/// `authz` USAGE; the DB is the doctor-only boundary). The distinct P0001 messages
/// are mapped to a [PrescribeErrorKind] so the screen shows the right message and
/// keeps the draft.
class PrescribeRepository {
  PrescribeRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The RxNorm generic-layer system the medicine picker searches (D4-24 — the
  /// country-agnostic ingredient/SCD layer; the authoritative PK-brand DRAP DB is
  /// deferred, DF-50).
  static const String rxnormSystem =
      'http://www.nlm.nih.gov/research/umls/rxnorm';

  /// The curated local formulary system (common PK generics/brands) the picker
  /// also searches. The free-text fallback covers the uncatalogued long tail.
  static const String formularySystem = 'urn:wumi:formulary';

  /// Creates ONE MedicationRequest for [display] within the in-progress
  /// [encounterId]. A coded pick passes [system] + [code]; the free-text fallback
  /// passes both null. Ownership (patient/facility) is derived server-side FROM the
  /// encounter; the structured dosage is stored PLAIN; only [instructions] is
  /// encrypted. [allergyOverride] + [allergyOverrideReason] PERSIST the D4-26
  /// override. [priorPrescriptionId] links a refill back to the original (D4-36);
  /// [partOfEncounterId] + [episodeOfCareId] are the D4-35 care-thread links — all
  /// set SILENTLY when the prescription is a REFILL FROM a source visit, riding the
  /// EXISTING params (added up front in …0062; no RPC change).
  Future<void> createPrescription({
    required String encounterId,
    String? system,
    String? code,
    required String display,
    num? doseQuantity,
    String? doseUnit,
    String? route,
    String? frequency,
    int? durationDays,
    num? dispenseQuantity,
    int? refillsAllowed,
    String? instructions,
    String? priorPrescriptionId,
    String? partOfEncounterId,
    String? episodeOfCareId,
    required bool allergyOverride,
    String? allergyOverrideReason,
    // D6-01 pharmacy-visibility targeting (…0100): 'global' (any pharmacy) /
    // 'targeted' (a selected set) / 'named' (one pharmacy). A non-global scope
    // records the addressed pharmacies; the RPC drops typo'd/inactive/non-pharmacy
    // ids and RAISEs `no_valid_targets` if none survive.
    String visibilityScope = 'global',
    List<String> targetPharmacyIds = const [],
    // D6-09/D6-10/D6-46 prescribe-time interaction override (…0100): the recorded
    // coded reasons (finding_id → coded_reason, PLAIN jsonb) + an OPTIONAL free-text
    // note (encrypted server-side). Surfaced to the pharmacist at dispense (D6-46).
    List<Map<String, String>>? prescribeInteractionAck,
    String? prescribeInteractionOverride,
    MarketMedication? marketProduct,
    String? requestKey,
    String? dispenseUnit,
  }) async {
    try {
      final params = <String, dynamic>{
        'p_encounter_id': encounterId,
        if (marketProduct == null) ...{
          'p_system': system,
          'p_code': code,
          'p_display': display,
        } else ...{
          'p_product_id': marketProduct.id,
          'p_selection_signature': marketProduct.selectionSignature,
          'p_request_key': requestKey,
          'p_dispense_unit': dispenseUnit,
        },
        'p_dose_quantity': doseQuantity,
        'p_dose_unit': doseUnit,
        'p_route': route,
        'p_frequency': frequency,
        'p_duration_days': durationDays,
        'p_dispense_quantity': dispenseQuantity,
        'p_refills_allowed': refillsAllowed,
        'p_instructions': instructions,
        'p_prior_prescription_id': priorPrescriptionId,
        'p_part_of_encounter_id': partOfEncounterId,
        'p_episode_of_care_id': episodeOfCareId,
        'p_allergy_override': allergyOverride,
        'p_allergy_override_reason': allergyOverrideReason,
        'p_visibility_scope': visibilityScope,
        'p_target_pharmacy_ids': targetPharmacyIds.isEmpty
            ? null
            : targetPharmacyIds,
        'p_prescribe_interaction_ack':
            (prescribeInteractionAck == null || prescribeInteractionAck.isEmpty)
            ? null
            : prescribeInteractionAck,
        'p_prescribe_interaction_override': prescribeInteractionOverride,
      };
      await _supabase.rpc(
        marketProduct == null
            ? 'api_create_medication_request'
            : 'api_create_catalog_medication_request',
        params: params,
      );
    } on PostgrestException catch (e) {
      throw PrescribeException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) {
        throw const PrescribeException(PrescribeErrorKind.offline);
      }
      rethrow;
    }
  }

  Future<MarketMedicationSearch> searchMarketMedications(
    String encounterId,
    String query,
  ) async {
    final response = await _supabase.rpc(
      'api_search_market_medications',
      params: {'p_encounter_id': encounterId, 'p_query': query},
    );
    return MarketMedicationSearch.fromJson(response as Map);
  }

  /// The D6-01 pharmacy-visibility picker options — active pharmacy facilities
  /// (id + name), via the SECURITY DEFINER `api_list_pharmacy_facilities` (…0107). A
  /// prescribing clinician is not a member of the pharmacies, so a direct `facilities`
  /// select returns zero rows; this RPC reads past that. Mirrors the labs
  /// `listLabFacilities`.
  Future<List<PharmacyFacilityOption>> listPharmacyFacilities() async {
    final res = await _supabase.rpc('api_list_pharmacy_facilities');
    if (res is! List) return const [];
    return res
        .whereType<Map>()
        .map(
          (e) => (
            id: (e['id'] as String?) ?? '',
            name: (e['name'] as String?) ?? '',
          ),
        )
        .where((o) => o.id.isNotEmpty)
        .toList(growable: false);
  }

  /// The D6-09 prescribe-time RX-02 advisory check (`api_check_medication_safety`,
  /// …0104/…0111) in **CANDIDATE-set mode** (H7) — the doctor is composing a request
  /// that has no row yet, so the patient + the proposed drug's ingredient rxcui(s) are
  /// named directly (mode ii; NO existing row id). The compute is fail-CLOSED (no
  /// exception handler server-side), so ANY error PROPAGATES here — the caller turns
  /// it into the panel's fail-closed state (advisory, never a fabricated all-clear).
  /// A `not_authorized` also propagates (an actor without has_patient_access).
  Future<MedicationSafetyResult> checkCandidateSafety({
    required String patientId,
    required List<String> candidateIngredientRxcuis,
  }) async {
    final json =
        await _supabase.rpc(
              'api_check_medication_safety',
              params: {
                'p_patient_id': patientId,
                'p_candidate_ingredient_rxcuis': candidateIngredientRxcuis,
              },
            )
            as Map<String, dynamic>;
    return MedicationSafetyResult.fromJson(json);
  }

  PrescribeErrorKind _kindFor(String message) {
    if (message.contains('linked_encounter_locked_or_invalid')) {
      return PrescribeErrorKind.locked;
    }
    if (message.contains('encounter_not_found')) {
      return PrescribeErrorKind.notFound;
    }
    if (message.contains('not_authorized')) {
      return PrescribeErrorKind.permissionDenied;
    }
    if (message == 'medication_product_unavailable') {
      return PrescribeErrorKind.productUnavailable;
    }
    if (const {
      'medication_allergy_review_required',
      'contraindicated_blocked',
      'safety_check_failed',
      'medication_route_mismatch',
    }.contains(message)) {
      return PrescribeErrorKind.catalogSafety;
    }
    return PrescribeErrorKind.generic;
  }
}
