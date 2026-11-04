import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_claims.dart';
import '../../../core/auth/supabase_provider.dart';
import '../data/auth_repository.dart';
import '../domain/app_user.dart';

part 'auth_state_provider.g.dart';

/// The live authenticated-user state, derived from Supabase's
/// `onAuthStateChange` stream (AUTHZ-01).
///
/// Emits an [AppUser] (assembled from the session user + the [AppClaims] decoded
/// from the access-token JWT) whenever auth state changes, or null when signed
/// out. The GoRouter redirect (app_router.dart) reads this to drive redirects.
///
/// keepAlive: true — auth state is app-global and must not be torn down when no
/// widget is listening.
@Riverpod(keepAlive: true)
class AuthState extends _$AuthState {
  @override
  Future<AppUser?> build() async {
    final repo = ref.watch(authRepositoryProvider);
    final supabase = ref.watch(supabaseClientProvider);

    // Push a fresh AppUser on every auth event (sign-in, sign-out, token
    // refresh, MFA upgrade) by updating `state` directly.
    //
    // We deliberately do NOT call ref.invalidateSelf() here. supabase/gotrue
    // re-emits an `initialSession` event to EVERY new subscriber, and
    // invalidating re-runs build() (which re-subscribes) — so invalidating on
    // each event creates an infinite resubscribe → initialSession → invalidate
    // loop that saturates the main thread and prevents the post-sign-in state
    // from ever driving a stable GoRouter redirect. Subscribing once and
    // pushing state is the idiomatic stream→Notifier bridge and avoids it.
    final sub = repo.onAuthStateChange.listen((_) {
      state = AsyncData(_userFromSession(supabase));
    });
    ref.onDispose(sub.cancel);

    return _userFromSession(supabase);
  }

  /// Builds the [AppUser] for the current session, or null when signed out.
  AppUser? _userFromSession(SupabaseClient supabase) {
    final session = supabase.auth.currentSession;
    if (session == null) return null;

    final claims = AppClaims.fromJwt(session.accessToken);

    // hasMfaVerified: the session has reached AAL2 (the user completed MFA this
    // session). For roles that don't require MFA this is irrelevant to routing.
    final aal = supabase.auth.mfa.getAuthenticatorAssuranceLevel();
    final hasMfaVerified =
        aal.currentLevel == AuthenticatorAssuranceLevels.aal2;

    return AppUser.fromSupabaseUser(
      session.user,
      claims,
      hasMfaVerified: hasMfaVerified,
    );
  }
}
