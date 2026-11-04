// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'auth_actions_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Exposes the auth ACTIONS (sign in / sign up / sign out / forgot password) as
/// an [AsyncValue]-typed command surface for the UI.
///
/// State semantics: `AsyncData(null)` = idle/success, `AsyncLoading` = in
/// flight, `AsyncError` = the last action failed (the UI maps the error to a
/// generic, enumeration-safe message — D-45). Each method delegates to
/// [AuthRepository]; [authStateProvider] reacts to the underlying Supabase auth
/// events on its own.

@ProviderFor(AuthActions)
final authActionsProvider = AuthActionsProvider._();

/// Exposes the auth ACTIONS (sign in / sign up / sign out / forgot password) as
/// an [AsyncValue]-typed command surface for the UI.
///
/// State semantics: `AsyncData(null)` = idle/success, `AsyncLoading` = in
/// flight, `AsyncError` = the last action failed (the UI maps the error to a
/// generic, enumeration-safe message — D-45). Each method delegates to
/// [AuthRepository]; [authStateProvider] reacts to the underlying Supabase auth
/// events on its own.
final class AuthActionsProvider
    extends $NotifierProvider<AuthActions, AsyncValue<void>> {
  /// Exposes the auth ACTIONS (sign in / sign up / sign out / forgot password) as
  /// an [AsyncValue]-typed command surface for the UI.
  ///
  /// State semantics: `AsyncData(null)` = idle/success, `AsyncLoading` = in
  /// flight, `AsyncError` = the last action failed (the UI maps the error to a
  /// generic, enumeration-safe message — D-45). Each method delegates to
  /// [AuthRepository]; [authStateProvider] reacts to the underlying Supabase auth
  /// events on its own.
  AuthActionsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'authActionsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$authActionsHash();

  @$internal
  @override
  AuthActions create() => AuthActions();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AsyncValue<void> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AsyncValue<void>>(value),
    );
  }
}

String _$authActionsHash() => r'e58eecb46d2f2651eb610fa98685d0b5f532e6a4';

/// Exposes the auth ACTIONS (sign in / sign up / sign out / forgot password) as
/// an [AsyncValue]-typed command surface for the UI.
///
/// State semantics: `AsyncData(null)` = idle/success, `AsyncLoading` = in
/// flight, `AsyncError` = the last action failed (the UI maps the error to a
/// generic, enumeration-safe message — D-45). Each method delegates to
/// [AuthRepository]; [authStateProvider] reacts to the underlying Supabase auth
/// events on its own.

abstract class _$AuthActions extends $Notifier<AsyncValue<void>> {
  AsyncValue<void> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<void>, AsyncValue<void>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<void>, AsyncValue<void>>,
              AsyncValue<void>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
