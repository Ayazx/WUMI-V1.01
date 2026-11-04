import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_claims.dart';

part 'app_user.freezed.dart';

/// The app-side projection of an authenticated user, assembled from the Supabase
/// [User] plus the cosmetic [AppClaims] decoded from the access-token JWT.
///
/// D-42 / D-50 COMPLIANCE:
///   * No `cnic` field — CNIC is Phase 2 (opaque-token pattern). Phase-1
///     [AppUser] carries NO PII beyond the email.
///   * No `effectivePermissions` field — the JWT never carries fine-grained
///     permissions; those are a LIVE database read (`api_has_permission`), never
///     cached on the client (D-37: "the claim gates pixels; the helper gates
///     data").
///   * [requiresMfa] is COMPUTED from the role — true for the 8 staff/privileged
///     roles, false for `patient` (MFA is optional for patients, D-50).
@freezed
abstract class AppUser with _$AppUser {
  const AppUser._();

  const factory AppUser({
    /// Supabase `auth.users.id` (UUID).
    required String id,

    /// Verified login email.
    required String email,

    /// Coarse role from the JWT claim (used only for shell routing).
    required String role,

    /// Account status: `active` | `pending` (drives the awaiting-approval gate).
    required String status,

    /// Cosmetic permission version from the JWT (drives the D-38 staleness check).
    required int permVersion,

    /// Computed: whether this role MUST complete MFA (the 8 staff roles).
    required bool requiresMfa,

    /// Whether the current session has already satisfied MFA (AAL2).
    ///
    /// Set from the live Supabase MFA assurance level by the caller; defaults to
    /// false. The GoRouter redirect sends `requiresMfa && !hasMfaVerified` users
    /// to the MFA challenge screen.
    required bool hasMfaVerified,
  }) = _AppUser;

  /// The 8 staff / privileged roles that REQUIRE MFA (D-50). `patient` is
  /// deliberately excluded (MFA optional). `head_nurse` is NOT a separate role
  /// (D-42 — seniority is a permission override on the `nurse` role), so the set
  /// is exactly the 8 non-patient values of the 9-role model.
  static const Set<String> mfaRequiredRoles = {
    'doctor',
    'nurse',
    'lab_technician',
    'lab_admin',
    'pharmacist',
    'clinic_admin',
    'hospital_admin',
    'super_admin',
  };

  /// Builds an [AppUser] from a Supabase [User] and the decoded [AppClaims].
  ///
  /// [hasMfaVerified] is supplied by the caller from the live MFA assurance
  /// level (`getAuthenticatorAssuranceLevel().currentLevel == aal2`); it is not
  /// derivable from the [User] object alone.
  factory AppUser.fromSupabaseUser(
    User user,
    AppClaims claims, {
    bool hasMfaVerified = false,
  }) {
    return AppUser(
      id: user.id,
      email: user.email ?? '',
      role: claims.role,
      status: claims.status,
      permVersion: claims.permVersion,
      requiresMfa: mfaRequiredRoles.contains(claims.role),
      hasMfaVerified: hasMfaVerified,
    );
  }
}
