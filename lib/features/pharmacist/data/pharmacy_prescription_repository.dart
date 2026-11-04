import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/pharmacy_prescription_detail.dart';
import 'pharmacy_inbox_repository.dart' show PharmacyAcceptResult;

/// A non-localized fallback used ONLY if a failure escapes a call whose localized
/// message the screen renders; every user-initiated action passes the localized
/// string.
const String _fallbackMessage = 'Could not complete this action.';

/// The distinct outcomes the prescription-detail flow maps to a message. A
/// [notAuthorized] from [PharmacyPrescriptionRepository.openDetail] is the
/// branch-(iii) signal (untargeted, or accepted by ANOTHER pharmacy) — NOT the
/// pre-claim signal. Unlike the labs order-detail read, the pharmacy read returns
/// the MASKED pre-claim payload as a SUCCESS (…0101 branch (i)), so a see/claimable
/// caller never lands here — only a caller with no relationship at all does.
enum PharmacyPrescriptionErrorKind { notAuthorized, offline, generic }

/// A typed failure for the RX-03 prescription-detail open + accept/decline/hold.
/// Carries a user-safe, already-localized message + the [kind] the screen branches
/// on; mirrors [LabOrderException]'s shape.
class PharmacyPrescriptionException implements Exception {
  const PharmacyPrescriptionException(
    this.message, {
    this.kind = PharmacyPrescriptionErrorKind.generic,
  });

  /// User-facing, localized message.
  final String message;
  final PharmacyPrescriptionErrorKind kind;

  @override
  String toString() => 'PharmacyPrescriptionException(${kind.name}): $message';
}

/// Thin wrapper over the pharmacy prescription-detail RPCs (…0101/…0102) — the ONLY
/// prescription-open + lifecycle path (NO business logic, NO Riverpod). Every call
/// goes through the SECURITY DEFINER RPCs, **NEVER a direct `.select()`/`.update()`**
/// on `medication_requests` (D6-39: the base table carries no pharmacy visibility at
/// all — a direct cross-actor read is 0 rows and skips the audit; the decrypt +
/// notify live server-side). This is a **keepAlive** surface: the detail screen's
/// Accept / Decline / Put-on-hold route through it directly, never an autoDispose
/// notifier method invoked from a button/sheet (the DF-56/DF-63 disposed-`Ref`
/// foot-gun, T-06-24). Mirrors [LabOrderRepository].
class PharmacyPrescriptionRepository {
  PharmacyPrescriptionRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The prescription-detail open (`api_get_pharmacy_prescription_detail`, …0101).
  /// Returns EITHER the MASKED pre-claim payload (`claimable:true`, no drug — a
  /// see/claimable caller) OR the full accepted reveal (`accepted:true` — the
  /// holding pharmacy, with exactly ONE audited READ row). BOTH are mapped to a
  /// [PharmacyPrescriptionDetail] SUCCESS (the masked payload is NOT an error —
  /// T-06-45). Only branch (iii) — no relationship / accepted by another pharmacy —
  /// raises `not_authorized`, surfaced as [PharmacyPrescriptionErrorKind.notAuthorized].
  Future<PharmacyPrescriptionDetail> openDetail(
    String medicationRequestId, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_get_pharmacy_prescription_detail',
        params: {'p_medication_request_id': medicationRequestId},
      ) as Map<String, dynamic>;
      return PharmacyPrescriptionDetail.fromJson(result);
    } on PostgrestException catch (e) {
      if (e.message.contains('not_authorized') ||
          e.message.contains('not_authenticated')) {
        throw PharmacyPrescriptionException(
          errorMessage ?? _fallbackMessage,
          kind: PharmacyPrescriptionErrorKind.notAuthorized,
        );
      }
      throw PharmacyPrescriptionException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacyPrescriptionException(
          errorMessage ?? _fallbackMessage,
          kind: PharmacyPrescriptionErrorKind.offline,
        );
      }
      rethrow;
    }
  }

  /// Claims the prescription via the atomic idempotent
  /// `api_accept_medication_request` (…0102). The acting pharmacy org defaults to
  /// the caller's primary pharmacist membership server-side (null arg). A LOSING
  /// claim RETURNs `{claimed:false, reason:'already_accepted'}` (never RAISEs — the
  /// …0042 Rule-1 lesson, …0102:131-134) → [PharmacyAcceptResult.claimed]==false,
  /// not a thrown exception. A transport / permission failure throws the localized
  /// [PharmacyPrescriptionException].
  Future<PharmacyAcceptResult> accept(
    String medicationRequestId, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc(
        'api_accept_medication_request',
        params: {'p_medication_request_id': medicationRequestId},
      ) as Map<String, dynamic>;
      return PharmacyAcceptResult.fromJson(result);
    } on PostgrestException {
      throw PharmacyPrescriptionException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacyPrescriptionException(
          errorMessage ?? _fallbackMessage,
          kind: PharmacyPrescriptionErrorKind.offline,
        );
      }
      rethrow;
    }
  }

  /// Declines the held prescription with a REQUIRED [reason] via
  /// `api_decline_medication_request` (…0102): status → 'cancelled' (a soft-flip,
  /// never DELETE) + the prescriber is notified. The reason is stored ENCRYPTED
  /// server-side in the DEDICATED `decline_reason_cipher` (never the prescriber's
  /// note, M7) and must be ≥ 10 chars (the RPC re-checks; the sheet client-gates it
  /// too). Only the HOLDING pharmacy may decline (server-enforced); a non-holder /
  /// short reason surfaces the localized [errorMessage].
  Future<void> decline(
    String medicationRequestId,
    String reason, {
    String? errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_decline_medication_request', params: {
        'p_medication_request_id': medicationRequestId,
        'p_reason': reason,
      });
    } on PostgrestException {
      throw PharmacyPrescriptionException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacyPrescriptionException(
          errorMessage ?? _fallbackMessage,
          kind: PharmacyPrescriptionErrorKind.offline,
        );
      }
      rethrow;
    }
  }

  /// Puts the held prescription on hold (awaiting stock / patient) via
  /// `api_hold_medication_request` (…0102): status → 'on-hold' (a soft-flip) + the
  /// prescriber is notified. The reason is optional at the RPC; this UI path sends
  /// none (the hold confirm sheet carries no reason field, UI-SPEC §Destructive).
  /// Only the HOLDING pharmacy may hold (server-enforced).
  Future<void> hold(
    String medicationRequestId, {
    String? errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_hold_medication_request', params: {
        'p_medication_request_id': medicationRequestId,
      });
    } on PostgrestException {
      throw PharmacyPrescriptionException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacyPrescriptionException(
          errorMessage ?? _fallbackMessage,
          kind: PharmacyPrescriptionErrorKind.offline,
        );
      }
      rethrow;
    }
  }
}
