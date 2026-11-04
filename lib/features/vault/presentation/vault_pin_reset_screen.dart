import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/presentation/widgets/auth_atoms.dart';
import '../../auth/presentation/widgets/otp_code_field.dart';
import '../data/vault_repository.dart';
import '../providers/vault_provider.dart';

/// The **Vault PIN reset** screen (DF-33 / DF-49, UI-SPEC §9) — Treatment
/// **A · Calm Clinical**.
///
/// DF-49 (Option A, founder 2026-07-06): a forgot-PIN reset now proves ownership
/// with the **account password** (server-verified bcrypt vs `auth.users`, the
/// `api_verify_password` pattern) rather than the old recovery-OTP session.
/// Confirming the password + a new 6-digit PIN calls `api_set_vault_pin(newPin,
/// accountPassword: pw)`; the server checks the password before overwriting the
/// hash — a stronger, single-round-trip, server-verifiable proof (no recovery
/// session to mint + sign back out, no email-link dependency).
///
/// Flow:
///   1. Enter the account password + a new 6-digit PIN.
///   2. `setPin(newPin, accountPassword: pw)` — the server verifies the password
///      and only then replaces the PIN hash (`pin_change_requires_proof` on a
///      wrong/absent password). The old PIN stops working immediately.
///
/// NOTE: the Vault PIN itself is verified/stored ONLY server-side (bcrypt); this
/// screen never compares a PIN (T-03-40), and the account password is submitted
/// straight to the server RPC (never stored or logged).
class VaultPinResetScreen extends ConsumerStatefulWidget {
  const VaultPinResetScreen({super.key});

  @override
  ConsumerState<VaultPinResetScreen> createState() =>
      _VaultPinResetScreenState();
}

class _VaultPinResetScreenState extends ConsumerState<VaultPinResetScreen> {
  static const int _pinLength = 6;

  final _pinCtrl = OtpCodeController();
  final _passwordCtrl = TextEditingController();

  String _pin = '';
  bool _obscure = true;
  bool _busy = false;
  String? _errorText;

  @override
  void dispose() {
    _pinCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final password = _passwordCtrl.text;
    if (password.isEmpty || _pin.length != _pinLength) return;

    setState(() {
      _busy = true;
      _errorText = null;
    });

    try {
      // The server verifies the account password before replacing the PIN hash
      // (DF-49 (2)): a wrong/absent password RAISEs pin_change_requires_proof.
      await ref.read(vaultProvider.notifier).setPin(
            _pin,
            accountPassword: password,
            errorMessage: l10n.vaultUnlockError,
            offlineMessage: l10n.vaultOffline,
            needsProofMessage: l10n.vaultResetPinWrongPassword,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.vaultSetPinSuccess)),
      );
      Navigator.of(context).pop(true);
    } on VaultException catch (e) {
      if (!mounted) return;
      setState(() {
        // A failed proof surfaces the password-specific copy (needsProof), any
        // other failure the generic message.
        _errorText = e.needsProof ? l10n.vaultResetPinWrongPassword : e.message;
        _busy = false;
      });
      _passwordCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final canSubmit = !_busy &&
        _passwordCtrl.text.isNotEmpty &&
        _pin.length == _pinLength;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.vaultResetPinTitle)),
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
                  Text(
                    l10n.vaultResetPinTitle,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  SizedBox(height: dimens.sm),
                  Text(
                    l10n.vaultResetPinBodyPassword,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                  ),
                  SizedBox(height: dimens.xl),
                  Text(
                    l10n.vaultResetPinPasswordLabel,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  SizedBox(height: dimens.sm),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscure,
                    enabled: !_busy,
                    autofillHints: const [AutofillHints.password],
                    onChanged: (_) => setState(() => _errorText = null),
                    decoration: InputDecoration(
                      labelText: l10n.vaultResetPinPasswordLabel,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscure ? Icons.visibility : Icons.visibility_off,
                        ),
                        tooltip: l10n.vaultResetPinPasswordLabel,
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  SizedBox(height: dimens.lg),
                  Text(
                    l10n.vaultResetPinNewLabel,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  SizedBox(height: dimens.sm),
                  OtpCodeField(
                    label: l10n.vaultResetPinNewLabel,
                    controller: _pinCtrl,
                    enabled: !_busy,
                    onChanged: (v) => setState(() {
                      _pin = v;
                      _errorText = null;
                    }),
                  ),
                  if (_errorText != null) ...[
                    SizedBox(height: dimens.md),
                    AuthErrorRegion(message: _errorText!),
                  ],
                  SizedBox(height: dimens.xl),
                  SizedBox(
                    height: 52, // locked 52dp primary CTA
                    child: FilledButton(
                      onPressed: canSubmit ? _submit : null,
                      child: _busy
                          ? const AuthButtonSpinner()
                          : Text(l10n.vaultResetPinCta),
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
