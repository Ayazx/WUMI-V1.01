import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/claim_match.dart';

/// A typed failure for the claim flow (AUTH-05/06, D2-05/§A4). Carries a user-safe,
/// already-localized message; the UI surfaces [message] verbatim.
///
/// The [adminReview] / [rateLimited] / [offline] flags distinguish the SPECIFIC signals the
/// claim RPCs surface so the screen can route to the right terminal state (the audited
/// ADMIN-REVIEW dead-end vs. an inline retry vs. the offline banner) instead of a single
/// generic error (T-02-40/41, M6).
class ClaimException implements Exception {
  const ClaimException(
    this.message, {
    this.adminReview = false,
    this.rateLimited = false,
    this.offline = false,
    this.alreadyClaimed = false,
  });

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  /// True iff the server escalated to the audited ADMIN-REVIEW terminal (a 2nd wrong claim
  /// code) — the screen renders the ADMIN-REVIEW dead-end, never a retry (T-02-40/41).
  final bool adminReview;

  /// True iff the masked-probe rate limit was hit — the screen shows "please wait {n}s".
  final bool rateLimited;

  /// True iff the call could not reach the server due to connectivity (M6) — the claim flow
  /// is online-only (D2-25 does not scope it into the outbox), so this surfaces an explicit
  /// "you're offline" state rather than a generic failure.
  final bool offline;

  /// True iff the target patient row is ALREADY claimed by a different account (A4d) — the
  /// screen renders the locked DF-29 "already registered" copy with NO code field.
  final bool alreadyClaimed;

  @override
  String toString() => 'ClaimException: $message';
}

/// Thin wrapper over the claim-flow `public.api_*` RPCs (Plan 09 Task 1). NO business logic,
/// NO Riverpod — mirrors [PatientRepository]/[MfaRepository]'s shape.
class ClaimRepository {
  ClaimRepository(this._supabase);

  final SupabaseClient _supabase;

  static const String _rateLimitedSignal = 'rate_limited';
  static const String _alreadyClaimedSignal = 'already_claimed';
  static const String _notAuthenticatedSignal = 'not_authenticated';

  /// Calls `api_probe_unclaimed_record(p_cnic)` — the A4c masked "Is this your account?"
  /// probe. Returns `null` when there is no unclaimed match (DF-29 enumeration-safe — the
  /// caller never learns whether that means "no such CNIC" or "already claimed").
  ///
  /// Throws [ClaimException] with [ClaimException.rateLimited] set when the caller has probed
  /// too many times in the current window; with [ClaimException.offline] set on a network
  /// failure (M6).
  Future<ClaimMatch?> probeUnclaimedRecord({
    required String cnic,
    required String errorMessage,
    required String rateLimitedMessage,
    required String offlineMessage,
  }) async {
    try {
      final result = await _supabase
          .rpc('api_probe_unclaimed_record', params: {'p_cnic': cnic});
      if (result == null) return null;
      return ClaimMatch.fromRpcJson(Map<String, dynamic>.from(result as Map));
    } on PostgrestException catch (e) {
      if (e.message.contains(_rateLimitedSignal)) {
        throw ClaimException(rateLimitedMessage, rateLimited: true);
      }
      throw ClaimException(errorMessage);
    } catch (e) {
      if (_looksOffline(e)) {
        throw ClaimException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }

  /// Calls `api_claim_with_code(p_patient_id, p_code, p_pending_consent)`. On the server's
  /// success/idempotent-success/invalid_code/admin_review statuses (a returned jsonb `status`
  /// field, NOT a RAISE — see the migration header for why), maps to either a normal return
  /// (claimed / already_linked) or a [ClaimException] with the matching flag set. Genuine
  /// RAISEs (`already_claimed` by a DIFFERENT account, `not_authenticated`) surface as their
  /// own [ClaimException] variants.
  Future<String> claimWithCode({
    required String patientId,
    required String code,
    Map<String, dynamic>? pendingConsent,
    required String invalidCodeMessage,
    required String adminReviewMessage,
    required String alreadyClaimedMessage,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_claim_with_code', params: {
        'p_patient_id': patientId,
        'p_code': code,
        'p_pending_consent': pendingConsent,
      });
      final map = Map<String, dynamic>.from(result as Map);
      final status = map['status'] as String?;
      switch (status) {
        case 'invalid_code':
          throw ClaimException(invalidCodeMessage);
        case 'admin_review':
          throw ClaimException(adminReviewMessage, adminReview: true);
        case 'claimed':
        case 'already_linked':
          return status!;
        default:
          throw ClaimException(errorMessage);
      }
    } on PostgrestException catch (e) {
      if (e.message.contains(_alreadyClaimedSignal)) {
        throw ClaimException(alreadyClaimedMessage, alreadyClaimed: true);
      }
      if (e.message.contains(_notAuthenticatedSignal)) {
        throw ClaimException(errorMessage);
      }
      throw ClaimException(errorMessage);
    } catch (e) {
      if (e is ClaimException) rethrow;
      if (_looksOffline(e)) {
        throw ClaimException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }

  /// Calls `api_complete_claim_info` (the A4b/A4c "complete your details" step). Online-only
  /// (D2-25 does not scope claim completion into the outbox) — throws [ClaimException] with
  /// [ClaimException.offline] set on a connectivity failure so the screen can surface "you're
  /// offline — try again when connected" rather than failing silently (M6).
  Future<void> completeClaimInfo({
    required String patientId,
    String? email,
    DateTime? birthDate,
    String? gender,
    String? phone,
    required String errorMessage,
    required String offlineMessage,
  }) async {
    try {
      await _supabase.rpc('api_complete_claim_info', params: {
        'p_patient_id': patientId,
        'p_email': email,
        'p_birth_date': birthDate?.toIso8601String().split('T').first,
        'p_gender': gender,
        'p_phone': phone,
      });
    } on PostgrestException catch (_) {
      throw ClaimException(errorMessage);
    } catch (e) {
      if (_looksOffline(e)) {
        throw ClaimException(offlineMessage, offline: true);
      }
      rethrow;
    }
  }

  /// Connectivity-failure check shared by every claim call: Supabase surfaces a
  /// bare `ClientException`/`SocketException` (not a [PostgrestException]) when the device has
  /// no network path to reach the server at all (M6) — never mistaken for a server-side
  /// rejection (which always arrives as a [PostgrestException]).
  ///
  /// Delegates to the shared, typed-first [looksOffline] helper
  /// (`lib/core/net/offline_detection.dart`, WR-03/IN-02 02-REVIEW.md) so all
  /// repositories detect offline identically and hardening lands everywhere
  /// at once.
  bool _looksOffline(Object e) => looksOffline(e);
}
