import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/auth/perm_version_checker.dart';
import '../../../core/auth/supabase_provider.dart';
import '../domain/admin_user.dart';

part 'admin_authz_provider.g.dart';

/// The admin-authz controller for the Users-list + User-detail screens
/// (UI-SPEC 7.1/7.2, AUTHZ-06, D-47/D-48).
///
/// [build] fetches the RLS-scoped roster via public.api_list_admin_users — the DB
/// returns ONLY users the caller may administer (super_admin → all; facility
/// admin → own-facility users; a non-admin → empty). The UI is cosmetic; the
/// SECURITY DEFINER RPCs re-enforce every rule (AUTHZ-05).
///
/// [setOverride] is the ONLY save path for a per-user override; [approveStaff]
/// flips a pending account to active. Both delegate to the public.api_* wrappers
/// and refresh the roster on success.
@riverpod
class AdminAuthz extends _$AdminAuthz {
  @override
  Future<List<AdminUser>> build() async {
    final supabase = ref.watch(supabaseClientProvider);
    final res = await supabase.rpc('api_list_admin_users');
    final rows = (res as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    return rows.map(AdminUser.fromJson).toList(growable: false);
  }

  /// Records a doctor's specialties (D7-10) for [userId] — the admin
  /// approve-with-role capture path.
  ///
  /// Addresses the target by USER id, because a doctor being approved may not
  /// have a practitioners row yet: the DEFINER RPC resolves-or-creates it, after
  /// re-checking `staff.manage` AND `can_admin_user(target)` and that the target
  /// really is a doctor. The UI is cosmetic; every rule is re-enforced at the DB.
  /// Throws on rejection so the screen can show honest copy.
  Future<void> setSpecialties({
    required String userId,
    required List<String> codes,
    String? primaryCode,
  }) async {
    final supabase = ref.read(supabaseClientProvider);
    await supabase.rpc('api_set_practitioner_specialties', params: {
      'p_practitioner_id': null,
      'p_codes': codes,
      'p_primary': primaryCode,
      'p_for_user_id': userId,
    });
    ref.invalidateSelf();
    await future;
  }

  /// Saves a per-user override (UI-SPEC 7.2). [effect] is 'grant' or 'deny'; the
  /// DB enforces can_admin_user() + subset-of-own (D-47) regardless of the UI.
  /// Throws on rejection (the screen maps it to the scope/subset error copy).
  Future<void> setOverride({
    required String userId,
    required String permission,
    required String effect,
    String? facilityId,
  }) async {
    final supabase = ref.read(supabaseClientProvider);
    try {
      await supabase.rpc('api_admin_set_override', params: {
        'p_target_user_id': userId,
        'p_permission': permission,
        'p_effect': effect,
        'p_facility_id': facilityId,
      });
    } catch (_) {
      // DC-2 / AUTHZ-06: a rejection may mean the acting admin's own cosmetic
      // perm_version claim is stale (their authority moved). Fire-and-forget a
      // reconcile so the UI catches up, then rethrow so the screen still shows
      // its scope/subset error copy. Do NOT await before rethrow.
      unawaited(checkAndRefreshPermVersion(ref));
      rethrow;
    }
    ref.invalidateSelf();
    await future;
  }

  /// Clears a per-user override → the permission reverts to the role default
  /// ("Inherited", UI-SPEC 7.2). DELETEs the override row via
  /// api_admin_clear_override (re-checks can_admin_user at the DB, D-47). This is
  /// the path the 3-state control's "Inherited" option now takes (previously a
  /// silent no-op — D-48 follow-up). Throws on rejection.
  Future<void> clearOverride({
    required String userId,
    required String permission,
    String? facilityId,
  }) async {
    final supabase = ref.read(supabaseClientProvider);
    try {
      await supabase.rpc('api_admin_clear_override', params: {
        'p_target_user_id': userId,
        'p_permission': permission,
        'p_facility_id': facilityId,
      });
    } catch (_) {
      // DC-2 / AUTHZ-06: reconcile the acting admin's stale claim on rejection,
      // then rethrow (the screen shows its scope/subset error). No await first.
      unawaited(checkAndRefreshPermVersion(ref));
      rethrow;
    }
    ref.invalidateSelf();
    await future;
  }

  /// Approves a pending staff member AND assigns [role] (UI-SPEC 7.2 / D-34,
  /// D-25 refinement). The RPC re-checks can_admin_user(), validates the role
  /// (super_admin rejected), flips status → active, clears the request fields,
  /// and bumps perm_version.
  Future<void> approveStaff(String userId, String role) async {
    final supabase = ref.read(supabaseClientProvider);
    try {
      await supabase.rpc('api_approve_staff_member', params: {
        'p_target_user_id': userId,
        'p_role': role,
      });
    } catch (_) {
      // DC-2 / AUTHZ-06: reconcile the acting admin's stale claim on rejection,
      // then rethrow (the screen shows its scope/subset error). No await first.
      unawaited(checkAndRefreshPermVersion(ref));
      rethrow;
    }
    ref.invalidateSelf();
    await future;
  }
}

/// The set of catalog permissions the CURRENT admin holds (global scope), used by
/// the User-detail screen to render a permission row read-only when the acting
/// admin doesn't hold it (subset-of-own, D-47, UI-SPEC 7.2). Resolved live via
/// api_has_permission per catalog permission — the JWT never carries fine-grained
/// permissions (D-37).
@riverpod
Future<Set<String>> callerHeldPermissions(Ref ref) async {
  final catalog = await ref.watch(permissionCatalogProvider.future);
  final supabase = ref.read(supabaseClientProvider);
  final held = <String>{};
  for (final perm in catalog.allPermissions) {
    final ok = await supabase.rpc('api_has_permission', params: {
      'p_permission': perm,
      'p_facility_id': null,
    });
    if (ok == true) held.add(perm);
  }
  return held;
}

/// Whether the current admin holds the `staff.manage` permission — the LIVE gate
/// for the admin shell's Authz tab (Plan 01-07, UI-SPEC 6.1 / D-37).
///
/// Reads `public.api_has_permission('staff.manage')` directly from the DB on each
/// render rather than trusting any JWT claim (the JWT carries NO fine-grained
/// permissions — `AppUser.effectivePermissions` does not exist, D-37). The RPC is
/// STABLE (reads the permission tables, never PHI), so the one extra call per
/// admin-shell render is cheap. Returns false on a null/absent result (fail-safe:
/// no permission ⇒ no tab).
@riverpod
Future<bool> adminHasStaffManage(Ref ref) async {
  final supabase = ref.watch(supabaseClientProvider);
  final result = await supabase.rpc('api_has_permission', params: {
    'p_permission': 'staff.manage',
    'p_facility_id': null,
  });
  return result as bool? ?? false;
}

/// The read-only role/permission catalog (UI-SPEC 7.3). Fetched once via
/// public.api_get_permission_catalog (the seeded authz.permissions +
/// role_permissions). Reused by both the catalog screen and the caller-held
/// permission resolver above.
@riverpod
Future<PermissionCatalog> permissionCatalog(Ref ref) async {
  final supabase = ref.watch(supabaseClientProvider);
  final res = await supabase.rpc('api_get_permission_catalog');
  return PermissionCatalog.fromJson((res as Map).cast<String, dynamic>());
}

/// A permission's catalog entry (the resource.action string + its description).
class CatalogPermission {
  const CatalogPermission({required this.permission, this.description});

  final String permission;
  final String? description;
}

/// The seeded catalog: every permission + each role's default permission set.
class PermissionCatalog {
  const PermissionCatalog({
    required this.permissions,
    required this.rolePermissions,
  });

  /// All catalog permissions (permission + description), ordered.
  final List<CatalogPermission> permissions;

  /// role → its default permission strings (deny-by-default: absent == not held).
  final Map<String, List<String>> rolePermissions;

  /// Just the permission strings (for the caller-held resolver).
  List<String> get allPermissions =>
      permissions.map((p) => p.permission).toList(growable: false);

  factory PermissionCatalog.fromJson(Map<String, dynamic> json) {
    final perms = (json['permissions'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>()
        .map((p) => CatalogPermission(
              permission: p['permission'] as String,
              description: p['description'] as String?,
            ))
        .toList(growable: false);

    final rolePerms = <String, List<String>>{};
    for (final rp in (json['role_permissions'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>()) {
      final role = rp['role'] as String;
      final permission = rp['permission'] as String;
      (rolePerms[role] ??= <String>[]).add(permission);
    }
    return PermissionCatalog(permissions: perms, rolePermissions: rolePerms);
  }
}
