import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/dispense_fill.dart';
import '../domain/medication_safety.dart';
import '../domain/pharmacy_prescription_detail.dart';

/// The distinct dispense-path failures the screen renders. Every kind maps 1:1 to a
/// server RAISE from `api_dispense_medication` (…0105), so the UI can render the exact
/// reason the server refused — and the CTA gate MIRRORS the server, so most of these
/// (contraindicated / unacknowledged / safety-check-failed) can only occur on a
/// preview→submit RACE the digest catches ([safetyFindingsChanged]), never from a UI
/// that let the pharmacist tap Dispense past a live block.
enum PharmacyDispenseErrorKind {
  offline,
  notAuthorized,
  reauthRequired,
  prescriptionNotDispensable,
  prescriptionExpired,
  invalidQuantity,
  unitMismatch,
  noRefillsLeft,
  overDispense,
  safetyCheckFailed,
  safetyFindingsChanged,
  contraindicatedBlocked,
  unacknowledgedInteraction,
  generic,
}

/// A typed dispense-path failure carrying the [PharmacyDispenseErrorKind] the screen
/// localizes (mirrors `LabResultException`).
class PharmacyDispenseException implements Exception {
  const PharmacyDispenseException(this.kind);

  final PharmacyDispenseErrorKind kind;

  @override
  String toString() => 'PharmacyDispenseException(${kind.name})';
}

/// The fill-episode state of a claimed script (`api_get_dispense_draft`, …0106) — a
/// plain-immutable DTO with a defensive [fromJson]. Drives the refill context, the
/// quantity pre-fill, and the "Dispensed n×" counter (D6-12/13/16).
class DispenseFillState {
  const DispenseFillState({
    this.prescriptionStatus,
    this.dispenseQuantity,
    this.dispenseUnit,
    this.fillsAuthorized = 1,
    this.fillNumberNext = 1,
    this.balanceThisFill,
    this.dispensedTotal = 0,
    this.dispenseCount = 0,
    this.refillsRemaining = 0,
    this.fills = const [],
  });

  final String? prescriptionStatus;

  /// The per-fill authorised quantity (N); NULL for an open-ended repeat script.
  final num? dispenseQuantity;

  /// The canonical unit the script established (NULL until the first completed
  /// dispense sets it).
  final String? dispenseUnit;
  final int fillsAuthorized;
  final int fillNumberNext;

  /// The balance owed within the next fill (the quantity pre-fill). NULL on an
  /// open-ended script.
  final num? balanceThisFill;
  final num dispensedTotal;
  final int dispenseCount;
  final int refillsRemaining;

  /// The dispense ROWS on this script (the RPC's `dispenses` array) — the fill history
  /// the pharmacist sees + the substrate the D6-17 correction acts on (each row carries
  /// its `medication_dispenses.id`). Corrected rows are included, flagged by their
  /// status, never hidden (D6-17). Ordered oldest-first as the RPC returns them.
  final List<DispenseFill> fills;

  factory DispenseFillState.fromJson(Map<String, dynamic> json) =>
      DispenseFillState(
        prescriptionStatus: json['prescription_status'] as String?,
        dispenseQuantity: _num(json['dispense_quantity']),
        dispenseUnit: json['dispense_unit'] as String?,
        fillsAuthorized: _int(json['fills_authorized'], 1),
        fillNumberNext: _int(json['fill_number_next'], 1),
        balanceThisFill: _num(json['balance_this_fill']),
        dispensedTotal: _num(json['dispensed_total']) ?? 0,
        dispenseCount: _int(json['dispense_count'], 0),
        refillsRemaining: _int(json['refills_remaining'], 0),
        fills: DispenseFill.listFromJson(json['dispenses']),
      );
}

/// The outcome of a successful [PharmacyDispenseRepository.dispense] — the
/// `api_dispense_medication` jsonb (…0105). A real failure throws a
/// [PharmacyDispenseException] instead.
class DispenseResult {
  const DispenseResult({
    required this.dispensed,
    this.idempotentReplay = false,
    this.fillComplete = false,
    this.prescriptionStatus,
    this.dispenseCount = 0,
    this.refillsRemaining = 0,
    this.recipients = 0,
    this.quantityValue,
    this.quantityUnit,
  });

  final bool dispensed;
  final bool idempotentReplay;

  /// True iff this dispense completed the current fill episode (a full fill vs a
  /// partial fill — drives the success copy).
  final bool fillComplete;
  final String? prescriptionStatus;
  final int dispenseCount;
  final int refillsRemaining;
  final int recipients;
  final num? quantityValue;
  final String? quantityUnit;

  factory DispenseResult.fromJson(Map<String, dynamic> json) => DispenseResult(
        dispensed: json['dispensed'] == true,
        idempotentReplay: json['idempotent_replay'] == true,
        fillComplete: json['fill_complete'] == true,
        prescriptionStatus: json['prescription_status'] as String?,
        dispenseCount: _int(json['dispense_count'], 0),
        refillsRemaining: _int(json['refills_remaining'], 0),
        recipients: _int(json['recipients'], 0),
        quantityValue: _num(json['quantity_value']),
        quantityUnit: json['quantity_unit'] as String?,
      );
}

/// Thin wrapper over the RX-02/RX-04 dispense RPCs (…0101/…0104/…0105/…0106) — the
/// ONLY dispense/preview path (NO business logic, NO Riverpod; mirrors
/// [LabResultRepository] / [PharmacyPrescriptionRepository]). Every call goes through
/// the SECURITY DEFINER RPCs; the dispense RPC is the TRUE fail-CLOSED gate and the
/// server-verified re-auth (the UI gate is a cosmetic pre-check). This is a
/// **keepAlive** surface: the screen's preview / dispense route through it directly,
/// never an autoDispose notifier method invoked from a transient sheet (the
/// DF-56/DF-63 disposed-`Ref` foot-gun, M-012).
class PharmacyDispenseRepository {
  PharmacyDispenseRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The revealed post-claim header (`api_get_pharmacy_prescription_detail`, …0101) —
  /// full drug + PLAIN structured dosage + decrypted instructions + age/sex + refills.
  /// A non-holding / pre-claim caller raises `not_authorized`.
  Future<PharmacyPrescriptionDetail> openDetail(
      String medicationRequestId) async {
    try {
      final json = await _supabase.rpc(
        'api_get_pharmacy_prescription_detail',
        params: {'p_medication_request_id': medicationRequestId},
      ) as Map<String, dynamic>;
      return PharmacyPrescriptionDetail.fromJson(json);
    } on PostgrestException catch (e) {
      throw PharmacyDispenseException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) {
        throw const PharmacyDispenseException(
            PharmacyDispenseErrorKind.offline);
      }
      rethrow;
    }
  }

  /// The fill-episode state of the claimed script (`api_get_dispense_draft`, …0106).
  Future<DispenseFillState> loadFillState(String medicationRequestId) async {
    try {
      final json = await _supabase.rpc(
        'api_get_dispense_draft',
        params: {'p_medication_request_id': medicationRequestId},
      ) as Map<String, dynamic>;
      return DispenseFillState.fromJson(json);
    } on PostgrestException catch (e) {
      throw PharmacyDispenseException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) {
        throw const PharmacyDispenseException(
            PharmacyDispenseErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Marks a completed dispense **entered-in-error** — the D6-17 correction
  /// (`api_mark_dispense_entered_in_error`, …0106). A SOFT flip (NEVER a DELETE): the
  /// row + its immutable audit trail are retained, the fill balance reopens by
  /// construction (every rollup gates `status='completed'`), and the prescription
  /// reopens to `active` IFF this correction un-completed it — all enforced server-side.
  /// Authority is the PERFORMING pharmacy (the dispense's own `organization_id`); a
  /// rival pharmacy or a non-holder raises `not_authorized`. Errors map onto the typed
  /// [PharmacyDispenseException] exactly like the other methods (offline → offline).
  Future<void> markDispenseEnteredInError(
    String dispenseId, {
    String? reason,
  }) async {
    try {
      await _supabase.rpc('api_mark_dispense_entered_in_error', params: {
        'p_dispense_id': dispenseId,
        'p_reason': reason,
      });
    } on PostgrestException catch (e) {
      throw PharmacyDispenseException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) {
        throw const PharmacyDispenseException(
            PharmacyDispenseErrorKind.offline);
      }
      rethrow;
    }
  }

  /// The RX-02 safety preview (`api_check_medication_safety`, …0104/…0111) for the
  /// panel. Re-run when the substitution/dispensed product changes, passing the
  /// dispensed ingredient set (H4) so the check reflects the actually-dispensed
  /// product. The compute is fail-CLOSED (no exception handler) — ANY error PROPAGATES
  /// here, and the caller turns it into the panel's fail-closed state (never a blind
  /// dispense). A `not_authorized` also propagates (the panel treats it as fail-closed).
  Future<MedicationSafetyResult> previewSafety(
    String medicationRequestId, {
    List<String>? dispensedIngredientRxcuis,
  }) async {
    final json = await _supabase.rpc(
      'api_check_medication_safety',
      params: {
        'p_medication_request_id': medicationRequestId,
        if (dispensedIngredientRxcuis != null &&
            dispensedIngredientRxcuis.isNotEmpty)
          'p_dispensed_ingredient_rxcuis': dispensedIngredientRxcuis,
      },
    ) as Map<String, dynamic>;
    return MedicationSafetyResult.fromJson(json);
  }

  /// Dispenses via `api_dispense_medication` (…0105) — the load-bearing composition:
  /// server-verified re-auth (AUTH-07/D6-18) BEFORE any write, claim-scoped authority,
  /// the fail-CLOSED safety gate re-run UNDER the lock against the actually-dispensed
  /// product (H4), the fill-episode rollup (H3), the encrypted optional note, and the
  /// fan-out. The ack is sent keyed by finding_id + the expected result digest (H8);
  /// a client-generated stable idempotency key (H2) makes a retry a safe replay. Every
  /// server RAISE maps to a distinct [PharmacyDispenseErrorKind] the screen renders.
  Future<DispenseResult> dispense({
    required String medicationRequestId,
    required num quantityValue,
    required String quantityUnit,
    String? dispensedBrandText,
    List<String>? dispensedIngredientRxcuis,
    required List<Map<String, String>> interactionAck,
    String? interactionOverrideNote,
    String? expectedResultDigest,
    required String idempotencyKey,
    required String stepupPassword,
  }) async {
    try {
      final json = await _supabase.rpc('api_dispense_medication', params: {
        'p_medication_request_id': medicationRequestId,
        'p_quantity_value': quantityValue,
        'p_quantity_unit': quantityUnit,
        'p_dispensed_brand_text': dispensedBrandText,
        if (dispensedIngredientRxcuis != null &&
            dispensedIngredientRxcuis.isNotEmpty)
          'p_dispensed_ingredient_rxcuis': dispensedIngredientRxcuis,
        'p_interaction_ack': interactionAck,
        'p_interaction_override_note': interactionOverrideNote,
        'p_expected_result_digest': expectedResultDigest,
        'p_idempotency_key': idempotencyKey,
        'p_stepup_password': stepupPassword,
      }) as Map<String, dynamic>;
      return DispenseResult.fromJson(json);
    } on PostgrestException catch (e) {
      throw PharmacyDispenseException(_kindFor(e.message));
    } catch (e) {
      if (looksOffline(e)) {
        throw const PharmacyDispenseException(
            PharmacyDispenseErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Maps a server P0001 message onto the typed [PharmacyDispenseErrorKind]. Ordered
  /// so a more-specific match wins (mirrors `LabResultRepository._kindFor`).
  PharmacyDispenseErrorKind _kindFor(String message) {
    if (message.contains('reauth_required')) {
      return PharmacyDispenseErrorKind.reauthRequired;
    }
    if (message.contains('contraindicated_blocked')) {
      return PharmacyDispenseErrorKind.contraindicatedBlocked;
    }
    if (message.contains('unacknowledged_interaction')) {
      return PharmacyDispenseErrorKind.unacknowledgedInteraction;
    }
    if (message.contains('safety_findings_changed')) {
      return PharmacyDispenseErrorKind.safetyFindingsChanged;
    }
    if (message.contains('safety_check_failed')) {
      return PharmacyDispenseErrorKind.safetyCheckFailed;
    }
    if (message.contains('prescription_not_dispensable')) {
      return PharmacyDispenseErrorKind.prescriptionNotDispensable;
    }
    if (message.contains('prescription_expired')) {
      return PharmacyDispenseErrorKind.prescriptionExpired;
    }
    if (message.contains('invalid_quantity')) {
      return PharmacyDispenseErrorKind.invalidQuantity;
    }
    if (message.contains('unit_mismatch')) {
      return PharmacyDispenseErrorKind.unitMismatch;
    }
    if (message.contains('no_refills_left')) {
      return PharmacyDispenseErrorKind.noRefillsLeft;
    }
    if (message.contains('over_dispense')) {
      return PharmacyDispenseErrorKind.overDispense;
    }
    if (message.contains('not_authorized') ||
        message.contains('not_authenticated')) {
      return PharmacyDispenseErrorKind.notAuthorized;
    }
    return PharmacyDispenseErrorKind.generic;
  }
}

int _int(dynamic v, int fallback) => switch (v) {
      final int i => i,
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? fallback,
      _ => fallback,
    };

num? _num(dynamic v) => switch (v) {
      final num n => n,
      final String s => num.tryParse(s),
      _ => null,
    };
