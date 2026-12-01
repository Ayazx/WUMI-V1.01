import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/net/offline_detection.dart';
import '../domain/consent_grant.dart';
import '../domain/grantee_search_result.dart';

/// A typed failure for the consent grant/revoke/approve/deny flows
/// (CONSENT-01/02). Carries a user-safe, already-localized message; mirrors
/// [PatientIdentityException]'s shape (`lib/features/patient/data/patient_repository.dart`).
class ConsentException implements Exception {
  const ConsentException(this.message);

  /// User-facing, localized message (the caller passes the localized string).
  final String message;

  @override
  String toString() => 'ConsentException: $message';
}

/// Access level for scoped consent grants (migration 0209).
enum ConsentAccessLevel { readOnly, readWrite }

/// Result payload returned by `api_grant_scoped_consent` / `api_update_consent_scope`.
class ScopedConsentResult {
  const ScopedConsentResult({
    required this.consentId,
    required this.accessLevel,
    required this.scope,
    this.category,
    this.expiresAt,
    required this.status,
  });

  final String consentId;
  final ConsentAccessLevel accessLevel;
  final String scope;
  final String? category;
  final DateTime? expiresAt;
  final String status;

  factory ScopedConsentResult.fromJson(Map<String, dynamic> json) =>
      ScopedConsentResult(
        consentId: (json['consent_id'] as String?) ?? '',
        accessLevel: json['access_level'] == 'read_write'
            ? ConsentAccessLevel.readWrite
            : ConsentAccessLevel.readOnly,
        scope: (json['scope'] as String?) ?? 'whole',
        category: json['category'] as String?,
        expiresAt: json['expires_at'] is String
            ? DateTime.tryParse(json['expires_at'] as String)
            : null,
        status: (json['status'] as String?) ?? 'active',
      );
}

/// Result payload returned by `api_revoke_all_consents`.
class RevokeAllConsentsResult {
  const RevokeAllConsentsResult({
    required this.revokedCount,
    required this.rejectedCount,
  });

  final int revokedCount;
  final int rejectedCount;

  factory RevokeAllConsentsResult.fromJson(Map<String, dynamic> json) =>
      RevokeAllConsentsResult(
        revokedCount: (json['revoked'] as num?)?.toInt() ??
            (json['revoked_count'] as num?)?.toInt() ??
            0,
        rejectedCount: (json['rejected'] as num?)?.toInt() ??
            (json['rejected_count'] as num?)?.toInt() ??
            0,
      );
}

/// Thin wrapper over `public.api_list_my_consents` / `api_grant_consent` /
/// `api_revoke_consent` / `api_request_consent` (Plan 03 RPCs consumed by this
/// plan's UI, plus Task 1's `api_list_my_consents`) and Plan 10's
/// `api_search_consent_grantees` (the grantee-directory lookup). NO business
/// logic, NO Riverpod — mirrors [PatientRepository]'s shape.
class ConsentRepository {
  ConsentRepository(this._supabase);

  final SupabaseClient _supabase;

  /// Loads the caller's own consent list (any status, including pending
  /// provider-requests) with minimal grantee labels (Task 1, Review M).
  Future<List<ConsentGrant>> listMyConsents() async {
    final result =
        await _supabase.rpc('api_list_my_consents') as List<dynamic>;
    return result
        .cast<Map<String, dynamic>>()
        .map(ConsentGrant.fromJson)
        .toList(growable: false);
  }

  /// Resolves REAL grantees through the enumeration-resistant directory RPC
  /// `api_search_consent_grantees` (migration …0045, Plan 10 — the SC3/CR-02
  /// gap closure): active clinical staff by >=3-char name query or exact
  /// registered email, and active facilities (empty [query] = legitimate
  /// facility browse). [type] null searches both branches. Each result carries
  /// only the minimal `type/id/label/sublabel` projection — never the
  /// grantee's contact info or PHI (Review M, T-02-61).
  ///
  /// [rateLimitedMessage] (Plan 11, locked Variant A P2 states): the server's
  /// `rate_limited` signal (the 120/rolling-hour cap, T-02-63) surfaces as a
  /// distinct calm cooldown message instead of the generic [errorMessage] —
  /// the caller passes both already-localized strings, keeping this boundary
  /// message-only like every other [ConsentException] site.
  Future<List<GranteeSearchResult>> searchGrantees({
    required String query,
    ConsentGranteeType? type,
    required String errorMessage,
    String? rateLimitedMessage,
  }) async {
    try {
      final result =
          await _supabase.rpc('api_search_consent_grantees', params: {
        'p_query': query,
        'p_grantee_type': type == null ? null : _granteeTypeWire(type),
      }) as List<dynamic>;
      return result
          .cast<Map<String, dynamic>>()
          .map(GranteeSearchResult.fromJson)
          .toList(growable: false);
    } on PostgrestException catch (e) {
      if (e.message.contains('rate_limited') && rateLimitedMessage != null) {
        throw ConsentException(rateLimitedMessage);
      }
      throw ConsentException(errorMessage);
    } catch (e) {
      // WR-03 — same connectivity-failure boundary as [grantConsent].
      if (looksOffline(e)) {
        throw ConsentException(errorMessage);
      }
      rethrow;
    }
  }

  /// Grants (or idempotently re-grants) consent to a provider or facility.
  /// [patientId] is the caller's OWN `patients.id` — the server verifies
  /// ownership regardless (T-02-13), this is the RPC parameter shape.
  Future<String> grantConsent({
    required String patientId,
    required ConsentGranteeType granteeType,
    String? granteeUserId,
    String? granteeFacilityId,
    required ConsentScope scope,
    ConsentCategory? category,
    DateTime? expiresAt,
    required String errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_grant_consent', params: {
        'p_patient_id': patientId,
        'p_grantee_type': _granteeTypeWire(granteeType),
        'p_grantee_user_id': granteeUserId,
        'p_grantee_facility_id': granteeFacilityId,
        'p_scope': _scopeWire(scope),
        'p_category': category == null ? null : _categoryWire(category),
        'p_expires_at': expiresAt?.toIso8601String(),
      });
      return result as String;
    } on PostgrestException {
      throw ConsentException(errorMessage);
    } catch (e) {
      // WR-03 (02-REVIEW.md): a connectivity failure mid-call (bare
      // ClientException/SocketException, NOT a PostgrestException) must not
      // escape the repository boundary uncaught — mirrors
      // PatientRepository/ClaimRepository's shared offline branch
      // (ENGINEERING.md §2 principle 8). Non-network unknowns still rethrow.
      if (looksOffline(e)) {
        throw ConsentException(errorMessage);
      }
      rethrow;
    }
  }

  /// Revokes a consent grant immediately (CONSENT-02 — takes effect at the
  /// DB the moment this RPC returns, no JWT-cached consent).
  Future<void> revokeConsent({
    required String consentId,
    required String errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_revoke_consent', params: {
        'p_consent_id': consentId,
      });
    } on PostgrestException {
      throw ConsentException(errorMessage);
    } catch (e) {
      // WR-03 — same connectivity-failure boundary as [grantConsent].
      if (looksOffline(e)) {
        throw ConsentException(errorMessage);
      }
      rethrow;
    }
  }

  /// Approves a pending provider-request row (CR-03 fix, 02-REVIEW.md): calls
  /// `api_approve_consent_request`, which flips the EXISTING 'proposed' row
  /// identified by [consentId] to 'active' IN PLACE — server-side, without
  /// ever needing the grantee's user/facility id to be re-supplied by the
  /// client. This replaces the prior approach (re-deriving target/scope/
  /// category and calling the idempotent `api_grant_consent` upsert), which
  /// silently created a SEPARATE, untargeted consent row instead of updating
  /// the original request (the …0024 partial-unique index does not match a
  /// NULL-grantee call against an existing non-null-grantee row).
  Future<void> approveRequest({
    required String consentId,
    required String errorMessage,
  }) async {
    try {
      await _supabase.rpc('api_approve_consent_request', params: {
        'p_consent_id': consentId,
      });
    } on PostgrestException {
      throw ConsentException(errorMessage);
    } catch (e) {
      // WR-03 — same connectivity-failure boundary as [grantConsent].
      if (looksOffline(e)) {
        throw ConsentException(errorMessage);
      }
      rethrow;
    }
  }

  /// Denying a provider request is a revoke of the 'proposed' row (the same
  /// immediate-effect RPC; a denied request never becomes active).
  Future<void> denyRequest({
    required String consentId,
    required String errorMessage,
  }) {
    return revokeConsent(consentId: consentId, errorMessage: errorMessage);
  }

  /// Grants scoped consent (`read_only` or `read_write`) via
  /// `api_grant_scoped_consent` (migration 0209).
  Future<ScopedConsentResult> grantScopedConsent({
    required String patientId,
    required ConsentGranteeType granteeType,
    required ConsentAccessLevel accessLevel,
    String? granteeUserId,
    String? granteeFacilityId,
    ConsentScope scope = ConsentScope.whole,
    ConsentCategory? category,
    DateTime? expiresAt,
    required String errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_grant_scoped_consent', params: {
        'p_patient_id': patientId,
        'p_grantee_type': _granteeTypeWire(granteeType),
        'p_access_level': _accessLevelWire(accessLevel),
        'p_grantee_user_id': granteeUserId,
        'p_grantee_facility_id': granteeFacilityId,
        'p_scope': _scopeWire(scope),
        'p_category': category == null ? null : _categoryWire(category),
        'p_expires_at': expiresAt?.toIso8601String(),
      });
      return ScopedConsentResult.fromJson(_mapResult(result));
    } on PostgrestException {
      throw ConsentException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ConsentException(errorMessage);
      }
      rethrow;
    }
  }

  /// Narrows or widens an active consent grant's access level or expiry via
  /// `api_update_consent_scope` (migration 0209).
  Future<ScopedConsentResult> updateConsentScope({
    required String consentId,
    ConsentAccessLevel? accessLevel,
    DateTime? expiresAt,
    bool clearExpiry = false,
    required String errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_update_consent_scope', params: {
        'p_consent_id': consentId,
        'p_access_level':
            accessLevel == null ? null : _accessLevelWire(accessLevel),
        'p_expires_at': expiresAt?.toIso8601String(),
        'p_clear_expiry': clearExpiry,
      });
      return ScopedConsentResult.fromJson(_mapResult(result));
    } on PostgrestException {
      throw ConsentException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ConsentException(errorMessage);
      }
      rethrow;
    }
  }

  /// Immediately revokes all active grants and rejects pending requests for
  /// [patientId] via `api_revoke_all_consents` (migration 0209).
  Future<RevokeAllConsentsResult> revokeAllConsents({
    required String patientId,
    String? reason,
    required String errorMessage,
  }) async {
    try {
      final result = await _supabase.rpc('api_revoke_all_consents', params: {
        'p_patient_id': patientId,
        'p_reason': reason,
      });
      return RevokeAllConsentsResult.fromJson(_mapResult(result));
    } on PostgrestException {
      throw ConsentException(errorMessage);
    } catch (e) {
      if (looksOffline(e)) {
        throw ConsentException(errorMessage);
      }
      rethrow;
    }
  }

  String _accessLevelWire(ConsentAccessLevel level) => switch (level) {
        ConsentAccessLevel.readOnly => 'read_only',
        ConsentAccessLevel.readWrite => 'read_write',
      };

  Map<String, dynamic> _mapResult(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }

  String _granteeTypeWire(ConsentGranteeType type) => switch (type) {
        ConsentGranteeType.provider => 'provider',
        ConsentGranteeType.facility => 'facility',
      };

  String _scopeWire(ConsentScope scope) => switch (scope) {
        ConsentScope.whole => 'whole',
        ConsentScope.category => 'category',
      };

  String _categoryWire(ConsentCategory category) => switch (category) {
        ConsentCategory.labs => 'labs',
        ConsentCategory.prescriptions => 'prescriptions',
        ConsentCategory.encounters => 'encounters',
        ConsentCategory.imaging => 'imaging',
      };
}
