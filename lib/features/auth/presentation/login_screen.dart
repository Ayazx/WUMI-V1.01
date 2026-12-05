import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/motion/wumi_motion.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/providers/theme_mode_provider.dart';
import '../../../core/theme/app_color_tokens.dart';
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
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final l10n = AppLocalizations.of(context)!;
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    try {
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
            setState(
              () => _errorText = l10n.authLockedOut(
                _formatBackoff(res['locked_until']),
              ),
            );
          }
          return;
        }
      } catch (_) {
        // Advisory only — proceed to the real sign-in even if the counter errors.
      }

      if (!mounted) return;
      await ref
          .read(authActionsProvider.notifier)
          .signIn(email: email, password: password);

      if (!mounted) return;
      final state = ref.read(authActionsProvider);
      if (state.hasError) {
        // Generic, enumeration-safe — never reveal which field/credential failed.
        setState(() => _errorText = l10n.authInvalidCredentials);
      } else {
        TextInput.finishAutofillContext();
        _passwordCtrl.clear();
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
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
    final busy = ref.watch(authActionsProvider).isLoading || _submitting;
    final mode = ref.watch(themeModeProvider).value ?? ThemeMode.system;
    final variant = ref.watch(themeVariantProvider).value ?? ThemeVariant.wumiHealth;
    final stage = variant == ThemeVariant.wumiHealth
        ? Theme.of(context).scaffoldBackgroundColor
        : scheme.surface;

    return Scaffold(
      body: DecoratedBox(
        decoration: reduceMotion
            ? BoxDecoration(color: stage)
            : BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: [
                    colors.accentSoft.withValues(alpha: 0.45),
                    stage,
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
                  child: AutofillGroup(
                    onDisposeAction: AutofillContextAction.cancel,
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Theme.of(context).colorScheme.onSurface
                                      : scheme.surface,
                                  borderRadius: BorderRadius.circular(
                                    dimens.radiusMd,
                                  ),
                                ),
                                child: Padding(
                                  padding: EdgeInsetsDirectional.all(dimens.sm),
                                  child: GestureDetector(
                                    onLongPress: kDebugMode
                                        ? () =>
                                              context.push(RouteNames.debugMenu)
                                        : null,
                                    child: const ClipRect(
                                      child: Align(
                                        widthFactor: 0.74,
                                        heightFactor: 0.49,
                                        child: WumiLogo(height: 116),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              PopupMenuButton<ThemeMode>(
                                tooltip: l10n.appearanceTitle,
                                icon: const Icon(Icons.brightness_6_outlined),
                                initialValue: mode,
                                onSelected: (choice) => ref
                                    .read(themeModeProvider.notifier)
                                    .setMode(choice),
                                itemBuilder: (context) => [
                                  CheckedPopupMenuItem(
                                    value: ThemeMode.system,
                                    checked: mode == ThemeMode.system,
                                    child: Text(l10n.appearanceModeSystem),
                                  ),
                                  CheckedPopupMenuItem(
                                    value: ThemeMode.light,
                                    checked: mode == ThemeMode.light,
                                    child: Text(l10n.appearanceModeLight),
                                  ),
                                  CheckedPopupMenuItem(
                                    value: ThemeMode.dark,
                                    checked: mode == ThemeMode.dark,
                                    child: Text(l10n.appearanceModeDark),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          SizedBox(height: dimens.lg),
                          Semantics(
                            header: true,
                            child: Text(
                              l10n.authWelcomeBack,
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                          ),
                          SizedBox(height: dimens.lg),
                          TextFormField(
                            controller: _emailCtrl,
                            readOnly: busy,
                            autocorrect: false,
                            enableSuggestions: false,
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
                            readOnly: busy,
                            autocorrect: false,
                            enableSuggestions: false,
                            obscureText: _obscure,
                            autofillHints: const [AutofillHints.password],
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => busy ? null : _submit(),
                            decoration: InputDecoration(
                              labelText: l10n.authPasswordLabel,
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscure
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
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
      ),
    );
  }
}
