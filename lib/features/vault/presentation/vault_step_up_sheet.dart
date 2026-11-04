import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_color_tokens.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../data/vault_repository.dart' show VaultException;
import '../providers/vault_provider.dart';

/// The INLINE Vault step-up sheet (D3-07 resolve-in-place) — a compact Glass-Sky
/// bottom sheet shown when a patient taps a masked "Protected record" row in the
/// timeline. It runs the SAME unlock ladder as the full [VaultUnlockGate]
/// (biometric → 6-digit PIN, server-verified `api_vault_unlock`, DF-49) but,
/// instead of navigating to the separate `/vault` space + management list, it
/// mints the grant and pops with `true` so the caller can resolve the tapped row
/// to its real content ON THE SPOT (founder, 2026-07-09). Being a modal sheet it
/// is inherently dismissible (drag / scrim / the close button) — no "stuck" gate.
///
/// A masked row implies NO live grant (the server unmasks once a grant is held),
/// and a vaulted row implies a PIN was already set (you set one to vault) — so the
/// set-now branch is unreachable here; "Forgot PIN?" delegates to the full gate.
class VaultStepUpSheet extends ConsumerStatefulWidget {
  const VaultStepUpSheet._();

  /// Shows the sheet and resolves to `true` once a live grant is minted (the
  /// caller then refetches the timeline + opens the resolved record), or `null`/
  /// `false` if the patient dismissed it without unlocking.
  static Future<bool?> show(BuildContext context) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const VaultStepUpSheet._(),
    );
  }

  @override
  ConsumerState<VaultStepUpSheet> createState() => _VaultStepUpSheetState();
}

class _VaultStepUpSheetState extends ConsumerState<VaultStepUpSheet> {
  static const int _pinLength = 6;

  String _pin = '';
  bool _busy = false;
  bool _biometricAttempted = false;

  @override
  void initState() {
    super.initState();
    // Kick the ladder at biometric on first frame (D3-10). A biometric-less
    // emulator falls straight to the keypad — the graceful fall is the design.
    WidgetsBinding.instance.addPostFrameCallback((_) => _attemptBiometric());
  }

  Future<void> _attemptBiometric() async {
    if (_biometricAttempted || _busy || !mounted) return;
    _biometricAttempted = true;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _busy = true);
    await ref.read(vaultProvider.notifier).tryBiometric(
          reason: l10n.vaultGateBiometricReason,
          wrongPinMessage: l10n.vaultUnlockError,
          lockedMessage: l10n.vaultPinLocked,
          notSetMessage: l10n.vaultUnlockError,
          errorMessage: l10n.vaultUnlockError,
          offlineMessage: l10n.vaultOffline,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    // On success the notifier flips to unlocked → the watch in build() pops the
    // sheet with `true`. On unavailable/cancel we stay on the keypad.
  }

  Future<void> _onDigit(String d) async {
    if (_busy || _pin.length >= _pinLength) return;
    setState(() => _pin += d);
    if (_pin.length == _pinLength) await _submitPin();
  }

  void _onBackspace() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submitPin() async {
    final l10n = AppLocalizations.of(context)!;
    // A vaulted row implies a PIN is already set; if somehow not, delegate to the
    // full gate (which owns the set-now flow) rather than verify against nothing.
    final pinSet = ref.read(vaultProvider).value?.pinSet ?? true;
    if (!pinSet) {
      _closeThenRoute(RouteNames.vaultGate);
      return;
    }
    setState(() => _busy = true);
    final entered = _pin;
    setState(() => _pin = '');
    try {
      await ref.read(vaultProvider.notifier).submitPin(
            entered,
            wrongPinMessage: l10n.vaultUnlockError,
            lockedMessage: l10n.vaultPinLocked,
            notSetMessage: l10n.vaultUnlockError,
            errorMessage: l10n.vaultUnlockError,
            offlineMessage: l10n.vaultOffline,
          );
      // Success → the notifier flipped to unlocked; build() pops with `true`.
    } on VaultException catch (e) {
      if (!mounted) return;
      if (e.pinLocked) _closeThenRoute(RouteNames.vaultPinReset);
      // A plain wrong PIN: the notifier set state's wrongPinTriesLeft → the sheet
      // shows the localized "N tries left" message. Nothing else to do.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Closes the sheet, then routes to [location] on the still-valid router (reset
  /// / set-now live in the full gate). Router captured before the pop.
  void _closeThenRoute(String location) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop(false);
    router.push(location);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    // Once a live grant is held, pop with success so the caller reveals the row.
    ref.listen(vaultProvider, (_, next) {
      if ((next.value?.isUnlocked ?? false) && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      }
    });

    final state = ref.watch(vaultProvider).value;
    final triesLeft = state?.wrongPinTriesLeft;
    // Mirror the full gate: any non-null tries-left → the localized "N tries
    // left" plural (incl. 0, the final wrong PIN); otherwise the notifier's
    // localized message (offline / generic / lockout). No `> 0` — else a 0 or a
    // misclassified failure would flash the busy bar and show nothing (W-12).
    final errorText =
        triesLeft != null ? l10n.vaultPinWrong(triesLeft) : state?.error;

    // App-bar/hero rule (UI-SPEC §9): the DEEP chrome gradient (white keys ≥4.5:1),
    // never the bright dark-mode cyan; reduced-motion → the gradient START flat.
    final Color start =
        isDark ? AppColorTokens.skyDarkPrimaryDark : context.wumiColors.primary;
    final Color end =
        isDark ? AppColorTokens.skyDarkBackground : AppColorTokens.skyPrimaryDark;
    const onHero = AppColorTokens.white;

    final decoration = reduceMotion
        ? BoxDecoration(color: start)
        : BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [start, end],
            ),
          );

    return SafeArea(
      top: false,
      child: Container(
        decoration: decoration.copyWith(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(dimens.radiusXl)),
        ),
        padding: EdgeInsetsDirectional.fromSTEB(
            dimens.lg, dimens.sm, dimens.lg, dimens.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle + a discoverable close (so the sheet is never a dead end).
            Row(
              children: [
                const Spacer(),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: onHero.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: IconButton(
                      tooltip: l10n.vaultRevealClose,
                      icon: const Icon(Symbols.close, color: onHero),
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                ),
              ],
            ),
            const Icon(Symbols.shield_lock, size: 40, color: onHero),
            SizedBox(height: dimens.sm),
            Text(
              l10n.vaultRevealSheetTitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: onHero,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            SizedBox(height: dimens.xs),
            Text(
              l10n.vaultGateEnterPin,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: onHero.withValues(alpha: 0.9)),
            ),
            SizedBox(height: dimens.md),
            _PinDots(length: _pinLength, filled: _pin.length),
            if (errorText != null) ...[
              SizedBox(height: dimens.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  errorText,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: onHero,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
            SizedBox(height: dimens.sm),
            SizedBox(
              height: 3,
              child: _busy
                  ? const LinearProgressIndicator(
                      color: onHero, backgroundColor: Colors.transparent)
                  : null,
            ),
            SizedBox(height: dimens.sm),
            _Keypad(
              busy: _busy,
              onDigit: _onDigit,
              onBackspace: _onBackspace,
              onBiometric: () {
                _biometricAttempted = false;
                _attemptBiometric();
              },
              biometricLabel: l10n.vaultGateUseBiometric,
              backspaceLabel: l10n.vaultListRetry,
            ),
            SizedBox(height: dimens.sm),
            TextButton(
              onPressed:
                  _busy ? null : () => _closeThenRoute(RouteNames.vaultPinReset),
              child: Text(
                l10n.vaultGateForgotPin,
                style: TextStyle(color: onHero.withValues(alpha: 0.9)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The 6 PIN dots (filled = solid, empty = ring) — white on the gradient (AA).
class _PinDots extends StatelessWidget {
  const _PinDots({required this.length, required this.filled});

  final int length;
  final int filled;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    const onHero = AppColorTokens.white;
    return Semantics(
      label: '$filled of $length digits entered',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < length; i++)
            Padding(
              padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.xs),
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < filled ? onHero : Colors.transparent,
                  border: Border.all(color: onHero, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The numeric keypad (1–9, fingerprint, 0, backspace) — white keys on the
/// gradient. Mirrors the full gate's keypad look; kept self-contained so the
/// founder-locked gate (§9) is untouched.
class _Keypad extends StatelessWidget {
  const _Keypad({
    required this.busy,
    required this.onDigit,
    required this.onBackspace,
    required this.onBiometric,
    required this.biometricLabel,
    required this.backspaceLabel,
  });

  final bool busy;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onBiometric;
  final String biometricLabel;
  final String backspaceLabel;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    Widget digit(String d) =>
        _KeypadKey(label: d, onTap: busy ? null : () => onDigit(d));
    Widget row(List<Widget> c) =>
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: c);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row([digit('1'), digit('2'), digit('3')]),
        SizedBox(height: dimens.xs),
        row([digit('4'), digit('5'), digit('6')]),
        SizedBox(height: dimens.xs),
        row([digit('7'), digit('8'), digit('9')]),
        SizedBox(height: dimens.xs),
        row([
          _KeypadKey(
            icon: Symbols.fingerprint,
            semanticLabel: biometricLabel,
            onTap: busy ? null : onBiometric,
          ),
          digit('0'),
          _KeypadKey(
            icon: Symbols.backspace,
            semanticLabel: backspaceLabel,
            onTap: busy ? null : onBackspace,
          ),
        ]),
      ],
    );
  }
}

/// One 56dp circular keypad key — white foreground on a faint glass fill.
class _KeypadKey extends StatelessWidget {
  const _KeypadKey({
    this.label,
    this.icon,
    this.semanticLabel,
    required this.onTap,
  });

  final String? label;
  final IconData? icon;
  final String? semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const onHero = AppColorTokens.white;
    const double size = 56;
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      child: Padding(
        padding: EdgeInsetsDirectional.all(context.wumiDimens.xs),
        child: Material(
          color: onHero.withValues(alpha: 0.12),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Center(
                child: icon != null
                    ? Icon(icon, color: onHero, size: 24)
                    : Text(
                        label!,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(color: onHero),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
