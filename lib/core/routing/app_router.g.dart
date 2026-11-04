// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_router.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Provides the app-wide [GoRouter] as a Riverpod-managed singleton.
///
/// Routes:
///   - Auth/account: /login, /register, /verify-email, /forgot-password,
///     /reset-password, /awaiting-approval, /mfa-setup, /mfa-challenge,
///     /phone-add, /security-settings, /account/security, /vault
///     (MFA setup/challenge + phone-add are REAL as of 01-08; Security/Vault are
///     placeholders until 01-09)
///   - Role shells (StatefulShellRoute): /patient/*, /doctor/*, /nurse/*,
///     /lab/*, /pharmacist/*, /admin/*, /super-admin/*
///   - Debug only: /debug (DebugMenuScreen; absent from release APKs)
///
/// Phase 1: initialLocation is /login; [_redirect] gates every navigation
/// (auth → pending → MFA → role shell, plus cross-role blocking) and a
/// `ValueNotifier` listening to [authStateProvider] AND [mfaFactorsProvider] is
/// wired as `refreshListenable` so auth-state changes AND a resolved/refreshed
/// MFA factor list both re-evaluate the redirect (the D-50 gate reads factors).

@ProviderFor(appRouter)
final appRouterProvider = AppRouterProvider._();

/// Provides the app-wide [GoRouter] as a Riverpod-managed singleton.
///
/// Routes:
///   - Auth/account: /login, /register, /verify-email, /forgot-password,
///     /reset-password, /awaiting-approval, /mfa-setup, /mfa-challenge,
///     /phone-add, /security-settings, /account/security, /vault
///     (MFA setup/challenge + phone-add are REAL as of 01-08; Security/Vault are
///     placeholders until 01-09)
///   - Role shells (StatefulShellRoute): /patient/*, /doctor/*, /nurse/*,
///     /lab/*, /pharmacist/*, /admin/*, /super-admin/*
///   - Debug only: /debug (DebugMenuScreen; absent from release APKs)
///
/// Phase 1: initialLocation is /login; [_redirect] gates every navigation
/// (auth → pending → MFA → role shell, plus cross-role blocking) and a
/// `ValueNotifier` listening to [authStateProvider] AND [mfaFactorsProvider] is
/// wired as `refreshListenable` so auth-state changes AND a resolved/refreshed
/// MFA factor list both re-evaluate the redirect (the D-50 gate reads factors).

final class AppRouterProvider
    extends $FunctionalProvider<GoRouter, GoRouter, GoRouter>
    with $Provider<GoRouter> {
  /// Provides the app-wide [GoRouter] as a Riverpod-managed singleton.
  ///
  /// Routes:
  ///   - Auth/account: /login, /register, /verify-email, /forgot-password,
  ///     /reset-password, /awaiting-approval, /mfa-setup, /mfa-challenge,
  ///     /phone-add, /security-settings, /account/security, /vault
  ///     (MFA setup/challenge + phone-add are REAL as of 01-08; Security/Vault are
  ///     placeholders until 01-09)
  ///   - Role shells (StatefulShellRoute): /patient/*, /doctor/*, /nurse/*,
  ///     /lab/*, /pharmacist/*, /admin/*, /super-admin/*
  ///   - Debug only: /debug (DebugMenuScreen; absent from release APKs)
  ///
  /// Phase 1: initialLocation is /login; [_redirect] gates every navigation
  /// (auth → pending → MFA → role shell, plus cross-role blocking) and a
  /// `ValueNotifier` listening to [authStateProvider] AND [mfaFactorsProvider] is
  /// wired as `refreshListenable` so auth-state changes AND a resolved/refreshed
  /// MFA factor list both re-evaluate the redirect (the D-50 gate reads factors).
  AppRouterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appRouterProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appRouterHash();

  @$internal
  @override
  $ProviderElement<GoRouter> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  GoRouter create(Ref ref) {
    return appRouter(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GoRouter value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GoRouter>(value),
    );
  }
}

String _$appRouterHash() => r'549d383cb813cd922fbcb0921fc7a1194aed9870';
