import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../providers/auth_actions_provider.dart';
import '../providers/auth_state_provider.dart';
import '../providers/mfa_provider.dart';
import 'widgets/auth_atoms.dart';
import 'widgets/otp_code_field.dart';

/// MFA login challenge (UI-SPEC 3.2 — Treatment A · Calm Clinical).
///
/// Appears after a password sign-in when the session is still aal1 but a
/// verified TOTP factor is enrolled (the router redirect lands the user here,
/// D-50). A single 6-digit field → `challengeAndVerify` → on success the session
/// is aal2 and the user is sent to their role shell.
class MfaChallengeScreen extends ConsumerStatefulWidget {
  const MfaChallengeScreen({super.key});

  @override
  ConsumerState<MfaChallengeScreen> createState() => _MfaChallengeScreenState();
}

class _MfaChallengeScreenState extends ConsumerState<MfaChallengeScreen> {
  final _otpController = OtpCodeController();
  String _code = '';

  @override
  void dispose() {
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final l10n = AppLocalizations.of(context)!;
    if (_code.length != 6) return;
    final ok = await ref
        .read(mfaChallengeProvider.notifier)
        .challenge(_code, challengeError: l10n.mfaChallengeError);
    if (!mounted) return;
    if (ok) {
      // Session is now aal2; route to the user's shell. The redirect would also
      // permit it now, but navigating explicitly avoids a flash of the gate.
      final role = ref.read(authStateProvider).value?.role;
      context.go(role == null ? RouteNames.login : roleHomePath(role));
    } else {
      _otpController.clear();
      setState(() => _code = '');
    }
  }

  void _onRecoveryTap() {
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.mfaChallengeRecoverySoon)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final challengeAsync = ref.watch(mfaChallengeProvider);
    final challenge = challengeAsync.value;
    // Loading the factor list, or a verify call in flight.
    final busy = challengeAsync.isLoading || (challenge?.verifying ?? false);
    final errorText = challenge?.error;
    final hasFactor = challenge?.factorId != null;
    final canVerify = !busy && hasFactor && _code.length == 6;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.mfaChallengeTitle)),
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
                    l10n.mfaChallengeTitle,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  SizedBox(height: dimens.sm),
                  Text(
                    l10n.mfaChallengeBody,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  SizedBox(height: dimens.lg),
                  OtpCodeField(
                    label: l10n.mfaChallengeBody,
                    enabled: !busy && hasFactor,
                    controller: _otpController,
                    onChanged: (v) => setState(() => _code = v),
                    onCompleted: (_) => _verify(),
                  ),
                  if (errorText != null) ...[
                    SizedBox(height: dimens.md),
                    AuthErrorRegion(message: errorText),
                  ],
                  if (challengeAsync.hasValue && !hasFactor) ...[
                    SizedBox(height: dimens.md),
                    AuthInfoRegion(message: l10n.mfaChallengeNoFactor),
                  ],
                  SizedBox(height: dimens.lg),
                  ElevatedButton(
                    onPressed: canVerify ? _verify : null,
                    child: busy
                        ? const AuthButtonSpinner()
                        : Text(l10n.authVerify),
                  ),
                  SizedBox(height: dimens.sm),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: busy ? null : _onRecoveryTap,
                      child: Text(l10n.mfaChallengeRecoveryLink),
                    ),
                  ),
                  // DF-32 sweep (dead-end navigation): the challenge screen also
                  // needs an exit. Sign out → /login (mfa-challenge is NOT an auth
                  // path, so case (b) of _redirect routes to login). Prevents a
                  // 0/locked-out staff user being stranded with no way back.
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: busy
                          ? null
                          : () =>
                              ref.read(authActionsProvider.notifier).signOut(),
                      child: Text(l10n.authBackToSignIn),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
