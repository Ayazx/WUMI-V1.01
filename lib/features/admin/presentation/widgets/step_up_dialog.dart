import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/auth/supabase_provider.dart';
import '../../../../core/auth/account_scope.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';

part 'step_up_dialog.g.dart';

/// Tracks the last successful step-up (re-auth) time so the gate doesn't re-prompt
/// within the ~5-minute recent-auth window (D-39). Kept alive so it survives a
/// screen rebuild; a hot-restart / app relaunch clears it (re-auth required).
///
/// NOTE: Phase 1 (Plan 01-06) implements the PASSWORD step-up only. Biometric
/// step-up (local_auth) + the full step-up-gate test suite are Plan 01-09's
/// (step_up_gate_test.dart is the 4 currently-skipped tests). This provider is the
/// seam 01-09 extends.
@Riverpod(keepAlive: true)
class RecentStepUp extends _$RecentStepUp {
  static const Duration window = Duration(minutes: 5);

  @override
  DateTime? build() {
    ref.watch(localAccountIdProvider);
    _generation++;
    return null;
  }

  int _generation = 0;

  /// Capture the actor before requesting password verification. A late response
  /// from an old session cannot start the timer for the active account.
  bool Function() verificationReceipt() {
    final generation = _generation;
    final actor = ref.read(localAccountIdProvider);
    return () {
      if (!ref.mounted || actor == null || actor != ref.read(localAccountIdProvider)) return false;
      if (generation != _generation) return false;
      state = DateTime.now();
      return true;
    };
  }

  /// Whether a step-up happened within [window] and is still valid.
  bool get isFresh => isWithinWindow(state, DateTime.now());

  /// Pure freshness predicate (no clock dependency, so it is deterministically
  /// unit-testable): a step-up recorded at [last] is still valid at [now] iff it
  /// happened strictly within [window]. A null [last] (never verified, or a fresh
  /// process after an app restart — the state is in-memory only) is never fresh,
  /// which is why closing/reopening the app forces a re-auth on the next
  /// privileged action (D-39).
  static bool isWithinWindow(DateTime? last, DateTime now) {
    if (last == null) return false;
    return now.difference(last) < window;
  }
}

/// Result of [showStepUpDialog].
enum StepUpResult { verified, cancelled }

/// Shows the re-auth / step-up prompt (UI-SPEC 2.1 — Treatment A, modal). The
/// entry controls stay flat-legible (floor rule). Phase 1 uses the PASSWORD path
/// (biometric is 01-09): a short reason line + a single password field +
/// "Confirm". Verifies the password SERVER-SIDE via `api_verify_password`
/// (pgcrypto bcrypt check on auth.uid()) WITHOUT a new sign-in — re-signing-in
/// would mint a fresh aal1 session and, for an MFA-enrolled user, downgrade the
/// live aal2 session, bouncing them through the login MFA challenge and dropping
/// the in-flight action. The RPC touches no session, so the gate resolves in place.
///
/// Returns [StepUpResult.verified] when re-auth succeeds (and records it in
/// [recentStepUpProvider] so the ~5-min window applies), else cancelled.
Future<StepUpResult> showStepUpDialog(
  BuildContext context,
  WidgetRef ref, {
  required String reason,
}) async {
  final result = await showDialog<StepUpResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _StepUpDialog(reason: reason),
  );
  return result ?? StepUpResult.cancelled;
}

class _StepUpDialog extends ConsumerStatefulWidget {
  const _StepUpDialog({required this.reason});

  final String reason;

  @override
  ConsumerState<_StepUpDialog> createState() => _StepUpDialogState();
}

class _StepUpDialogState extends ConsumerState<_StepUpDialog> {
  final _passwordCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _obscure = true;
  bool _busy = false;
  String? _errorText;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final l10n = AppLocalizations.of(context)!;
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });

    final supabase = ref.read(supabaseClientProvider);
    if (supabase.auth.currentUser == null) {
      setState(() {
        _busy = false;
        _errorText = l10n.stepUpFailed;
      });
      return;
    }

    final verified = ref.read(recentStepUpProvider.notifier).verificationReceipt();
    try {
      // Re-prove the password SERVER-SIDE (pgcrypto bcrypt check via auth.uid())
      // WITHOUT a new sign-in. Re-signing-in would mint a fresh aal1 session and,
      // for an MFA-enrolled user, downgrade the live aal2 session → the router
      // bounces to the login MFA challenge and the in-flight action is lost.
      // api_verify_password touches no session, so the gate resolves in place.
      final ok = await supabase.rpc(
        'api_verify_password',
        params: {'p_password': _passwordCtrl.text},
      );
      if (!mounted) return;
      if (ok == true && verified()) {
        Navigator.of(context).pop(StepUpResult.verified);
      } else if (mounted) {
        setState(() {
          _busy = false;
          _errorText = l10n.stepUpFailed;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _errorText = l10n.stepUpFailed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return AlertDialog(
      title: Text(l10n.stepUpTitle),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.reason,
                style: Theme.of(context).textTheme.bodyMedium),
            SizedBox(height: dimens.md),
            TextFormField(
              controller: _passwordCtrl,
              obscureText: _obscure,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _busy ? null : _confirm(),
              decoration: InputDecoration(
                labelText: l10n.authPasswordLabel,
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
              validator: (v) =>
                  (v == null || v.isEmpty) ? l10n.authPasswordRequired : null,
            ),
            if (_errorText != null) ...[
              SizedBox(height: dimens.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline,
                      size: 18, color: context.wumiColors.labCritical),
                  SizedBox(width: dimens.xs),
                  Expanded(
                    child: Text(
                      _errorText!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: context.wumiColors.labCritical,
                          ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy
              ? null
              : () => Navigator.of(context).pop(StepUpResult.cancelled),
          child: Text(l10n.stepUpCancel),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _confirm,
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(96, 48),
          ),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : Text(l10n.stepUpConfirm),
        ),
      ],
    );
  }
}
