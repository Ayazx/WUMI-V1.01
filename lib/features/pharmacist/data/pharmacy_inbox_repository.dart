import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/pharmacy_inbox.dart';

/// A non-localized fallback used ONLY if a failure escapes the initial page load
/// (whose message the screen's error state renders); every user-initiated
/// retry / action passes the localized string.
const String _fallbackMessage = 'Could not load the pharmacy inbox.';

/// A typed failure for the RX-03 inbox read + claim. Carries a user-safe,
/// already-localized message; mirrors [LabInboxException]'s shape.
class PharmacyInboxException implements Exception {
  const PharmacyInboxException(this.message);

  /// User-facing, localized message.
  final String message;

  @override
  String toString() => 'PharmacyInboxException: $message';
}

/// The outcome of an atomic claim (`api_accept_medication_request`, …0102). A LOSING
/// claim (another pharmacy got there first) is **NOT** an error — the RPC RETURNs
/// `{claimed:false, reason:'already_accepted'}` (it never RAISEs — the …0042 Rule-1
/// lesson, …0102:131-134), so it surfaces as [claimed]==false, not a thrown
/// exception. The caller shows "Another pharmacy just accepted this prescription" and
/// reconciles the row away.
class PharmacyAcceptResult {
  const PharmacyAcceptResult({required this.claimed, this.reason});

  final bool claimed;
  final String? reason;

  factory PharmacyAcceptResult.fromJson(Map<String, dynamic> json) =>
      PharmacyAcceptResult(
        claimed: json['claimed'] == true,
        reason: json['reason'] as String?,
      );
}

/// Thin wrapper over the pharmacy-inbox RPCs (…0100/…0102) — the ONLY inbox
/// read/claim path (NO business logic, NO Riverpod). Both calls go through the
/// SECURITY DEFINER RPCs, **NEVER a direct `.select()`** on `medication_requests`
/// (D6-39: the base table carries no pharmacy visibility at all) NOR on
/// `pharmacy_inbox_feed` (the RPC is the gated read that never diverges from the RLS
/// boundary). This is also the **keepAlive** surface the inline **Accept** routes
/// through — never an autoDispose notifier method from a transient row (the
/// DF-56/DF-63 disposed-Ref foot-gun, T-06-24). Mirrors [LabInboxRepository].
class PharmacyInboxRepository {
  PharmacyInboxRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The reconcile-list read (`api_get_pharmacy_inbox`, …0100) — the MASKED,
  /// name-free, drug-free projection (App-ID · coarse category · priority · time ·
  /// status · accepted, D6-28), sorted stat→urgent→routine then oldest-first
  /// server-side (D6-04). Returns a jsonb ARRAY (…0100 aggregates a top-level array).
  Future<PharmacyInbox> load({String? errorMessage}) async {
    try {
      final result = await _supabase.rpc('api_get_pharmacy_inbox');
      return PharmacyInbox.fromRows(result);
    } on PostgrestException {
      throw PharmacyInboxException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacyInboxException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }

  /// Claims a prescription via the atomic idempotent
  /// `api_accept_medication_request` (…0102). The acting pharmacy org defaults to the
  /// caller's primary pharmacist membership server-side (null arg). The LOSER RETURNs
  /// `{claimed:false}` (not an exception) — surfaced as
  /// [PharmacyAcceptResult.claimed]==false, never thrown. A transport / permission
  /// failure throws the localized [PharmacyInboxException].
  Future<PharmacyAcceptResult> accept(
    String medicationRequestId, {
    String? errorMessage,
  }) async {
    try {
      final result =
          await _supabase.rpc('api_accept_medication_request', params: {
        'p_medication_request_id': medicationRequestId,
      }) as Map<String, dynamic>;
      return PharmacyAcceptResult.fromJson(result);
    } on PostgrestException {
      throw PharmacyInboxException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw PharmacyInboxException(errorMessage ?? _fallbackMessage);
      }
      rethrow;
    }
  }
}
