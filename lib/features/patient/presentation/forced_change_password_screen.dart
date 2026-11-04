import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/domain/password_policy.dart';
import '../../auth/presentation/widgets/auth_atoms.dart';
import '../../auth/presentation/widgets/password_requirements_checklist.dart';
import '../../auth/presentation/widgets/password_strength_indicator.dart';

/// A4a — the forced Change-Password screen (02-UI-SPEC §A4a, D2-05, T-02-53).
///
/// Reached when a provider-created record's temp password is used to sign in for the first
/// time (Phase-4 ENC-01 integration point — the provider-side record CREATION is out of this
/// plan's scope, H4; a debug-menu / test harness account stands in for it locally). There is
/// NO skip and NO way to navigate away: the caller MUST supply [inescapable] as `true` (the
/// default) for the real forced-change use — a [PopScope] intercepts the platform system-back
/// gesture and the CTA stays disabled until the new password satisfies [PasswordPolicy] AND
/// the confirm field matches. Reuses the Phase-1 password-rules components
/// ([PasswordStrengthIndicator] / [PasswordRequirementsChecklist] / [PasswordPolicy]) rather
/// than re-deriving the rules.
class ForcedChangePasswordScreen extends ConsumerStatefulWidget {
  const ForcedChangePasswordScreen({super.key, this.inescapable = true});

  /// When `true` (the real forced-change case), the system-back gesture is intercepted (no
  /// navigation away) and no AppBar back button is shown. Debug-menu preview opens with the
  /// SAME default — the forced-change contract is inescapable by design (T-02-53), so this
  /// flag exists only to keep the widget testable in isolation, never to offer a real skip.
  final bool inescapable;

  @override
  ConsumerState<ForcedChangePasswordScreen> createState() =>
      _ForcedChangePasswordScreenState();
}

class _ForcedChangePasswordScreenState
    extends ConsumerState<ForcedChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _errorText;
  bool _tempPasswordExpired = false;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_busy &&
      PasswordPolicy.isSatisfied(_passwordCtrl.text) &&
      _confirmCtrl.text == _passwordCtrl.text;

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (!_canSubmit) return;

    setState(() {
      _busy = true;
      _errorText = null;
      _tempPasswordExpired = false;
    });

    final supabase = ref.read(supabaseClientProvider);
    try {
      await supabase.auth.updateUser(
        UserAttributes(password: _passwordCtrl.text),
      );
      if (!mounted) return;
      // Success → identity completion (§A1) if anything is missing, per the A4a contract.
      // The identity-capture screen itself decides what (if anything) is still missing.
      context.go('/patient/identity-capture');
    } on AuthException catch (e) {
      if (!mounted) return;
      final expired = e.message.toLowerCase().contains('expired') ||
          e.message.toLowerCase().contains('invalid');
      setState(() {
        _busy = false;
        _tempPasswordExpired = expired;
        _errorText = expired ? l10n.claimA4aExpiredError : l10n.claimGenericError;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorText = l10n.claimGenericError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    final body = SafeArea(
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
                  Text(
                    l10n.claimA4aTitle,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  SizedBox(height: dimens.sm),
                  Text(
                    l10n.claimA4aBody,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  SizedBox(height: dimens.lg),
                  TextFormField(
                    key: const Key('forcedChangePassword_newPassword'),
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
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                    validator: (v) {
                      final value = v ?? '';
                      if (value.isEmpty) return l10n.authPasswordRequired;
                      if (!PasswordPolicy.isSatisfied(value)) {
                        return l10n.authPwReqNotMet;
                      }
                      return null;
                    },
                  ),
                  PasswordStrengthIndicator(password: _passwordCtrl.text),
                  PasswordRequirementsChecklist(password: _passwordCtrl.text),
                  SizedBox(height: dimens.md),
                  TextFormField(
                    key: const Key('forcedChangePassword_confirmPassword'),
                    controller: _confirmCtrl,
                    obscureText: _obscure,
                    enabled: !_busy,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                    onFieldSubmitted: (_) => _canSubmit ? _submit() : null,
                    decoration: InputDecoration(
                      labelText: l10n.authConfirmPasswordLabel,
                      prefixIcon: const Icon(Icons.lock_outline),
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
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      key: const Key('forcedChangePassword_submit'),
                      onPressed: _canSubmit ? _submit : null,
                      child: _busy
                          ? const AuthButtonSpinner()
                          : Text(l10n.claimA4aCta),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    // T-02-53 — no skip, no platform-back escape. PopScope intercepts the system-back gesture
    // (Android hardware/gesture back) so the ONLY way forward is completing the form; a route
    // guard (app_router.dart, when this screen is reached from the forced-change auth state)
    // additionally keeps GoRouter itself from navigating away.
    return PopScope(
      canPop: !widget.inescapable,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.claimA4aTitle),
          automaticallyImplyLeading: !widget.inescapable,
        ),
        body: Semantics(
          liveRegion: _tempPasswordExpired,
          child: body,
        ),
      ),
    );
  }
}
