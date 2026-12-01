import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';
import '../domain/password_policy.dart';
import 'widgets/auth_atoms.dart';
import 'widgets/otp_code_field.dart';
import 'widgets/password_requirements_checklist.dart';
import 'widgets/password_strength_indicator.dart';

/// Reset-password screen (UI-SPEC 1.7 — Treatment A · Calm Clinical).
///
/// DF-35: completes a password reset entirely IN-APP, with NO email link
/// followed (the GoTrue link points at site_url = http://localhost:3000, which
/// is unreachable on a device). The forgot-password funnel sends a 6-digit
/// recovery code (templates/recovery.html); here the user enters that code +
/// a new password and taps "Update password". On submit:
///   1. verifyRecoveryOtp(email, code) — mints the recovery session (a wrong /
///      expired code surfaces "incorrect or expired" and the user stays here);
///   2. updateUser(password) — applies the new password;
///   3. signOut() — drops the short-lived recovery session so the user logs in
///      fresh; then route to /login.
/// The router (app_router _redirect) carves out /reset-password so the recovery
/// session minted in step 1 does NOT bounce the user off this screen before
/// step 2 runs (the recovery session maps to a non-null AppUser).
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.email});

  /// The destination email the forgot-password screen passes (?email=…). Masked
  /// for display in the enumeration-safe body. May be null when opened directly
  /// from the debug menu.
  final String? email;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  static const int _codeLength = 6;
  static const int _resendSeconds = 60;

  final _formKey = GlobalKey<FormState>();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _otpCtrl = OtpCodeController();
  String _code = '';
  bool _obscure = true;
  bool _busy = false;
  String? _errorText;

  Timer? _resendTimer;
  int _resendRemaining = _resendSeconds;

  @override
  void initState() {
    super.initState();
    _startResendCountdown();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendRemaining = _resendSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_resendRemaining <= 1) {
        t.cancel();
        if (mounted) setState(() => _resendRemaining = 0);
      } else {
        if (mounted) setState(() => _resendRemaining--);
      }
    });
  }

  Future<void> _submit() async {
    setState(() => _errorText = null);
    if (!_formKey.currentState!.validate()) return;
    // The button already gates this, but guard anyway — no point hitting GoTrue
    // with a partial code.
    if (_code.length != _codeLength) return;
    setState(() => _busy = true);

    final l10n = AppLocalizations.of(context)!;
    final supabase = ref.read(supabaseClientProvider);
    final repo = ref.read(authRepositoryProvider);
    final email = widget.email;
    if (email == null) {
      setState(() {
        _errorText = l10n.adminGenericError;
        _busy = false;
      });
      return;
    }

    // Step 1 — verify the recovery OTP (mints the recovery session). A failure
    // HERE is a wrong/expired code: there is no valid recovery session, so do NOT
    // proceed to updateUser. Keep this catch DISTINCT from the updateUser catch so
    // the two failures never share an error message.
    try {
      await repo.verifyRecoveryOtp(email: email, token: _code);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorText = l10n.authOtpExpiredOrWrong;
        _busy = false;
      });
      return;
    }

    // Step 2 — apply the new password against the just-minted recovery session.
    try {
      await supabase.auth.updateUser(
        UserAttributes(password: _passwordCtrl.text),
      );
      // Step 3 — sign out the recovery session so the user logs in fresh with the
      // new password (repo.signOut honors the D-40 purge ordering; the device has
      // no PHI mid-reset, but use the repo path for consistency).
      await repo.signOut();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.authPasswordUpdated)),
      );
      context.go(RouteNames.login);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorText = l10n.adminGenericError;
        _busy = false;
      });
      // The recovery OTP already succeeded, so a recovery session may still be
      // live after a failed updateUser. Sign it out so no stale aal1 recovery
      // session lingers on the device (best-effort).
      if (supabase.auth.currentSession != null) {
        try {
          await supabase.auth.signOut();
        } catch (_) {
          // Swallow — the screen already shows the generic error.
        }
      }
    }
  }

  Future<void> _resend() async {
    final email = widget.email;
    if (email == null || _resendRemaining > 0) return;
    // Re-send the recovery code. The repo swallows existence errors so the
    // response is enumeration-safe regardless of whether the account exists.
    await ref.read(authRepositoryProvider).resetPasswordForEmail(email);
    _startResendCountdown();
  }

  Future<void> _backToSignIn() async {
    // A recovery session can exist only after a successful verifyRecoveryOtp that
    // then failed / was abandoned. Sign it out on the way out so the user never
    // leaves an aal1 recovery session behind.
    final supabase = ref.read(supabaseClientProvider);
    if (supabase.auth.currentSession != null) {
      try {
        await ref.read(authRepositoryProvider).signOut();
      } catch (_) {
        // Swallow — navigating away regardless.
      }
    }
    if (!mounted) return;
    context.go(RouteNames.login);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final maskedEmail = widget.email != null ? maskEmail(widget.email!) : '';
    final canSubmit = !_busy && _code.length == _codeLength;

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
                      l10n.authSetNewPasswordTitle,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    SizedBox(height: dimens.sm),
                    Text(
                      // DF-35: enumeration-safe ("If an account exists for …").
                      l10n.authResetCodeSentBody(maskedEmail),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    SizedBox(height: dimens.lg),
                    // 6-digit recovery code — above the password fields.
                    OtpCodeField(
                      label: l10n.authVerificationCodeLabel,
                      controller: _otpCtrl,
                      enabled: !_busy,
                      onChanged: (c) => setState(() {
                        _code = c;
                        _errorText = null;
                      }),
                    ),
                    SizedBox(height: dimens.lg),
                    TextFormField(
                      controller: _passwordCtrl,
                      obscureText: _obscure,
                      enabled: !_busy,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: l10n.authNewPasswordLabel,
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
                      validator: (v) => _validatePassword(l10n, v),
                    ),
                    PasswordStrengthIndicator(password: _passwordCtrl.text),
                    // DF-30: live requirements checklist — the authoritative gate
                    // that mirrors the GoTrue server policy (client == server).
                    PasswordRequirementsChecklist(password: _passwordCtrl.text),
                    SizedBox(height: dimens.md),
                    TextFormField(
                      controller: _confirmCtrl,
                      obscureText: _obscure,
                      enabled: !_busy,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) =>
                          canSubmit ? _submit() : null,
                      decoration: InputDecoration(
                        labelText: l10n.authConfirmPasswordLabel,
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
                      validator: (v) => v != _passwordCtrl.text
                          ? l10n.authConfirmPasswordMismatch
                          : null,
                    ),
                    if (_errorText != null) ...[
                      SizedBox(height: dimens.md),
                      AuthErrorRegion(message: _errorText!),
                    ],
                    SizedBox(height: dimens.lg),
                    ElevatedButton(
                      onPressed: canSubmit ? _submit : null,
                      child: _busy
                          ? const AuthButtonSpinner()
                          : Text(l10n.authUpdatePassword),
                    ),
                    SizedBox(height: dimens.sm),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: _resendRemaining == 0 ? _resend : null,
                        child: Text(
                          _resendRemaining == 0
                              ? l10n.authResendCode
                              : l10n.authResendIn(_resendRemaining),
                        ),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: _busy ? null : _backToSignIn,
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

  String? _validatePassword(AppLocalizations l10n, String? v) {
    final value = v ?? '';
    if (value.isEmpty) return l10n.authPasswordRequired;
    // DF-30: gate on the ONE canonical policy (min 8 + lower + upper + digit +
    // symbol) that mirrors the GoTrue server EXACTLY — same gate as the sign-up
    // screen (they share the policy). The live checklist shows the unmet rule.
    if (!PasswordPolicy.isSatisfied(value)) return l10n.authPwReqNotMet;
    return null;
  }
}
