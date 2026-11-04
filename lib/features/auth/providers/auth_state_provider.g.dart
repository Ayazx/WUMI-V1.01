// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'auth_state_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The live authenticated-user state, derived from Supabase's
/// `onAuthStateChange` stream (AUTHZ-01).
///
/// Emits an [AppUser] (assembled from the session user + the [AppClaims] decoded
/// from the access-token JWT) whenever auth state changes, or null when signed
/// out. The GoRouter redirect (app_router.dart) reads this to drive redirects.
///
/// keepAlive: true — auth state is app-global and must not be torn down when no
/// widget is listening.

@ProviderFor(AuthState)
final authStateProvider = AuthStateProvider._();

/// The live authenticated-user state, derived from Supabase's
/// `onAuthStateChange` stream (AUTHZ-01).
///
/// Emits an [AppUser] (assembled from the session user + the [AppClaims] decoded
/// from the access-token JWT) whenever auth state changes, or null when signed
/// out. The GoRouter redirect (app_router.dart) reads this to drive redirects.
///
/// keepAlive: true — auth state is app-global and must not be torn down when no
/// widget is listening.
final class AuthStateProvider
    extends $AsyncNotifierProvider<AuthState, AppUser?> {
  /// The live authenticated-user state, derived from Supabase's
  /// `onAuthStateChange` stream (AUTHZ-01).
  ///
  /// Emits an [AppUser] (assembled from the session user + the [AppClaims] decoded
  /// from the access-token JWT) whenever auth state changes, or null when signed
  /// out. The GoRouter redirect (app_router.dart) reads this to drive redirects.
  ///
  /// keepAlive: true — auth state is app-global and must not be torn down when no
  /// widget is listening.
  AuthStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'authStateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$authStateHash();

  @$internal
  @override
  AuthState create() => AuthState();
}

String _$authStateHash() => r'cffba573e27ba1fdee98aa60bbf52eeb46c57c15';

/// The live authenticated-user state, derived from Supabase's
/// `onAuthStateChange` stream (AUTHZ-01).
///
/// Emits an [AppUser] (assembled from the session user + the [AppClaims] decoded
/// from the access-token JWT) whenever auth state changes, or null when signed
/// out. The GoRouter redirect (app_router.dart) reads this to drive redirects.
///
/// keepAlive: true — auth state is app-global and must not be torn down when no
/// widget is listening.

abstract class _$AuthState extends $AsyncNotifier<AppUser?> {
  FutureOr<AppUser?> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<AppUser?>, AppUser?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<AppUser?>, AppUser?>,
              AsyncValue<AppUser?>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
