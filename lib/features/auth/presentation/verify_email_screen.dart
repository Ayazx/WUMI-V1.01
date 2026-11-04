import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';
import 'widgets/auth_atoms.dart';
import 'widgets/otp_code_field.dart';

/// Verify-email screen (UI-SPEC 1.4 — Treatment A · Calm Clinical).
///
/// Title + masked destination email → 6-segment code entry (flat, calm-clinical
/// legible per the floor rule) → "Verify" → "Resend code" with a 60 s cooldown.
/// In kDebugMode a "Dev OTP" card surfaces the test code (D-56c) so the tester
/// need not read config.toml.
///
/// On success: D-34 routing is handled by the GoRouter redirect once the
/// session's claims update (patient/code/invite → role shell; no-code staff →
/// /awaiting-approval). This screen verifies the OTP and lets the redirect move
/// the user; it does not hardcode a destination.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key, this.email, this.debugOtp});

  /// The destination email (masked for display). May be null when the screen is
  /// opened directly from the debug menu.
  final String? email;

  /// kDebugMode-only: a known test OTP to surface (D-56). Never set in release.
  final String? debugOtp;

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  static const int _codeLength = 6;
  static const int _resendSeconds = 60;

  /// The SHARED code entry (`OtpCodeField`), same as every other OTP surface.
  ///
  /// This screen used to hand-roll six `TextEditingController`s + six
  /// `FocusNode`s — the input model the DF-21/D2-24 rewrite replaced everywhere
  /// else with a single hidden controller. It was the one OTP surface that
  /// rewrite missed, and it still reproduced the exact failure the rewrite
  /// removed: backspace on an already-empty cell fires no `onChanged`, so focus
  /// never retreated. It also rendered visibly differently (the app's
  /// `InputDecorationTheme` is `filled: true` + `OutlineInputBorder`, so its
  /// cells were filled boxes while every other screen showed the shared field's
  /// bottom-bordered cells), and it carried its own 288dp-minimum Row.
  final OtpCodeController _otpController = OtpCodeController();
  String _code = '';

  Timer? _resendTimer;
  int _resendRemaining = _resendSeconds;
  bool _verifying = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _startResendCountdown();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _otpController.dispose();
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

  Future<void> _verify() async {
    if (_verifying) return;
    final l10n = AppLocalizations.of(context)!;
    final email = widget.email;
    if (email == null || _code.length != _codeLength) return;

    setState(() {
      _verifying = true;
      _errorText = null;
    });

    try {
      await ref
          .read(authRepositoryProvider)
          .verifyEmailOtp(email: email, token: _code);
      // DC-5 (D-35): a new signup's FIRST session exists only now (email
      // confirmation is on, so no session existed at register-time when consent
      // was captured). Record the PDPB consent for every signup path here —
      // best-effort (the repo swallows write hiccups; retried on next login).
      await ref.read(authRepositoryProvider).recordPdpbConsentForCurrentUser();
      // Success: the auth-state stream updates and the GoRouter redirect routes
      // by activation policy (D-34). No explicit navigation here.
    } catch (_) {
      if (mounted) {
        setState(() => _errorText = l10n.authOtpExpiredOrWrong);
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _resend() async {
    final email = widget.email;
    if (email == null || _resendRemaining > 0) return;
    // Re-trigger the email OTP (signInWithOtp re-sends a code for email).
    final supabase = ref.read(supabaseClientProvider);
    try {
      await supabase.auth.signInWithOtp(email: email);
    } catch (_) {
      // Enumeration-safe: swallow; the cooldown restarts regardless.
    }
    _startResendCountdown();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final maskedEmail = widget.email != null ? maskEmail(widget.email!) : '';
    final canVerify = !_verifying && _code.length == _codeLength;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.authVerifyEmail)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.all(dimens.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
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
                    l10n.authCheckEmailTitle,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  SizedBox(height: dimens.sm),
                  Text(
                    l10n.authCheckEmailBody(maskedEmail),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  SizedBox(height: dimens.lg),
                  // The 6 cells are one labeled field for a11y (UI-SPEC 1.4) —
                  // `OtpCodeField` supplies that `Semantics` wrapper itself, so
                  // there is no outer one here. `onCompleted` restores the
                  // auto-submit-on-last-digit the other OTP screens have: the
                  // hand-rolled guard this replaces was `!_code.contains('')`,
                  // which is ALWAYS false (every string contains the empty
                  // string at index 0), so typed codes never auto-submitted
                  // while pasted ones did.
                  OtpCodeField(
                    label: l10n.authVerificationCodeLabel,
                    length: _codeLength,
                    enabled: !_verifying,
                    controller: _otpController,
                    onChanged: (v) => setState(() {
                      _code = v;
                      _errorText = null;
                    }),
                    onCompleted: (_) => _verify(),
                  ),
                  if (_errorText != null) ...[
                    SizedBox(height: dimens.md),
                    AuthErrorRegion(message: _errorText!),
                  ],
                  SizedBox(height: dimens.lg),
                  ElevatedButton(
                    onPressed: canVerify ? _verify : null,
                    child: _verifying
                        ? const AuthButtonSpinner()
                        : Text(l10n.authVerify),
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
                  // DF-32 sweep (dead-end navigation): let the user back out of
                  // verification to the sign-in screen. No session exists yet
                  // (email confirmation is ON ⇒ signUp mints none), so this is a
                  // plain nav to /login (both are auth paths; the redirect allows
                  // it) rather than a sign-out.
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => context.go(RouteNames.login),
                      child: Text(l10n.authBackToSignIn),
                    ),
                  ),
                  if (kDebugMode && widget.debugOtp != null) ...[
                    SizedBox(height: dimens.lg),
                    _DevOtpCard(otp: widget.debugOtp!),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// kDebugMode-only card surfacing the test OTP (D-56c). Never compiled into the
/// release UX flow because [VerifyEmailScreen.debugOtp] is only set behind the
/// kDebugMode-gated debug menu.
class _DevOtpCard extends StatelessWidget {
  const _DevOtpCard({required this.otp});

  final String otp;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Card(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Row(
          children: [
            Icon(Icons.bug_report_outlined, size: 20, color: colors.primary),
            SizedBox(width: dimens.sm),
            Text(
              l10n.authDevOtp(otp),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
            ),
          ],
        ),
      ),
    );
  }
}
