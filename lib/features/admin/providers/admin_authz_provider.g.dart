// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'admin_authz_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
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

@ProviderFor(AdminAuthz)
final adminAuthzProvider = AdminAuthzProvider._();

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
final class AdminAuthzProvider
    extends $AsyncNotifierProvider<AdminAuthz, List<AdminUser>> {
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
  AdminAuthzProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'adminAuthzProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$adminAuthzHash();

  @$internal
  @override
  AdminAuthz create() => AdminAuthz();
}

String _$adminAuthzHash() => r'006e882125aacb1d50c1a1cac9cf802b0a4d406d';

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

abstract class _$AdminAuthz extends $AsyncNotifier<List<AdminUser>> {
  FutureOr<List<AdminUser>> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<List<AdminUser>>, List<AdminUser>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<AdminUser>>, List<AdminUser>>,
              AsyncValue<List<AdminUser>>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

/// The set of catalog permissions the CURRENT admin holds (global scope), used by
/// the User-detail screen to render a permission row read-only when the acting
/// admin doesn't hold it (subset-of-own, D-47, UI-SPEC 7.2). Resolved live via
/// api_has_permission per catalog permission — the JWT never carries fine-grained
/// permissions (D-37).

@ProviderFor(callerHeldPermissions)
final callerHeldPermissionsProvider = CallerHeldPermissionsProvider._();

/// The set of catalog permissions the CURRENT admin holds (global scope), used by
/// the User-detail screen to render a permission row read-only when the acting
/// admin doesn't hold it (subset-of-own, D-47, UI-SPEC 7.2). Resolved live via
/// api_has_permission per catalog permission — the JWT never carries fine-grained
/// permissions (D-37).

final class CallerHeldPermissionsProvider
    extends
        $FunctionalProvider<
          AsyncValue<Set<String>>,
          Set<String>,
          FutureOr<Set<String>>
        >
    with $FutureModifier<Set<String>>, $FutureProvider<Set<String>> {
  /// The set of catalog permissions the CURRENT admin holds (global scope), used by
  /// the User-detail screen to render a permission row read-only when the acting
  /// admin doesn't hold it (subset-of-own, D-47, UI-SPEC 7.2). Resolved live via
  /// api_has_permission per catalog permission — the JWT never carries fine-grained
  /// permissions (D-37).
  CallerHeldPermissionsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'callerHeldPermissionsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$callerHeldPermissionsHash();

  @$internal
  @override
  $FutureProviderElement<Set<String>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Set<String>> create(Ref ref) {
    return callerHeldPermissions(ref);
  }
}

String _$callerHeldPermissionsHash() =>
    r'a7faf3a67fd77a977034b48fb98d690bff5fc601';

/// Whether the current admin holds the `staff.manage` permission — the LIVE gate
/// for the admin shell's Authz tab (Plan 01-07, UI-SPEC 6.1 / D-37).
///
/// Reads `public.api_has_permission('staff.manage')` directly from the DB on each
/// render rather than trusting any JWT claim (the JWT carries NO fine-grained
/// permissions — `AppUser.effectivePermissions` does not exist, D-37). The RPC is
/// STABLE (reads the permission tables, never PHI), so the one extra call per
/// admin-shell render is cheap. Returns false on a null/absent result (fail-safe:
/// no permission ⇒ no tab).

@ProviderFor(adminHasStaffManage)
final adminHasStaffManageProvider = AdminHasStaffManageProvider._();

/// Whether the current admin holds the `staff.manage` permission — the LIVE gate
/// for the admin shell's Authz tab (Plan 01-07, UI-SPEC 6.1 / D-37).
///
/// Reads `public.api_has_permission('staff.manage')` directly from the DB on each
/// render rather than trusting any JWT claim (the JWT carries NO fine-grained
/// permissions — `AppUser.effectivePermissions` does not exist, D-37). The RPC is
/// STABLE (reads the permission tables, never PHI), so the one extra call per
/// admin-shell render is cheap. Returns false on a null/absent result (fail-safe:
/// no permission ⇒ no tab).

final class AdminHasStaffManageProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// Whether the current admin holds the `staff.manage` permission — the LIVE gate
  /// for the admin shell's Authz tab (Plan 01-07, UI-SPEC 6.1 / D-37).
  ///
  /// Reads `public.api_has_permission('staff.manage')` directly from the DB on each
  /// render rather than trusting any JWT claim (the JWT carries NO fine-grained
  /// permissions — `AppUser.effectivePermissions` does not exist, D-37). The RPC is
  /// STABLE (reads the permission tables, never PHI), so the one extra call per
  /// admin-shell render is cheap. Returns false on a null/absent result (fail-safe:
  /// no permission ⇒ no tab).
  AdminHasStaffManageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'adminHasStaffManageProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$adminHasStaffManageHash();

  @$internal
  @override
  $FutureProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<bool> create(Ref ref) {
    return adminHasStaffManage(ref);
  }
}

String _$adminHasStaffManageHash() =>
    r'934597da573e525ef7445ae17850676e002d3bbc';

/// The read-only role/permission catalog (UI-SPEC 7.3). Fetched once via
/// public.api_get_permission_catalog (the seeded authz.permissions +
/// role_permissions). Reused by both the catalog screen and the caller-held
/// permission resolver above.

@ProviderFor(permissionCatalog)
final permissionCatalogProvider = PermissionCatalogProvider._();

/// The read-only role/permission catalog (UI-SPEC 7.3). Fetched once via
/// public.api_get_permission_catalog (the seeded authz.permissions +
/// role_permissions). Reused by both the catalog screen and the caller-held
/// permission resolver above.

final class PermissionCatalogProvider
    extends
        $FunctionalProvider<
          AsyncValue<PermissionCatalog>,
          PermissionCatalog,
          FutureOr<PermissionCatalog>
        >
    with
        $FutureModifier<PermissionCatalog>,
        $FutureProvider<PermissionCatalog> {
  /// The read-only role/permission catalog (UI-SPEC 7.3). Fetched once via
  /// public.api_get_permission_catalog (the seeded authz.permissions +
  /// role_permissions). Reused by both the catalog screen and the caller-held
  /// permission resolver above.
  PermissionCatalogProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'permissionCatalogProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$permissionCatalogHash();

  @$internal
  @override
  $FutureProviderElement<PermissionCatalog> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<PermissionCatalog> create(Ref ref) {
    return permissionCatalog(ref);
  }
}

String _$permissionCatalogHash() => r'e4e6b2abdcbdd6200df501fd4bd3bc91a43aa188';
