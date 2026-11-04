import 'package:freezed_annotation/freezed_annotation.dart';

import 'consent_grant.dart';

part 'grantee_search_result.freezed.dart';

/// One row of the grantee directory returned by
/// `public.api_search_consent_grantees` (migration …0045) — the
/// enumeration-resistant lookup the Plan-11 grant sheet uses to resolve a REAL
/// grantee (a concrete `auth.users.id` / `facilities.id`) before calling
/// `api_grant_consent` (the SC3/CR-02 gap closure).
///
/// Deliberately minimal (Review M stance, T-02-61): the server projects EXACTLY
/// `grantee_type / id / label / sublabel` — never the grantee's email, phone,
/// CNIC, or any PHI. [sublabel] is the raw role token (`doctor`, `nurse`, …)
/// for providers or the facility type (`clinic`, `hospital`, …) for
/// facilities; the UI localizes it.
@freezed
abstract class GranteeSearchResult with _$GranteeSearchResult {
  const factory GranteeSearchResult({
    /// Whether this row targets a provider (person) or a facility.
    required ConsentGranteeType type,

    /// The concrete grant target: `auth.users.id` for a provider,
    /// `facilities.id` for a facility — exactly what
    /// `api_grant_consent(p_grantee_user_id / p_grantee_facility_id)` needs.
    required String id,

    /// Display name only (provider `display_name` / facility name) — never
    /// contact info or PHI.
    required String label,

    /// Raw role token (provider) or facility type (facility); nullable because
    /// `facilities.type` is nullable until Phase-8 facility management fills
    /// it. The client renders/localizes it.
    String? sublabel,
  }) = _GranteeSearchResult;

  /// Parses ONE element of the `api_search_consent_grantees` jsonb array.
  ///
  /// Tolerance policy (WR-07, 02-REVIEW.md — mirrors
  /// `ConsentGrant._granteeTypeFromWire`): a legitimately ABSENT (null) field
  /// gets a safe default, but an unrecognized NON-NULL `grantee_type` wire
  /// value throws a [StateError] — silently mis-classifying a facility result
  /// as a provider would target the WRONG grant RPC parameter and mask a real
  /// server/client contract drift behind a wrong icon instead of failing
  /// loudly.
  factory GranteeSearchResult.fromJson(Map<String, dynamic> json) {
    return GranteeSearchResult(
      type: _granteeTypeFromWire(json['grantee_type'] as String?),
      id: json['id'] as String,
      label: json['label'] as String,
      sublabel: json['sublabel'] as String?,
    );
  }

  static ConsentGranteeType _granteeTypeFromWire(String? wire) =>
      switch (wire) {
        'provider' => ConsentGranteeType.provider,
        'facility' => ConsentGranteeType.facility,
        // Legitimately absent → the historical default (WR-07).
        null => ConsentGranteeType.provider,
        _ => throw StateError(
            'Unrecognized grantee_search grantee_type wire value: "$wire"',
          ),
      };
}
