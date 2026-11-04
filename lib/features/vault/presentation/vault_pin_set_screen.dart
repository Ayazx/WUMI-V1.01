import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/presentation/widgets/otp_code_field.dart';
import '../data/vault_repository.dart';
import '../providers/vault_provider.dart';

/// The mandatory 6-digit **Vault PIN set** screen (DF-33, UI-SPEC §9) —
/// Treatment **A · Calm Clinical** (flat, solid surface, legible code entry).
///
/// Two `otp_code_field`-style 6-cell steps (enter → confirm) with clear
/// mismatch/strength copy, calling `api_set_vault_pin` (bcrypt, server-side —
/// the PIN is NEVER stored/compared client-side, T-03-40). On success the client
/// "PIN set?" hint is written (by the repository) and the screen pops `true` so
/// the unlock gate can advance the ladder.
///
/// Reached from the unlock gate (when no PIN is set yet — the D3-10 mandatory
/// fallback) and from the debug jump-menu.
class VaultPinSetScreen extends ConsumerStatefulWidget {
  const VaultPinSetScreen({super.key});

  @override
  ConsumerState<VaultPinSetScreen> createState() => _VaultPinSetScreenState();
}

class _VaultPinSetScreenState extends ConsumerState<VaultPinSetScreen> {
  static const int _pinLength = 6;

  final _enterCtrl = OtpCodeController();
  final _confirmCtrl = OtpCodeController();

  String _enter = '';
  String _confirm = '';
  bool _busy = false;
  bool _enableBiometric = false;
  String? _errorText;

  @override
  void dispose() {
    _enterCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  /// A trivial PIN (all-same digit, or a strict ascending/descending run like
  /// 123456 / 654321) is refused with a strength hint — a lightweight client
  /// nudge (the server accepts any 6 digits; this only steers the user).
  bool _isTrivial(String pin) {
    if (pin.length != _pinLength) return false;
    final allSame = pin.split('').toSet().length == 1;
    var ascending = true;
    var descending = true;
    for (var i = 1; i < pin.length; i++) {
      final prev = pin.codeUnitAt(i - 1);
      final cur = pin.codeUnitAt(i);
      if (cur != prev + 1) ascending = false;
      if (cur != prev - 1) descending = false;
    }
    return allSame || ascending || descending;
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    if (_enter.length != _pinLength || _confirm.length != _pinLength) return;
    if (_enter != _confirm) {
      setState(() => _errorText = l10n.vaultSetPinMismatch);
      _confirmCtrl.clear();
      return;
    }
    if (_isTrivial(_enter)) {
      setState(() => _errorText = l10n.vaultSetPinTooSimple);
      return;
    }

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      await ref.read(vaultProvider.notifier).setPin(
            _enter,
            enableBiometric: _enableBiometric,
            errorMessage: l10n.vaultUnlockError,
            offlineMessage: l10n.vaultOffline,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.vaultSetPinSuccess)),
      );
      Navigator.of(context).pop(true);
    } on VaultException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = e.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final showConfirm = _enter.length == _pinLength;
    final canSubmit =
        !_busy && _enter.length == _pinLength && _confirm.length == _pinLength;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.vaultSetPinTitle)),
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
                    l10n.vaultSetPinTitle,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  SizedBox(height: dimens.sm),
                  Text(
                    l10n.vaultSetPinBody,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                  ),
                  SizedBox(height: dimens.xl),
                  Text(
                    l10n.vaultSetPinEnterLabel,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  SizedBox(height: dimens.sm),
                  OtpCodeField(
                    label: l10n.vaultSetPinEnterLabel,
                    controller: _enterCtrl,
                    enabled: !_busy,
                    onChanged: (v) => setState(() {
                      _enter = v;
                      _errorText = null;
                    }),
                  ),
                  if (showConfirm) ...[
                    SizedBox(height: dimens.lg),
                    Text(
                      l10n.vaultSetPinConfirmPrompt,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    SizedBox(height: dimens.sm),
                    OtpCodeField(
                      label: l10n.vaultSetPinConfirmLabel,
                      controller: _confirmCtrl,
                      enabled: !_busy,
                      onChanged: (v) => setState(() {
                        _confirm = v;
                        _errorText = null;
                      }),
                    ),
                  ],
                  if (_errorText != null) ...[
                    SizedBox(height: dimens.md),
                    Semantics(
                      liveRegion: true,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.error_outline,
                              size: 18, color: colors.labCritical),
                          SizedBox(width: dimens.xs),
                          Expanded(
                            child: Text(
                              _errorText!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.labCritical),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (showConfirm) ...[
                    SizedBox(height: dimens.md),
                    // Opt-in to store the PIN in the device keystore for
                    // biometric unlock (DF-49 Option A — the server still
                    // verifies the released PIN on every unlock).
                    CheckboxListTile(
                      value: _enableBiometric,
                      onChanged: _busy
                          ? null
                          : (v) =>
                              setState(() => _enableBiometric = v ?? false),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        l10n.vaultEnableBiometricLabel,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                  SizedBox(height: dimens.xl),
                  SizedBox(
                    height: 52, // locked 52dp primary CTA
                    child: FilledButton(
                      onPressed: canSubmit ? _submit : null,
                      child: _busy
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2.5),
                            )
                          : Text(l10n.vaultSetPinCta),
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
