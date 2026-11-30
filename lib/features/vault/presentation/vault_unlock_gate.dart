import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/auth/biometric_service.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_color_tokens.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../data/vault_repository.dart' show VaultException;
import '../providers/vault_provider.dart';
import 'vault_screen.dart';

/// The founder-locked **immersive Glass-Sky** Vault unlock gate (UI-SPEC §9,
/// approved 2026-07-05) — the client half of the DF-09/DF-33 Vault over Plan
/// 10's server grant.
///
/// This is the `/vault` screen: it shows the unlock ladder until a live grant is
/// held, then hands off to [VaultScreen] (the curated list). Composition:
///   * a full-bleed sky-teal gradient (tuned DEEPER under the keypad so white
///     dots/keys stay ≥4.5:1 — AA) → flat `primary` under reduced-motion;
///   * a [WumiLogo] + a glowing shield-lock emblem + a prominent biometric
///     target;
///   * a **frosted-glass** ([BackdropFilter]) keypad panel — 6 PIN dots + a
///     numeric keypad + a fingerprint key + backspace + a quiet "Forgot PIN?"
///     link.
///
/// The ladder (D3-10): biometric first (`biometricOnly:true` — no device-PIN
/// escape, D-53) → the 6-digit PIN → if no PIN is set, the set-now flow first →
/// "Forgot PIN?" routes to reset. One successful step-up mints the server grant
/// (`api_vault_unlock`) and opens the whole Vault for the short window.
///
/// Glass scope: `BackdropFilter` is used ONLY here + the Trends page (UI-SPEC
/// §9 "Glass scope") — modest blur + a semi-opaque fallback for low-end perf.
class VaultUnlockGate extends ConsumerStatefulWidget {
  const VaultUnlockGate({super.key});

  @override
  ConsumerState<VaultUnlockGate> createState() => _VaultUnlockGateState();
}

class _VaultUnlockGateState extends ConsumerState<VaultUnlockGate> {
  static const int _pinLength = 6;

  String _pin = '';
  bool _busy = false;
  // Whether we've already auto-triggered the biometric prompt on this entry (so
  // it fires ONCE, not on every rebuild). The ladder starts at biometric.
  bool _biometricAttempted = false;

  @override
  void initState() {
    super.initState();
    // Kick the ladder at biometric on first frame (D3-10 order). On a
    // biometric-less emulator this falls straight to the PIN keypad — that
    // graceful fall IS the design (not a bug).
    WidgetsBinding.instance.addPostFrameCallback((_) => _attemptBiometric());
  }

  Future<void> _attemptBiometric() async {
    if (!mounted || _biometricAttempted || _busy) return;
    _biometricAttempted = true;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _busy = true);
    final result = await ref.read(vaultProvider.notifier).tryBiometric(
          reason: l10n.vaultGateBiometricReason,
          wrongPinMessage: l10n.vaultUnlockError,
          lockedMessage: l10n.vaultPinLocked,
          notSetMessage: l10n.vaultUnlockError,
          errorMessage: l10n.vaultUnlockError,
          offlineMessage: l10n.vaultOffline,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    // On success the notifier state flips to unlocked and this widget rebuilds
    // to the list. On unavailable/cancel/fail we simply stay on the keypad.
    if (result != BiometricResult.success) {
      // no-op: the keypad is already the fallback surface.
    }
  }

  Future<void> _onDigit(String d) async {
    if (_busy || _pin.length >= _pinLength) return;
    setState(() => _pin += d);
    if (_pin.length == _pinLength) {
      await _submitPin();
    }
  }

  void _onBackspace() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submitPin() async {
    final l10n = AppLocalizations.of(context)!;
    final notifier = ref.read(vaultProvider.notifier);
    // If no PIN is set yet, force the set-now flow first (D3-10 mandatory
    // fallback) rather than verifying against nothing.
    final pinSet = ref.read(vaultProvider).value?.pinSet ?? false;
    if (!pinSet) {
      setState(() => _pin = '');
      final set = await context.push<bool>(RouteNames.vaultPinSet);
      if (set == true && mounted) {
        // PIN just set — nudge the user to enter it (they now have one).
        ref.invalidate(vaultProvider);
      }
      return;
    }

    setState(() => _busy = true);
    final entered = _pin;
    setState(() => _pin = '');
    try {
      await notifier.submitPin(
        entered,
        // The gate composes the "N tries left" plural from the state's
        // wrongPinTriesLeft (kept in app_en.arb); this fallback message is only
        // used if triesLeft is somehow absent.
        wrongPinMessage: l10n.vaultUnlockError,
        lockedMessage: l10n.vaultPinLocked,
        notSetMessage: l10n.vaultUnlockError,
        errorMessage: l10n.vaultUnlockError,
        offlineMessage: l10n.vaultOffline,
      );
      // Success → the notifier flipped to unlocked; this rebuilds to the list.
    } on VaultException catch (e) {
      if (!mounted) return;
      if (e.pinLocked) {
        // Steer to reset; the lockout message is already in state.error.
        _goReset();
      }
      // A plain wrong PIN: the notifier set state.error to the localized
      // "N tries left" message — the gate shows it. Nothing else to do.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _goReset() async {
    await context.push(RouteNames.vaultPinReset);
    if (mounted) ref.invalidate(vaultProvider);
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(vaultProvider);

    // Once a live grant is held, show the curated list (the unlocked Vault).
    final unlocked = asyncState.value?.isUnlocked ?? false;
    if (unlocked) return const VaultScreen();

    final l10n = AppLocalizations.of(context)!;
    // Error text precedence: a plain wrong PIN → the localized "N tries left"
    // plural (composed here so the plural lives in app_en.arb); otherwise the
    // generic/lockout/offline message the notifier already localized.
    final st = asyncState.value;
    final String? errorText;
    if (st?.wrongPinTriesLeft != null) {
      errorText = l10n.vaultPinWrong(st!.wrongPinTriesLeft!);
    } else {
      errorText = st?.error;
    }

    return _GlassSkyVaultGate(
      pinLength: _pinLength,
      enteredCount: _pin.length,
      busy: _busy,
      errorText: errorText,
      onDigit: _onDigit,
      onBackspace: _onBackspace,
      onBiometric: () {
        _biometricAttempted = false; // allow an explicit re-try
        _attemptBiometric();
      },
      onForgotPin: _goReset,
      l10n: l10n,
    );
  }
}

/// The pure, stateless Glass-Sky gate visual (testable in isolation). Renders
/// the gradient hero + the frosted keypad; delegates all actions to callbacks.
class _GlassSkyVaultGate extends StatelessWidget {
  const _GlassSkyVaultGate({
    required this.pinLength,
    required this.enteredCount,
    required this.busy,
    required this.errorText,
    required this.onDigit,
    required this.onBackspace,
    required this.onBiometric,
    required this.onForgotPin,
    required this.l10n,
  });

  final int pinLength;
  final int enteredCount;
  final bool busy;
  final String? errorText;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onBiometric;
  final VoidCallback onForgotPin;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    // Gradient ends: tuned DEEPER at the bottom (under the keypad) so white keys
    // stay AA (≥4.5:1). Light: primary → the deep skyPrimaryDark; dark: the calm
    // deep-teal pair (never the loud dark-primary cyan — the locked app-bar rule).
    final Color start;
    final Color end;
    if (isDark) {
      start = AppColorTokens.skyDarkPrimaryDark;
      end = AppColorTokens.skyDarkBackground;
    } else {
      start = colors.primary;
      end = AppColorTokens.skyPrimaryDark;
    }
    const onHero = AppColorTokens.white;

    // App-bar rule (UI-SPEC 🔒 / 03-09 sweep): even the immersive Vault gate's
    // reduced-motion FLAT fallback uses the gradient START (deep chrome in dark
    // / deep teal in light), never `colors.primary` — which in dark is the
    // bright cyan `#46C2D6` (a forbidden loud slab; the gate stays deep + calm).
    final decoration = reduceMotion
        ? BoxDecoration(color: start)
        : BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [start, end],
            ),
          );

    return Scaffold(
      // A visible back affordance over the immersive gradient (founder, 2026-07-09
      // — "no way to go back"): a transparent AppBar whose implied leading shows
      // ONLY when the route can pop (the push entry points), so the full-bleed
      // Glass-Sky look is preserved (the gradient extends behind it).
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: AppColorTokens.white,
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: decoration,
        child: SafeArea(
          // Scroll-safe on short viewports (landscape / split-screen / large
          // font): the Spacers still vertically center the hero on tall screens
          // (minHeight = viewport), but the content scrolls instead of
          // overflowing when it can't fit (a real-device robustness fix).
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Padding(
                    padding: EdgeInsetsDirectional.all(dimens.lg),
                    child: Column(
                      children: [
                        const Spacer(),
                        const WumiLogo(height: 48),
                        SizedBox(height: dimens.lg),
                        _ShieldLockEmblem(reduceMotion: reduceMotion),
                        SizedBox(height: dimens.lg),
                        Text(
                          l10n.vaultGateTitle,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(
                                color: onHero,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        SizedBox(height: dimens.xs),
                        Text(
                          l10n.vaultGateSubtitle,
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: onHero.withValues(alpha: 0.85),
                                  ),
                        ),
                        SizedBox(height: dimens.lg),
                        // The frosted keypad (glass scope: gate + trends only).
                        _FrostedKeypad(
                          pinLength: pinLength,
                          enteredCount: enteredCount,
                          busy: busy,
                          errorText: errorText,
                          reduceMotion: reduceMotion,
                          onDigit: onDigit,
                          onBackspace: onBackspace,
                          onBiometric: onBiometric,
                          l10n: l10n,
                        ),
                        SizedBox(height: dimens.sm),
                        TextButton(
                          onPressed: busy ? null : onForgotPin,
                          style:
                              TextButton.styleFrom(foregroundColor: onHero),
                          child: Text(l10n.vaultGateForgotPin),
                        ),
                        const Spacer(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The glowing shield-lock emblem (UI-SPEC §9) — a lock glyph in a soft
/// translucent circle. Color + icon convey the locked state (a11y), never a
/// gradient/glow alone.
class _ShieldLockEmblem extends StatelessWidget {
  const _ShieldLockEmblem({required this.reduceMotion});

  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    const onHero = AppColorTokens.white;

    return Container(
      padding: EdgeInsetsDirectional.all(dimens.md),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: onHero.withValues(alpha: 0.16),
        border: Border.all(color: onHero.withValues(alpha: 0.24)),
        // The "glow" — a soft outer halo. Dropped under reduced-motion/low-end
        // (perf) so the emblem degrades to the flat translucent circle.
        boxShadow: reduceMotion
            ? null
            : [
                BoxShadow(
                  color: onHero.withValues(alpha: 0.25),
                  blurRadius: 24,
                  spreadRadius: 2,
                ),
              ],
      ),
      child: const Icon(Symbols.encrypted, size: 48, color: onHero),
    );
  }
}

/// The frosted-glass keypad panel: 6 PIN dots + a numeric keypad + fingerprint +
/// backspace. Uses a modest [BackdropFilter] blur with a semi-opaque fallback
/// (perf). White dots/keys on the deep gradient end → AA.
class _FrostedKeypad extends StatelessWidget {
  const _FrostedKeypad({
    required this.pinLength,
    required this.enteredCount,
    required this.busy,
    required this.errorText,
    required this.reduceMotion,
    required this.onDigit,
    required this.onBackspace,
    required this.onBiometric,
    required this.l10n,
  });

  final int pinLength;
  final int enteredCount;
  final bool busy;
  final String? errorText;
  final bool reduceMotion;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onBiometric;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    const onHero = AppColorTokens.white;

    final panel = Container(
      // The semi-opaque fallback surface (shows even if the blur is skipped on
      // low-end / reduced-motion). AA is preserved by the deep gradient behind.
      decoration: BoxDecoration(
        color: onHero.withValues(alpha: reduceMotion ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(dimens.radiusXl),
        border: Border.all(color: onHero.withValues(alpha: 0.20)),
      ),
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.vaultGateEnterPin,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: onHero.withValues(alpha: 0.9),
                ),
          ),
          SizedBox(height: dimens.md),
          _PinDots(length: pinLength, filled: enteredCount),
          if (errorText != null) ...[
            SizedBox(height: dimens.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                errorText!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: onHero,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
          SizedBox(height: dimens.md),
          if (busy)
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: const SizedBox(
                height: 3,
                child: LinearProgressIndicator(
                  color: onHero,
                  backgroundColor: Colors.transparent,
                ),
              ),
            ),
          _Keypad(
            busy: busy,
            onDigit: onDigit,
            onBackspace: onBackspace,
            onBiometric: onBiometric,
            l10n: l10n,
          ),
        ],
      ),
    );

    if (reduceMotion) return panel;

    // Modest blur — the ONLY BackdropFilter besides the Trends page (glass scope).
    return ClipRRect(
      borderRadius: BorderRadius.circular(dimens.radiusXl),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: panel,
      ),
    );
  }
}

/// The 6 PIN dots — filled/empty (never color-only meaning: filled is a solid
/// dot, empty is an outline ring).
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

/// The numeric keypad (1–9, fingerprint, 0, backspace). Keys are white-on-glass
/// (AA on the deep gradient). The fingerprint key re-triggers the biometric leg.
class _Keypad extends StatelessWidget {
  const _Keypad({
    required this.busy,
    required this.onDigit,
    required this.onBackspace,
    required this.onBiometric,
    required this.l10n,
  });

  final bool busy;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onBiometric;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;

    Widget digit(String d) => _KeypadKey(
          label: d,
          onTap: busy ? null : () => onDigit(d),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _KeyRow(children: [digit('1'), digit('2'), digit('3')]),
        SizedBox(height: dimens.sm),
        _KeyRow(children: [digit('4'), digit('5'), digit('6')]),
        SizedBox(height: dimens.sm),
        _KeyRow(children: [digit('7'), digit('8'), digit('9')]),
        SizedBox(height: dimens.sm),
        _KeyRow(
          children: [
            _KeypadKey(
              icon: Symbols.fingerprint,
              semanticLabel: l10n.vaultGateUseBiometric,
              onTap: busy ? null : onBiometric,
            ),
            digit('0'),
            _KeypadKey(
              icon: Symbols.backspace,
              semanticLabel: l10n.vaultListRetry,
              onTap: busy ? null : onBackspace,
            ),
          ],
        ),
      ],
    );
  }
}

class _KeyRow extends StatelessWidget {
  const _KeyRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: children,
    );
  }
}

/// One keypad key — a circular tap target ≥ 56dp (well over the 48dp floor),
/// white foreground on a faint glass fill.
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
    // A 60dp circular key — well over the 48dp a11y tap-target floor (an
    // intrinsic component dimension, like the 40dp timeline icon tiles).
    const double size = 60;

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
                    ? Icon(icon, color: onHero, size: 26)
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
