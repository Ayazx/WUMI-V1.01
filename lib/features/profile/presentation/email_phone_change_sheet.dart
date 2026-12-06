import '../data/profile_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/presentation/widgets/auth_atoms.dart';
import '../../auth/presentation/widgets/otp_code_field.dart';
import '../providers/profile_provider.dart';

/// Which identity field the change sheet edits.
enum IdentityChangeKind { email, phone }

/// The **email / phone change sheet** (UI-SPEC §7 — Treatment **A · Calm
/// Clinical**, the legible floor for anything the user types into).
///
/// The OTP-verified tier of the tiered profile edit (D3-13): entering a new
/// [IdentityChangeKind.email] or [IdentityChangeKind.phone] triggers a GoTrue
/// `updateUser` verification (verify old + new), then the reused [OtpCodeField]
/// confirms the code. A wrong code shows the SPECIFIC mismatch copy ("That code
/// didn't match. Check the code we sent to {target} and try again.").
///
/// PHONE is production-gated (DF-13, matching the built-then-stopped PhoneVerify
/// integration point): in release there is no SMS gateway, so Send is disabled +
/// an honest "coming soon" notice shows. EMAIL genuinely works (Resend on cloud /
/// local GoTrue on the emulator). On a verified change the hub reloads.
class EmailPhoneChangeSheet extends ConsumerStatefulWidget {
  const EmailPhoneChangeSheet._({required this.kind, this.currentValue});

  final IdentityChangeKind kind;

  /// The current value shown as context ("Current: a•••@example.com").
  final String? currentValue;

  /// Opens the change sheet for [kind]. Returns true if a change was verified.
  static Future<bool?> show(
    BuildContext context, {
    required IdentityChangeKind kind,
    String? currentValue,
  }) {
    final dimens = context.wumiDimens;
    return showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(dimens.radiusXl)),
      ),
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: EmailPhoneChangeSheet._(kind: kind, currentValue: currentValue),
      ),
    );
  }

  @override
  ConsumerState<EmailPhoneChangeSheet> createState() =>
      _EmailPhoneChangeSheetState();
}

enum _Step { enter, verify, done }

class _EmailPhoneChangeSheetState extends ConsumerState<EmailPhoneChangeSheet> {
  final _valueCtrl = TextEditingController();
  final _otpController = OtpCodeController();
  _Step _step = _Step.enter;
  String _code = '';
  String? _fieldError;
  String? _actionError;
  bool _busy = false;

  bool get _isEmail => widget.kind == IdentityChangeKind.email;

  /// The value we send to GoTrue (email as typed; phone normalized to E.164).
  String? _submittedValue;

  @override
  void dispose() {
    _valueCtrl.dispose();
    _otpController.dispose();
    super.dispose();
  }

  /// Normalizes a Pakistani local number to E.164 (+92…) — mirrors PhoneAddScreen.
  String? _normalizePhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11 && digits.startsWith('03')) {
      return '+92${digits.substring(1)}';
    }
    if (digits.length == 12 && digits.startsWith('923')) return '+$digits';
    return null;
  }

  Future<void> _send() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _fieldError = null;
      _actionError = null;
    });

    final repo = ref.read(profileRepositoryProvider);
    if (_isEmail) {
      final err = validateEmailFormat(
        _valueCtrl.text,
        requiredMessage: l10n.profileEditEmailRequired,
        invalidMessage: l10n.profileEditEmailInvalid,
      );
      if (err != null) {
        setState(() => _fieldError = err);
        return;
      }
      final email = _valueCtrl.text.trim();
      setState(() => _busy = true);
      try {
        await repo.startEmailChange(
          email: email,
          errorMessage: l10n.profileEditChangeSendError,
        );
        setState(() {
          _submittedValue = email;
          _step = _Step.verify;
        });
      } catch (_) {
        if (mounted) {
          setState(() => _actionError = l10n.profileEditChangeSendError);
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } else {
      final normalized = _normalizePhone(_valueCtrl.text);
      if (normalized == null) {
        setState(() => _fieldError = l10n.profileEditPhoneInvalid);
        return;
      }
      setState(() => _busy = true);
      try {
        await repo.startPhoneChange(
          phone: normalized,
          errorMessage: l10n.profileEditChangeSendError,
        );
        setState(() {
          _submittedValue = normalized;
          _step = _Step.verify;
        });
      } catch (_) {
        if (mounted) {
          setState(() => _actionError = l10n.profileEditChangeSendError);
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _checkConfirmedEmail() async {
    final target = _submittedValue;
    if (target == null || _busy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _busy = true);
    try {
      if (await ref.read(profileRepositoryProvider).hasConfirmedEmail(target)) {
        if (!mounted) return;
        await ref.read(profileProvider.notifier).refresh();
        if (mounted) setState(() => _step = _Step.done);
      } else if (mounted) {
        setState(() => _actionError = l10n.profileEditBothInboxes);
      }
    } catch (_) {
      if (mounted) setState(() => _actionError = l10n.profileEditChangeSendError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final l10n = AppLocalizations.of(context)!;
    final target = _submittedValue;
    if (target == null || _code.length != 6) return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    final repo = ref.read(profileRepositoryProvider);
    try {
      if (_isEmail) {
        await repo.confirmEmailChange(
          email: target,
          code: _code,
          errorMessage: l10n.profileEditOtpMismatch(target),
        );
      } else {
        await repo.confirmPhoneChange(
          phone: target,
          code: _code,
          errorMessage: l10n.profileEditOtpMismatch(target),
        );
      }
      if (_isEmail && !await repo.hasConfirmedEmail(target)) {
        if (!mounted) return;
        setState(() {
          _actionError = l10n.profileEditBothInboxes;
          _code = '';
        });
        _otpController.clear();
        return;
      }
      // Reload the hub/edit form so the new value is reflected.
      await ref.read(profileProvider.notifier).refresh();
      if (mounted) setState(() => _step = _Step.done);
    } catch (_) {
      if (mounted) {
        setState(() {
          // The SPECIFIC mismatch copy (UI-SPEC §7 Copywriting Contract).
          _actionError = l10n.profileEditOtpMismatch(target);
          _code = '';
        });
        _otpController.clear();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);

    // Phone change has no SMS gateway in release (DF-13): Send disabled + notice.
    final phoneGated = !_isEmail && !ProfileRepository.phoneChangesAvailable;
    final sendEnabled = !_busy && !phoneGated;

    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isEmail ? l10n.profileEditChangeEmailTitle : l10n.profileEditChangePhoneTitle,
              style: theme.textTheme.titleLarge,
            ),
            SizedBox(height: dimens.sm),
            if (widget.currentValue != null && widget.currentValue!.isNotEmpty)
              Text(
                l10n.profileEditChangeCurrent(widget.currentValue!),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: context.wumiColors.textSecondary),
              ),
            SizedBox(height: dimens.lg),

            // Phone production gate (DF-13) — honest "coming soon".
            if (phoneGated) ...[
              AuthInfoRegion(message: l10n.profileEditPhoneComingSoon, icon: Symbols.sms),
              SizedBox(height: dimens.lg),
            ],

            if (_step == _Step.enter || _step == _Step.verify)
              TextField(
                controller: _valueCtrl,
                enabled: !_busy && _step == _Step.enter,
                keyboardType:
                    _isEmail ? TextInputType.emailAddress : TextInputType.phone,
                inputFormatters: _isEmail
                    ? null
                    : [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
                        LengthLimitingTextInputFormatter(12),
                      ],
                decoration: InputDecoration(
                  labelText: _isEmail
                      ? l10n.profileEditNewEmailLabel
                      : l10n.profileEditNewPhoneLabel,
                  hintText: _isEmail ? null : '03XX-XXXXXXX',
                  prefixIcon: Icon(_isEmail ? Symbols.mail : Symbols.phone_iphone),
                  prefixText: _isEmail ? null : '+92  ',
                  errorText: _fieldError,
                  errorMaxLines: 3,
                ),
              ),

            if (_step == _Step.enter) ...[
              SizedBox(height: dimens.lg),
              ElevatedButton(
                onPressed: sendEnabled ? _send : null,
                child: _busy
                    ? const AuthButtonSpinner()
                    : Text(l10n.profileEditSendCode),
              ),
            ],

            // Verify step — the reused 6-cell OTP entry (Treatment A).
            if (_step == _Step.verify) ...[
              SizedBox(height: dimens.lg),
              Text(
                l10n.profileEditEnterCode(_submittedValue ?? ''),
                style: theme.textTheme.bodyMedium,
              ),
              SizedBox(height: dimens.md),
              if (_isEmail) ...[
                Text(l10n.profileEditBothInboxes),
                TextButton(
                  onPressed: _busy ? null : _checkConfirmedEmail,
                  child: Text(l10n.profileEditCheckEmail),
                ),
              ],
              OtpCodeField(
                label: l10n.profileEditCodeFieldLabel,
                enabled: !_busy,
                controller: _otpController,
                onChanged: (v) => setState(() => _code = v),
                onCompleted: (_) => _verify(),
              ),
              SizedBox(height: dimens.lg),
              ElevatedButton(
                onPressed: !_busy && _code.length == 6 ? _verify : null,
                child: _busy
                    ? const AuthButtonSpinner()
                    : Text(l10n.profileEditVerify),
              ),
            ],

            // Verified confirmation.
            if (_step == _Step.done) ...[
              AuthInfoRegion(
                message: _isEmail
                    ? l10n.profileEditEmailChanged
                    : l10n.profileEditPhoneChanged,
                success: true,
              ),
              SizedBox(height: dimens.lg),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.commonDone),
              ),
            ],

            if (_actionError != null) ...[
              SizedBox(height: dimens.md),
              AuthErrorRegion(message: _actionError!),
            ],
          ],
        ),
      ),
    );
  }
}
