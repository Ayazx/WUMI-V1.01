import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../providers/phone_verify_provider.dart';
import 'widgets/auth_atoms.dart';
import 'widgets/otp_code_field.dart';

/// Phone add + verify (UI-SPEC 3.3 — Treatment A · Calm Clinical).
///
/// The AUTH-08 integration point (D-29 / D-51): a phone number is a VERIFIED
/// field — adding one requires OTP verification. Built COMPLETE, then gated:
///   * [kReleaseMode]: Send is DISABLED + an honest "coming soon" InfoBanner
///     (the SMS gateway is not provisioned, DF-13). This is a built-then-STOPPED
///     integration point, NOT a fake-success stub (ENGINEERING.md §2.1).
///   * kDebugMode: Send is ENABLED and uses Supabase fixed test-OTP numbers
///     (`[auth.sms.test_otp]`, D-56) — no real SMS, fully exercisable locally.
class PhoneAddScreen extends ConsumerStatefulWidget {
  const PhoneAddScreen({super.key});

  @override
  ConsumerState<PhoneAddScreen> createState() => _PhoneAddScreenState();
}

class _PhoneAddScreenState extends ConsumerState<PhoneAddScreen> {
  final _phoneCtrl = TextEditingController();
  final _otpController = OtpCodeController();
  String _code = '';
  String? _phoneError;
  String? _actionError;
  bool _busy = false;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _otpController.dispose();
    super.dispose();
  }

  /// Normalizes the local Pakistani format to E.164 for storage/API.
  ///   "0300-1234567" / "03001234567" → "+923001234567"
  /// Returns null if the digits don't form a valid 03XXXXXXXXX number.
  String? _normalize(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    // Local form: 11 digits starting with 0 (03XXXXXXXXX).
    if (digits.length == 11 && digits.startsWith('03')) {
      return '+92${digits.substring(1)}';
    }
    // Already +92 form pasted (12 digits after stripping the +, starts 923).
    if (digits.length == 12 && digits.startsWith('923')) {
      return '+$digits';
    }
    return null;
  }

  Future<void> _send() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _phoneError = null;
      _actionError = null;
    });
    final normalized = _normalize(_phoneCtrl.text);
    if (normalized == null) {
      setState(() => _phoneError = l10n.phoneAddInvalidNumber);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(phoneVerifyProvider.notifier).sendCode(normalized);
    } catch (_) {
      if (mounted) setState(() => _actionError = l10n.phoneAddSendError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final l10n = AppLocalizations.of(context)!;
    final normalized = _normalize(_phoneCtrl.text);
    if (normalized == null || _code.length != 6) return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await ref
          .read(phoneVerifyProvider.notifier)
          .verifyCode(normalized, _code);
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = l10n.phoneAddVerifyError);
        _otpController.clear();
        _code = '';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final step = ref.watch(phoneVerifyProvider);

    // The production gate: in release the Send action is disabled (no gateway).
    final sendEnabled = !kReleaseMode && !_busy;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.phoneAddTitle)),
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
                    l10n.phoneAddTitle,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  SizedBox(height: dimens.sm),
                  Text(
                    l10n.phoneAddHelper,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  SizedBox(height: dimens.lg),

                  // ── Production gate: honest "coming soon" notice ──────────
                  if (kReleaseMode) ...[
                    AuthInfoRegion(
                      message: l10n.phoneAddComingSoon,
                      icon: Symbols.sms,
                    ),
                    SizedBox(height: dimens.lg),
                  ],

                  // ── kDebugMode: test-OTP notice ──────────────────────────
                  if (!kReleaseMode) ...[
                    _DevModeCard(message: l10n.phoneAddDevModeNotice),
                    SizedBox(height: dimens.lg),
                  ],

                  // Phone field (display 03XX-XXXXXXX, stored normalized).
                  TextField(
                    controller: _phoneCtrl,
                    enabled: !_busy && step != PhoneVerifyStep.verified,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
                      LengthLimitingTextInputFormatter(12),
                    ],
                    decoration: InputDecoration(
                      labelText: l10n.phoneAddFieldLabel,
                      hintText: '03XX-XXXXXXX',
                      prefixIcon: const Icon(Symbols.phone_iphone),
                      prefixText: '+92  ',
                      errorText: _phoneError,
                    ),
                  ),
                  SizedBox(height: dimens.lg),

                  ElevatedButton(
                    onPressed: sendEnabled &&
                            step != PhoneVerifyStep.verified
                        ? _send
                        : null,
                    child: _busy && step == PhoneVerifyStep.enterPhone
                        ? const AuthButtonSpinner()
                        : Text(l10n.phoneAddSendCta),
                  ),

                  // ── Code entry appears after a successful send (dev) ──────
                  if (step == PhoneVerifyStep.enterCode) ...[
                    SizedBox(height: dimens.lg),
                    OtpCodeField(
                      label: l10n.phoneAddVerifyCta,
                      enabled: !_busy,
                      controller: _otpController,
                      onChanged: (v) => setState(() => _code = v),
                      onCompleted: (_) => _verify(),
                    ),
                    SizedBox(height: dimens.lg),
                    ElevatedButton(
                      onPressed:
                          !_busy && _code.length == 6 ? _verify : null,
                      child: _busy
                          ? const AuthButtonSpinner()
                          : Text(l10n.phoneAddVerifyCta),
                    ),
                  ],

                  // ── Verified confirmation ────────────────────────────────
                  if (step == PhoneVerifyStep.verified) ...[
                    SizedBox(height: dimens.lg),
                    AuthInfoRegion(
                      message: l10n.phoneAddVerifiedNotice,
                      success: true,
                    ),
                  ],

                  if (_actionError != null) ...[
                    SizedBox(height: dimens.md),
                    AuthErrorRegion(message: _actionError!),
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

/// A kDebugMode-only card explaining the test-OTP path. Tree-shaken from release
/// builds (only rendered behind `!kReleaseMode`).
class _DevModeCard extends StatelessWidget {
  const _DevModeCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.bug_report, size: 20, color: colors.primary),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontFamily: 'monospace',
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
