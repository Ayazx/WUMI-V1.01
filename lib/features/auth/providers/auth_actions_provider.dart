import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../admin/presentation/widgets/step_up_dialog.dart'
    show recentStepUpProvider;
import '../data/auth_repository.dart';
import 'auth_state_provider.dart';

part 'auth_actions_provider.g.dart';

/// Exposes the auth ACTIONS (sign in / sign up / sign out / forgot password) as
/// an [AsyncValue]-typed command surface for the UI.
///
/// State semantics: `AsyncData(null)` = idle/success, `AsyncLoading` = in
/// flight, `AsyncError` = the last action failed (the UI maps the error to a
/// generic, enumeration-safe message — D-45). Each method delegates to
/// [AuthRepository]; [authStateProvider] reacts to the underlying Supabase auth
/// events on its own.
@riverpod
class AuthActions extends _$AuthActions {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  /// Email/password sign-in.
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => _repo.signIn(email: email, password: password),
    );
    // DF-25: this provider is auto-dispose. A caller that reads it WITHOUT
    // watching (e.g. forgot-password, which drives its own `_busy`) lets Riverpod
    // dispose it during the await — and writing `state` on a disposed Ref THROWS
    // ("Cannot use the Ref … after it has been disposed"). That exception
    // propagated out of the unguarded `await` in the caller and skipped the
    // spinner reset → the stuck "Send reset link" spinner. Riverpod's own
    // guidance is to check `ref.mounted` after an async gap; we guard EVERY
    // post-await state write here so no auth action can ever throw it again.
    if (ref.mounted) state = result;
  }

  /// Registers a new account (enumeration-safe; PDPB consent handled in the
  /// repository). Returns the [SignUpOutcome] on success so the UI can tailor
  /// the post-signup copy, while the action state still reflects loading/error.
  Future<SignUpOutcome?> signUp({
    required String email,
    required String password,
    required String requestedRole,
    String? registrationCode,
    String? roleRequestReason,
    List<String>? requestedSpecialties,
  }) async {
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => _repo.signUp(
        email: email,
        password: password,
        requestedRole: requestedRole,
        registrationCode: registrationCode,
        roleRequestReason: roleRequestReason,
        requestedSpecialties: requestedSpecialties,
      ),
    );
    // DF-25: guard the post-await state write (see signIn). The outcome is still
    // returned for the caller even if the provider was disposed mid-flight.
    if (ref.mounted) state = result.whenData((_) {});
    return result.value;
  }

  /// Sends a password-reset email (always succeeds from the caller's view —
  /// enumeration-safe).
  Future<void> forgotPassword(String email) async {
    state = const AsyncLoading();
    final result =
        await AsyncValue.guard(() => _repo.resetPasswordForEmail(email));
    // DF-25 (the reported case): the forgot-password screen reads this provider
    // without watching it, so it can dispose during the GoTrue call. Guard the
    // state write so this method returns normally and the caller's `setState`
    // (spinner reset → generic confirmation) always runs.
    if (ref.mounted) state = result;
  }

  /// Logs out (D-40 ordering in the repository) and refreshes auth state.
  Future<void> signOut() async {
    state = const AsyncLoading();
    final result = await AsyncValue.guard(_repo.signOut);
    // DF-25: guard the post-await state write + the ref use (see signIn).
    if (!ref.mounted) return;
    state = result;
    if (!result.hasError) {
      // Clear per-session step-up elevation and force auth-state recompute.
      ref.invalidate(recentStepUpProvider);
      ref.invalidate(authStateProvider);
    }
  }
}
