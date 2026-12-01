import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/motion/wumi_motion.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../providers/auth_actions_provider.dart';
import 'widgets/auth_atoms.dart';
import 'widgets/auth_email_hash.dart';

/// Sign-in screen (UI-SPEC 1.2 — Treatment A · Calm Clinical).
///
/// Logo → email → password (show/hide) → 52 dp "Sign in" → "Forgot password?" →
/// "New here? Create an account". On success the GoRouter redirect (app_router.dart)
/// routes the user to their role shell (D-37 — the claim gates pixels);
/// this screen does not navigate on success itself.
///
/// SECURITY (D-45): every failure shows the SAME generic message
/// ("Invalid email or password.") — never which field was wrong, never whether
/// the account exists. A lockout shows the backoff duration only.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;
  String? _errorText;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _errorText = null);
    if (!_formKey.currentState!.validate()) return;

    final l10n = AppLocalizations.of(context)!;
    final email = _emailCtrl.text.trim();
    final supabase = ref.read(supabaseClientProvider);

    // record_login_attempt is ADVISORY (D-44); GoTrue native rate limits are the
    // actual hard gate. We call it to surface a friendly cooldown, but never let
    // an advisory failure block a real sign-in attempt.
    try {
      final res = await supabase.rpc(
        'api_record_login_attempt',
        params: {'p_email_hash': sha256EmailHash(email), 'p_ip': null},
      );
      if (res is Map && res['allowed'] == false) {
        if (mounted) {
          setState(() => _errorText =
              l10n.authLockedOut(_formatBackoff(res['locked_until'])));
        }
        return;
      }
    } catch (_) {
      // Advisory only — proceed to the real sign-in even if the counter errors.
    }

    await ref.read(authActionsProvider.notifier).signIn(
          email: email,
          password: _passwordCtrl.text,
        );

    if (!mounted) return;
    final state = ref.read(authActionsProvider);
    if (state.hasError) {
      // Generic, enumeration-safe — never reveal which field/credential failed.
      setState(() => _errorText = l10n.authInvalidCredentials);
    }
    // On success: do nothing — the GoRouter redirect moves to the role shell.
  }

  String _formatBackoff(Object? lockedUntil) {
    if (lockedUntil is! String) return '';
    final until = DateTime.tryParse(lockedUntil);
    if (until == null) return '';
    final remaining = until.difference(DateTime.now());
    if (remaining.inMinutes >= 1) return '${remaining.inMinutes} min';
    return '${remaining.inSeconds.clamp(0, 60)}s';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final busy = ref.watch(authActionsProvider).isLoading;

    return Scaffold(
      body: DecoratedBox(
        decoration: reduceMotion
            ? BoxDecoration(color: scheme.surface)
            : BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: [
                    colors.accentSoft.withValues(alpha: 0.45),
                    scheme.surface,
                    scheme.primaryContainer.withValues(alpha: 0.18),
                  ],
                  stops: const [0.0, 0.48, 1.0],
                ),
              ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsetsDirectional.all(dimens.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: WumiAnimatedEntrance(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: double.infinity,
                          padding: EdgeInsetsDirectional.symmetric(
                            horizontal: dimens.md,
                            vertical: dimens.md,
                          ),
                          decoration: BoxDecoration(
                            gradient: reduceMotion
                                ? null
                                : LinearGradient(
                                    begin: AlignmentDirectional.topStart,
                                    end: AlignmentDirectional.bottomEnd,
                                    colors: [
                                      colors.accentSoft.withValues(alpha: 0.72),
                                      scheme.primaryContainer
                                          .withValues(alpha: 0.32),
                                    ],
                                  ),
                            color: reduceMotion ? colors.accentSoft : null,
                            borderRadius:
                                BorderRadius.circular(dimens.radiusLg),
                            border: Border.all(color: colors.border),
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            // DF-22: a kDebugMode-only long-press on the brand mark
                            // opens the /debug jump-to-screen backdoor (ENGINEERING.md §9).
                            // Wrapped in if(kDebugMode) so release builds tree-shake
                            // the gesture (the route itself is also kDebugMode-gated).
                            child: GestureDetector(
                              onLongPress: kDebugMode
                                  ? () => context.push(RouteNames.debugMenu)
                                  : null,
                              child: const WumiLogo(height: 60),
                            ),
                          ),
                        ),
                        SizedBox(height: dimens.lg),
                        Text(
                          l10n.authWelcomeBack,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        SizedBox(height: dimens.lg),
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l10n.authEmailLabel,
                        prefixIcon: const Icon(Icons.mail_outline),
                      ),
                      validator: (v) => validateEmailFormat(
                        v,
                        requiredMessage: l10n.authEmailRequired,
                        invalidMessage: l10n.authEmailInvalid,
                      ),
                    ),
                    SizedBox(height: dimens.md),
                    TextFormField(
                      controller: _passwordCtrl,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => busy ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: l10n.authPasswordLabel,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                          tooltip: _obscure
                              ? l10n.authShowPassword
                              : l10n.authHidePassword,
                          onPressed: () =>
                              setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v == null || v.isEmpty)
                          ? l10n.authPasswordRequired
                          : null,
                    ),
                    if (_errorText != null) ...[
                      SizedBox(height: dimens.md),
                      AuthErrorRegion(message: _errorText!),
                    ],
                    SizedBox(height: dimens.lg),
                    ElevatedButton(
                      onPressed: busy ? null : _submit,
                      child: busy
                          ? const AuthButtonSpinner()
                          : Text(l10n.authSignIn),
                    ),
                    SizedBox(height: dimens.sm),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: busy
                            ? null
                            : () => context.go(RouteNames.forgotPassword),
                        child: Text(l10n.authForgotPassword),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: busy
                            ? null
                            : () => context.go(RouteNames.register),
                        child: Text(l10n.authNewHereCreateAccount),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    ),
    );
  }
}
