import 'package:freezed_annotation/freezed_annotation.dart';

part 'admin_user.freezed.dart';

/// The three override states a permission can be in for a user (UI-SPEC 7.2,
/// deny-wins D-30). `inherited` = no override row (the role default applies);
/// `grant`/`deny` = an explicit per-user override.
enum OverrideEffect { inherited, grant, deny }

/// A single per-user permission override row, as returned by api_list_admin_users.
@freezed
abstract class PermissionOverride with _$PermissionOverride {
  const factory PermissionOverride({
    required String permission,

    /// 'grant' | 'deny' (the DB only ever stores these two; absence == inherited).
    required OverrideEffect effect,

    /// Facility scope; null = a global override.
    String? facilityId,
  }) = _PermissionOverride;
}

/// One recorded practitioner specialty (D7-10), as returned by
/// api_list_admin_users. [display] is the regulated PMDC Appendix III name —
/// always what is shown; the client never renders or stores a name of its own.
@freezed
abstract class PractitionerSpecialty with _$PractitionerSpecialty {
  const factory PractitionerSpecialty({
    required String code,
    required String display,
    @Default(false) bool isPrimary,
  }) = _PractitionerSpecialty;
}

/// An administer-able user as seen by an admin (UI-SPEC 7.1/7.2). Assembled from
/// public.api_list_admin_users — RLS-scoped so the caller only ever receives
/// users they may administer (super_admin → all; facility admin → own facility).
@freezed
abstract class AdminUser with _$AdminUser {
  const AdminUser._();

  const factory AdminUser({
    required String id,
    required String email,
    String? displayName,

    /// Coarse role (one of the 9-role model values).
    required String role,

    /// 'active' | 'pending'.
    required String status,

    /// The user's explicit per-permission overrides (grant/deny rows).
    required List<PermissionOverride> overrides,

    /// The role a pending user requested at signup (no-code path; may be
    /// 'other'). Null once active. Drives the approval screen (D-25 refinement).
    String? requestedRole,

    /// The "Other" explanation a pending user provided; null otherwise.
    String? roleRequestReason,

    /// D7-10 — the specialty CODES a doctor DECLARED at sign-up, carried in the
    /// same client-supplied `raw_user_meta_data` envelope as [requestedRole].
    ///
    /// ⚠ A CLAIM, NEVER AUTHORITY. The applicant typed it; nothing downstream
    /// reads it as fact. It exists so the approving admin can see what was asked
    /// for and confirm or change it before committing. Unlike [requestedRole] it
    /// SURVIVES approval, because api_approve_staff_member clears the request
    /// columns and an admin re-opening the user should still see the
    /// declaration.
    @Default(<String>[]) List<String> requestedSpecialties,

    /// D7-10 — the specialties actually RECORDED in public.practitioner_specialties
    /// today. This is the fact against which [requestedSpecialties] is a claim.
    @Default(<PractitionerSpecialty>[]) List<PractitionerSpecialty> specialties,
  }) = _AdminUser;

  /// Whether this user is awaiting approval (drives the "Approve" action, D-34).
  bool get isPending => status == 'pending';

  /// The effective override state for [permission] at [facilityId] — `grant`/
  /// `deny` if an override row exists (global or matching facility), else
  /// `inherited`. A deny row always takes precedence (deny-wins, D-30).
  OverrideEffect effectFor(String permission, {String? facilityId}) {
    OverrideEffect result = OverrideEffect.inherited;
    for (final o in overrides) {
      if (o.permission != permission) continue;
      final matchesScope =
          o.facilityId == null || o.facilityId == facilityId;
      if (!matchesScope) continue;
      if (o.effect == OverrideEffect.deny) return OverrideEffect.deny; // wins
      if (o.effect == OverrideEffect.grant) result = OverrideEffect.grant;
    }
    return result;
  }

  /// Parses one row from the api_list_admin_users JSONB array.
  factory AdminUser.fromJson(Map<String, dynamic> json) {
    final rawOverrides = (json['overrides'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    return AdminUser(
      id: json['id'] as String,
      email: (json['email'] as String?) ?? '',
      displayName: json['display_name'] as String?,
      role: (json['role'] as String?) ?? 'patient',
      status: (json['status'] as String?) ?? 'active',
      requestedRole: json['requested_role'] as String?,
      roleRequestReason: json['role_request_reason'] as String?,
      // Defensive on both: raw_user_meta_data is CLIENT-supplied, so a hostile
      // or malformed value must not break the roster for every admin. The RPC
      // already coerces a non-array to [], and this mirrors that on the client.
      requestedSpecialties: (json['requested_specialties'] as List<dynamic>? ??
              const [])
          .map((c) => c.toString())
          .toList(growable: false),
      specialties: (json['specialties'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((sp) => PractitionerSpecialty(
                code: sp['code'] as String? ?? '',
                display: sp['display'] as String? ?? '',
                isPrimary: sp['is_primary'] as bool? ?? false,
              ))
          .toList(growable: false),
      overrides: rawOverrides.map((o) {
        return PermissionOverride(
          permission: o['permission'] as String,
          effect: (o['effect'] as String?) == 'deny'
              ? OverrideEffect.deny
              : OverrideEffect.grant,
          facilityId: o['facility_id'] as String?,
        );
      }).toList(growable: false),
    );
  }
}
