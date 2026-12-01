import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../providers/auth_actions_provider.dart';
import 'widgets/auth_atoms.dart';
import 'widgets/auth_email_hash.dart';

/// Forgot-password screen (UI-SPEC 1.6 — Treatment A · Calm Clinical).
///
/// Email → "Send reset link". On submit: call public.api_record_reset_attempt
/// (the D-45 throttle) with the client-computed SHA-256 email hash. If
/// rate-limited, show the wait duration ONLY. If allowed, call
/// resetPasswordForEmail. ALWAYS show the same generic confirmation regardless
/// of outcome — never reveal whether the account exists (enumeration-safe, D-45,
/// T-01-29).
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  bool _busy = false;
  int? _rateLimitSeconds;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _rateLimitSeconds = null;
    });

    final email = _emailCtrl.text.trim();
    final supabase = ref.read(supabaseClientProvider);

    var allowed = true;
    try {
      final res = await supabase.rpc(
        'api_record_reset_attempt',
        params: {'p_email_hash': sha256EmailHash(email), 'p_ip': null},
      );
      if (res is Map && res['allowed'] == false) {
        allowed = false;
      }
    } catch (_) {
      // If the throttle RPC errors, fall through to the reset (fail-open on the
      // advisory check — GoTrue's own per-IP limit is the hard gate).
    }

    if (allowed) {
      // Always generic — the repository swallows existence errors (M-4 / D-45).
      await ref.read(authActionsProvider.notifier).forgotPassword(email);
    }

    if (!mounted) return;
    // DF-35: on the allowed branch, move the user INTO the in-app reset funnel —
    // /reset-password carries the email so the OTP + new-password screen can mint
    // the recovery session and call updateUser(password). This is UNCONDITIONAL on
    // account existence (enumeration-safe, M-4/D-45): a non-existent email simply
    // never receives a code, and any code entered later fails identically as
    // invalid/expired on the same screen. The dead "check your email" confirmation
    // is gone — the device never follows the (unreachable) GoTrue email link.
    if (allowed) {
      context.go(
        '${RouteNames.resetPassword}?email=${Uri.encodeComponent(email)}',
      );
      return;
    }
    setState(() {
      _busy = false;
      _rateLimitSeconds = 60; // D-45: 60s between resets — duration only
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.authResetPassword)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.all(dimens.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: WumiLogo(height: 56),
                    ),
                    SizedBox(height: dimens.lg),
                    Text(
                      l10n.authResetTitle,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    SizedBox(height: dimens.sm),
                    Text(
                      l10n.authResetBody,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    SizedBox(height: dimens.lg),
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _busy ? null : _submit(),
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
                    if (_rateLimitSeconds != null) ...[
                      SizedBox(height: dimens.md),
                      AuthInfoRegion(
                        message: l10n.authResetRateLimited(_rateLimitSeconds!),
                        icon: Icons.schedule,
                      ),
                    ],
                    SizedBox(height: dimens.lg),
                    ElevatedButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const AuthButtonSpinner()
                          : Text(l10n.authSendResetCode),
                    ),
                    SizedBox(height: dimens.sm),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed:
                            _busy ? null : () => context.go(RouteNames.login),
                        child: Text(l10n.authBackToSignIn),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
