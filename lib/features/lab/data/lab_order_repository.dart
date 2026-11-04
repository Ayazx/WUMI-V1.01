import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/lab_order_detail.dart';
import 'lab_inbox_repository.dart' show LabAcceptResult;

/// A non-localized fallback used ONLY if a failure escapes a call whose localized
/// message the screen renders; every user-initiated action passes the localized
/// string.
const String _fallbackMessage = 'Could not complete this action.';

/// The distinct outcomes the order-detail flow maps to a message. A
/// [notAuthorized] from [LabOrderRepository.openDetail] is the EXPECTED pre-claim /
/// non-holder signal (the server gates the decrypt to the ACCEPTED branch only,
/// C1/D5-32) — the screen shows the minimal pre-claim view, NOT an error.
enum LabOrderErrorKind { notAuthorized, offline, generic }

/// A typed failure for the LAB-02 order-detail open + accept/reject/hold. Carries a
/// user-safe, already-localized message + the [kind] the screen branches on; mirrors
/// [LabInboxException]'s shape.
class LabOrderException implements Exception {
  const LabOrderException(this.message, {this.kind = LabOrderErrorKind.generic});

  /// User-facing, localized message.
  final String message;
  final LabOrderErrorKind kind;

  @override
  String toString() => 'LabOrderException(${kind.name}): $message';
}

/// Thin wrapper over the lab order-detail RPCs (…0078/…0079) — the ONLY
/// order-open + lifecycle path (NO business logic, NO Riverpod). Every call goes
/// through the SECURITY DEFINER RPCs, **NEVER a direct `.select()`/`.update()`** on
/// `service_requests` (a direct cross-actor read is self-or-bypass → 0 rows + skips
/// the audit; the decrypt + notify live server-side). This is a **keepAlive**
/// surface: the detail screen's Accept / Reject / Put-on-hold route through it
/// directly, never an autoDispose notifier method invoked from a button/sheet (the
/// DF-56/DF-63 disposed-`Ref` foot-gun, T-05-16). Mirrors [LabInboxRepository].
class LabOrderRepository {
  LabOrderRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The AUDITED order-detail open (`api_get_lab_order_detail`, …0078): decrypts the
  /// clinical reason + reveals age/sex, writing exactly ONE `authz.audit_log` READ
  /// row. Server-gated to the ACCEPTED branch ONLY (C1/D5-32) — a caller that has
  /// NOT accepted (pre-claim OR a non-holding lab) gets `not_authorized`, surfaced as
  /// [LabOrderErrorKind.notAuthorized] (an EXPECTED pre-claim signal the screen uses
  /// to render the minimal view, not a bug).
  Future<LabOrderDetail> openDetail(
    String orderId, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_get_lab_order_detail', params: {
        'p_order_id': orderId,
      }) as Map<String, dynamic>;
      return LabOrderDetail.fromJson(result);
    } on PostgrestException catch (e) {
      if (e.message.contains('not_authorized') ||
          e.message.contains('not_authenticated')) {
        throw LabOrderException(errorMessage ?? _fallbackMessage,
            kind: LabOrderErrorKind.notAuthorized);
      }
      throw LabOrderException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabOrderException(errorMessage ?? _fallbackMessage,
            kind: LabOrderErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Claims the order via the atomic idempotent `api_accept_service_request` (…0079).
  /// The acting lab org defaults to the caller's primary lab membership server-side.
  /// A LOSING claim RETURNs `{claimed:false}` (never RAISEs — the …0042 Rule-1
  /// lesson) → [LabAcceptResult.claimed]==false, not a thrown exception. A transport /
  /// permission failure throws the localized [LabOrderException].
  Future<LabAcceptResult> accept(
    String orderId, {
    String? errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_accept_service_request', params: {
        'p_service_request_id': orderId,
      }) as Map<String, dynamic>;
      return LabAcceptResult.fromJson(result);
    } on PostgrestException {
      throw LabOrderException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabOrderException(errorMessage ?? _fallbackMessage,
            kind: LabOrderErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Rejects the held order with a REQUIRED [reason] via `api_reject_service_request`
  /// (…0079): status → 'revoked' (a soft-flip, never DELETE) + the ordering provider
  /// is notified. The reason is stored ENCRYPTED server-side and must be ≥ 10 chars
  /// (the RPC re-checks; the sheet also client-gates it). Only the HOLDING lab may
  /// reject (server-enforced); a non-holder / short reason surfaces the localized
  /// [errorMessage].
  Future<void> reject(
    String orderId,
    String reason, {
    String? errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_reject_service_request', params: {
        'p_service_request_id': orderId,
        'p_reason': reason,
      });
    } on PostgrestException {
      throw LabOrderException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabOrderException(errorMessage ?? _fallbackMessage,
            kind: LabOrderErrorKind.offline);
      }
      rethrow;
    }
  }

  /// Puts the held order on hold (awaiting re-collection) via
  /// `api_hold_service_request` (…0079): status → 'on-hold' (a soft-flip) + the
  /// ordering provider is notified. Only the HOLDING lab may hold (server-enforced).
  Future<void> hold(
    String orderId, {
    String? errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_hold_service_request', params: {
        'p_service_request_id': orderId,
      });
    } on PostgrestException {
      throw LabOrderException(errorMessage ?? _fallbackMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw LabOrderException(errorMessage ?? _fallbackMessage,
            kind: LabOrderErrorKind.offline);
      }
      rethrow;
    }
  }
}
