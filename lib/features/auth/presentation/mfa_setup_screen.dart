import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../providers/auth_actions_provider.dart';
import '../providers/auth_state_provider.dart';
import '../providers/mfa_provider.dart';
import 'widgets/auth_atoms.dart';
import 'widgets/otp_code_field.dart';

/// TOTP enrollment (UI-SPEC 3.1 — Treatment A · Calm Clinical).
///
/// Option A · stepped (founder-approved 2026-06-22): a 3-step flow.
///   STEP 1 — a LARGER QR (`QrImageView` fed the otpauth:// URI from
///     [MfaRepository.buildOtpAuthUri] — NEVER an `Image.memory` from the
///     enroll() Data-URI), an "Open in authenticator app" deep link
///     (`url_launcher`, same-device case), and a copyable setup key.
///   STEP 2 — 6-digit code entry → verify enrollment (challenge→verify).
///   STEP 3 — "You're protected" success.
///
/// SECURITY (T-01-38): the TOTP secret / otpauth URI are NEVER logged.
class MfaSetupScreen extends ConsumerWidget {
  const MfaSetupScreen({super.key});

  /// A fallback email for the debug-menu direct jump (no signed-in session). The
  /// otpauth label is cosmetic; a real enrollment always carries the user email.
  static const String _debugFallbackEmail = 'dev@wumihealth.dev';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final user = ref.watch(authStateProvider).value;
    final email = user?.email ?? _debugFallbackEmail;

    final setup = ref.watch(
      mfaSetupProvider(email: email, enrollError: l10n.mfaSetupEnrollError),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.mfaSetupTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.all(context.wumiDimens.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: setup.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, __) => _EnrollError(
                  email: email,
                  enrollError: l10n.mfaSetupEnrollError,
                ),
                data: (state) => _MfaSetupBody(
                  state: state,
                  email: email,
                  role: user?.role,
                  requiresMfa: user?.requiresMfa ?? false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders the stepped body for the loaded [MfaSetupState].
class _MfaSetupBody extends ConsumerWidget {
  const _MfaSetupBody({
    required this.state,
    required this.email,
    required this.role,
    required this.requiresMfa,
  });

  final MfaSetupState state;
  final String email;
  final String? role;
  final bool requiresMfa;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    switch (state.step) {
      case MfaSetupStep.intro:
      case MfaSetupStep.scan:
        return _ScanStep(
          state: state,
          email: email,
          requiresMfa: requiresMfa,
        );
      case MfaSetupStep.verify:
        return _VerifyStep(email: email);
      case MfaSetupStep.done:
        return _SuccessStep(role: role);
    }
  }
}

/// 3-segment step indicator (step [active] of 3 is highlighted).
class _StepIndicator extends StatelessWidget {
  const _StepIndicator({required this.active});

  /// 1-based active step.
  final int active;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Semantics(
      label: AppLocalizations.of(context)!.mfaSetupStepLabel(active, 3),
      child: Row(
        children: List.generate(3, (i) {
          final filled = i < active;
          return Expanded(
            child: Container(
              height: 4,
              margin: EdgeInsetsDirectional.only(
                end: i < 2 ? dimens.sm : 0,
              ),
              decoration: BoxDecoration(
                color: filled ? colors.primary : colors.border,
                borderRadius: BorderRadius.circular(dimens.radiusSm),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Step 1 — QR + deep link + copyable setup key + Continue.
class _ScanStep extends ConsumerWidget {
  const _ScanStep({
    required this.state,
    required this.email,
    required this.requiresMfa,
  });

  final MfaSetupState state;
  final String email;
  final bool requiresMfa;

  Future<void> _openInApp(BuildContext context, String otpUri) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    bool ok = false;
    try {
      ok = await launchUrl(
        Uri.parse(otpUri),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      ok = false;
    }
    if (!ok) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.mfaSetupNoAuthenticatorApp)),
      );
    }
  }

  Future<void> _copyKey(BuildContext context, String secret) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: secret));
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.mfaSetupKeyCopied)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final otpUri = state.otpUri ?? '';
    final secret = state.secret ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _StepIndicator(active: 1),
        SizedBox(height: dimens.lg),
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: WumiLogo(height: 56),
        ),
        SizedBox(height: dimens.lg),
        Text(
          l10n.mfaSetupTitle,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          l10n.mfaSetupScanBody,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (requiresMfa) ...[
          SizedBox(height: dimens.sm),
          Text(
            l10n.mfaSetupStaffNote,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.primary,
                ),
          ),
        ],
        SizedBox(height: dimens.lg),
        // The QR — rendered from the otpauth:// URI string (NOT base64 image).
        Center(
          child: Container(
            padding: EdgeInsetsDirectional.all(dimens.md),
            decoration: BoxDecoration(
              // Flat white card — the QR must sit on white for scanner contrast
              // (AA). Not a hero surface (floor rule: a functional image).
              color: Colors.white,
              borderRadius: BorderRadius.circular(dimens.radiusLg),
              border: Border.all(color: colors.border),
            ),
            child: otpUri.isEmpty
                ? const SizedBox(width: 220, height: 220)
                : QrImageView(
                    data: otpUri,
                    size: 220,
                    backgroundColor: Colors.white,
                    semanticsLabel: l10n.mfaSetupSecretLabel,
                  ),
          ),
        ),
        SizedBox(height: dimens.md),
        // Same-device path: open the authenticator app directly.
        OutlinedButton.icon(
          onPressed:
              otpUri.isEmpty ? null : () => _openInApp(context, otpUri),
          icon: const Icon(Symbols.open_in_new, size: 20),
          label: Text(l10n.mfaSetupOpenInApp),
        ),
        SizedBox(height: dimens.lg),
        // Always-works path: the copyable setup key.
        Text(
          l10n.mfaSetupSecretLabel,
          style: Theme.of(context).textTheme.labelLarge,
        ),
        SizedBox(height: dimens.xs),
        Container(
          padding: EdgeInsetsDirectional.only(
            start: dimens.md,
            end: dimens.xs,
            top: dimens.xs,
            bottom: dimens.xs,
          ),
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: BorderRadius.circular(dimens.radiusMd),
          ),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  secret,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                        letterSpacing: 1.5,
                      ),
                ),
              ),
              IconButton(
                tooltip: l10n.mfaSetupCopyKey,
                icon: const Icon(Symbols.content_copy, size: 20),
                onPressed:
                    secret.isEmpty ? null : () => _copyKey(context, secret),
              ),
            ],
          ),
        ),
        SizedBox(height: dimens.lg),
        ElevatedButton(
          onPressed: () => ref
              .read(
                mfaSetupProvider(
                  email: email,
                  enrollError: l10n.mfaSetupEnrollError,
                ).notifier,
              )
              .advanceToVerify(),
          child: Text(l10n.mfaSetupContinue),
        ),
        SizedBox(height: dimens.sm),
        // DF-32: an escape valve out of mandatory MFA enrollment. Signing out
        // clears the aal1 session, so the router redirect lands on /login (mfa-setup
        // is NOT an auth path — case (b) of _redirect). Keeps MFA mandatory while
        // removing the dead-end (founder UAT #7). HARD RULE: same exit on the verify
        // step + the MFA login challenge.
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => ref.read(authActionsProvider.notifier).signOut(),
            child: Text(l10n.authBackToSignIn),
          ),
        ),
      ],
    );
  }
}

/// Step 2 — 6-digit code entry → verify enrollment.
class _VerifyStep extends ConsumerStatefulWidget {
  const _VerifyStep({required this.email});

  final String email;

  @override
  ConsumerState<_VerifyStep> createState() => _VerifyStepState();
}

class _VerifyStepState extends ConsumerState<_VerifyStep> {
  final _otpController = OtpCodeController();
  String _code = '';

  @override
  void dispose() {
    _otpController.dispose();
    super.dispose();
  }

  MfaSetupProvider get _provider => mfaSetupProvider(
        email: widget.email,
        enrollError: AppLocalizations.of(context)!.mfaSetupEnrollError,
      );

  Future<void> _verify() async {
    final l10n = AppLocalizations.of(context)!;
    if (_code.length != 6) return;
    await ref
        .read(_provider.notifier)
        .verify(_code, verifyError: l10n.mfaSetupVerifyError);
    // On an inline verify error, clear the field so the user can retry.
    if (!mounted) return;
    final state = ref.read(_provider).value;
    if (state?.verifyError != null) {
      _otpController.clear();
      setState(() => _code = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final state = ref.watch(_provider).value;
    final busy = state?.verifying ?? false;
    final errorText = state?.verifyError;
    final canVerify = !busy && _code.length == 6;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _StepIndicator(active: 2),
        SizedBox(height: dimens.lg),
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: WumiLogo(height: 56),
        ),
        SizedBox(height: dimens.lg),
        Text(
          l10n.mfaSetupTitle,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          l10n.mfaSetupEnterCodeLabel,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        SizedBox(height: dimens.lg),
        OtpCodeField(
          label: l10n.mfaSetupEnterCodeLabel,
          enabled: !busy,
          controller: _otpController,
          onChanged: (v) => setState(() => _code = v),
          onCompleted: (_) => _verify(),
        ),
        if (errorText != null) ...[
          SizedBox(height: dimens.md),
          AuthErrorRegion(message: errorText),
        ],
        SizedBox(height: dimens.lg),
        ElevatedButton(
          onPressed: canVerify ? _verify : null,
          child: busy
              ? const AuthButtonSpinner()
              : Text(l10n.mfaSetupVerifyCta),
        ),
        SizedBox(height: dimens.sm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed:
                busy ? null : () => ref.read(_provider.notifier).backToScan(),
            child: Text(l10n.mfaSetupBack),
          ),
        ),
        // DF-32: same escape valve as the scan step — sign out → /login (removes
        // the mandatory-MFA dead-end without weakening the requirement).
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: busy
                ? null
                : () => ref.read(authActionsProvider.notifier).signOut(),
            child: Text(l10n.authBackToSignIn),
          ),
        ),
      ],
    );
  }
}

/// Step 3 — success.
class _SuccessStep extends StatelessWidget {
  const _SuccessStep({required this.role});

  final String? role;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _StepIndicator(active: 3),
        SizedBox(height: dimens.xl),
        Icon(Symbols.check_circle, size: 72, color: colors.consentGranted),
        SizedBox(height: dimens.lg),
        Text(
          l10n.mfaSetupSuccessTitle,
          style: Theme.of(context).textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        SizedBox(height: dimens.sm),
        Text(
          l10n.mfaSetupSuccessBody,
          style: Theme.of(context).textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
        SizedBox(height: dimens.xl),
        ElevatedButton(
          onPressed: () {
            // The session is now aal2 with a verified factor; send the user to
            // their role shell (the redirect will also allow it now). For an
            // unknown/absent role (debug jump) fall back to login.
            final target = role == null
                ? RouteNames.login
                : roleHomePath(role!);
            context.go(target);
          },
          child: Text(l10n.mfaSetupDone),
        ),
      ],
    );
  }
}

/// Enroll-failure state with a retry that re-invalidates the setup provider.
class _EnrollError extends ConsumerWidget {
  const _EnrollError({required this.email, required this.enrollError});

  final String email;
  final String enrollError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AuthErrorRegion(message: enrollError),
        SizedBox(height: dimens.lg),
        ElevatedButton(
          onPressed: () => ref.invalidate(
            mfaSetupProvider(email: email, enrollError: enrollError),
          ),
          child: Text(l10n.mfaSetupContinue),
        ),
      ],
    );
  }
}
