import 'package:freezed_annotation/freezed_annotation.dart';

part 'provider_badge.freezed.dart';

/// The provider's own badge, returned by `public.api_get_my_provider_badge`
/// (…0066). [badgeToken] is the OPAQUE, rotatable identifier the QR encodes
/// (the patients.card_token idiom — carries NO PHI, T-04-36); the rest is the
/// minimal boarding-pass identity (name / role / facility), never contact/PHI.
///
/// Mirrors [PatientLookupResult]'s Freezed + defensive-`fromJson` shape
/// (`lib/features/clinician/lookup/domain/patient_lookup_result.dart`) — a
/// manual `fromJson` factory (no json_serializable delegation), so only the
/// `.freezed.dart` part is generated.
@freezed
abstract class ProviderBadge with _$ProviderBadge {
  const ProviderBadge._();

  const factory ProviderBadge({
    required String badgeToken,
    String? label,
    String? role,
    String? facilityName,
  }) = _ProviderBadge;

  /// Parses `api_get_my_provider_badge`'s jsonb. Defensive on every field so a
  /// missing identity field never crashes the badge screen. A **block body**
  /// (not an `=>` redirect) so Freezed treats it as a custom `fromJson` and does
  /// NOT wire json_serializable delegation (the PatientLookupResult precedent —
  /// avoids the undefined `_$ProviderBadgeFromJson` / missing-`.g.dart` trap).
  factory ProviderBadge.fromJson(Map<String, dynamic> json) {
    return ProviderBadge(
      badgeToken: (json['badge_token'] as String?) ?? '',
      label: json['label'] as String?,
      role: json['role'] as String?,
      facilityName: json['facility_name'] as String?,
    );
  }
}

/// The patient-side resolution of a scanned provider badge, returned by
/// `public.api_resolve_provider_badge` (…0066). On [found], [granteeUserId] is
/// the provider's `auth.users.id` the STANDARD `api_grant_consent` consumes as
/// its `p_grantee_user_id` (no forked grant path — T-04-37), and the identity
/// (name/role/facility) is the same minimal projection the …0045 directory
/// discloses (never contact/PHI). An unknown/rotated/non-clinical token → a
/// [found] `false` miss with no grantee.
///
/// Plain immutable DTO (mirrors [TreatmentOpen] / [GranteeSearchResult]) — no
/// codegen needed.
class ProviderBadgeGrantee {
  const ProviderBadgeGrantee({
    required this.found,
    this.granteeUserId,
    this.label,
    this.role,
    this.facilityName,
  });

  final bool found;
  final String? granteeUserId;
  final String? label;
  final String? role;
  final String? facilityName;

  factory ProviderBadgeGrantee.fromJson(Map<String, dynamic> json) =>
      ProviderBadgeGrantee(
        found: (json['found'] as bool?) ?? false,
        granteeUserId: json['grantee_user_id'] as String?,
        label: json['label'] as String?,
        role: json['role'] as String?,
        facilityName: json['facility_name'] as String?,
      );
}
