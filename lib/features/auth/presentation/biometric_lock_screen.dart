import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/theme/app_color_tokens.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../providers/auth_actions_provider.dart';
import '../providers/biometric_provider.dart';

/// The biometric lock screen shown on app re-open (AUTH-11 / UI-SPEC 3.4).
///
/// FOUNDER-APPROVED DESIGN (2026-06-22): Treatment **C · Glass Sky FRAME**,
/// layout **Option A · Full-bleed** — the controls sit directly on a
/// `primary`→`primaryDark` gradient (NOT a frosted card). Composition top→bottom:
/// reversed [WumiLogo] → a STATIC adaptive biometric icon in a soft translucent
/// circle → "Welcome back" → a one-line subtitle → (conditional) attempt counter
/// → "Unlock" → "Use password instead". The Unlock button + password fallback
/// stay flat-legible (floor rule). Reduced-motion degrades the gradient to a flat
/// `primary` surface. Tokens only — never raw hex (D-08).
///
/// Hosted as an OVERLAY above the router in `app.dart` (it covers any route), NOT
/// via GoRouter — biometric lock is orthogonal to navigation.
class BiometricLockScreen extends ConsumerWidget {
  const BiometricLockScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(biometricProvider).value;
    final failCount = state?.failCount ?? 0;
    final isUnlocking = state?.isUnlocking ?? false;

    return GlassSkyGate(
      icon: _adaptiveBiometricIcon(ref),
      title: l10n.biometricLockTitle,
      subtitle: l10n.biometricLockSubtitle,
      // Attempt counter is shown ONLY when 0 < failCount < 3 (icon + text — never
      // color-only). The 3rd failure triggers sign-out, so it never renders "3".
      attemptCounter:
          (failCount > 0 && failCount < 3) ? failCount : null,
      primaryLabel: l10n.biometricUnlock,
      isBusy: isUnlocking,
      onPrimary: () => ref.read(biometricProvider.notifier).unlock(),
      // The escape ALWAYS bypasses the biometric notifier and signs out directly
      // (D-40 full purge) — it is never a biometric failure (does not increment
      // failCount). This is the user's deliberate "use password" path.
      escapeLabel: l10n.signInWithPasswordInstead,
      onEscape: () => ref.read(authActionsProvider.notifier).signOut(),
    );
  }

  /// Picks the adaptive biometric glyph by platform: Face ID on iOS,
  /// fingerprint on Android (the dominant modality on each). The lock is
  /// functional regardless of which glyph shows — this only tunes the icon to
  /// the user's expectation (UI-SPEC 3.4: adaptive icon).
  IconData _adaptiveBiometricIcon(WidgetRef ref) {
    return Theme.of(ref.context).platform == TargetPlatform.iOS
        ? Symbols.face_unlock
        : Symbols.fingerprint;
  }
}

/// The shared full-bleed **Glass Sky** gate composition (Treatment C, Option A).
///
/// Reused by both the biometric lock screen and the Vault step-up gate
/// (UI-SPEC 3.4 / 4.1, founder-approved 2026-06-22) — same language, different
/// icon + copy. Controls sit directly on the gradient; the primary button stays
/// flat-legible (floor rule). Degrades to a flat `primary` surface under
/// reduced-motion. Tokens only.
class GlassSkyGate extends StatelessWidget {
  const GlassSkyGate({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.primaryLabel,
    required this.onPrimary,
    required this.escapeLabel,
    required this.onEscape,
    this.attemptCounter,
    this.isBusy = false,
    this.note,
  });

  /// The large static glyph in the translucent circle (fingerprint / face / lock).
  final IconData icon;

  /// Hero title ("Welcome back" / "Your Vault").
  final String title;

  /// One-line subtitle under the title.
  final String subtitle;

  /// Primary CTA label ("Unlock" / "Unlock with biometrics").
  final String primaryLabel;

  /// Primary CTA action (biometric prompt).
  final VoidCallback onPrimary;

  /// Escape link label ("Use password instead" / "Use a 6-digit code").
  final String escapeLabel;

  /// Escape link action (sign-out / code fallback).
  final VoidCallback onEscape;

  /// When non-null (0 < n < 3), renders the attempt counter just under the
  /// subtitle (icon + text). Null hides it.
  final int? attemptCounter;

  /// When true the primary button shows a spinner and is disabled.
  final bool isBusy;

  /// Optional forward-looking note rendered below the escape link (Vault uses
  /// this for the "empty-but-locked" message).
  final String? note;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Reduced-motion / low-end → flat primary surface (no gradient).
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    // Gradient ends mirror ShellGlassHeader (DESIGN-SYSTEM §1.3 / §2.1): light is
    // primary → primaryDark; dark is a calm deep-teal pair (NOT the loud
    // dark-primary). White foreground stays AA on both.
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

    // App-bar rule (UI-SPEC 🔒 / 03-09 sweep): the reduced-motion FLAT fallback
    // uses the gradient START (deep chrome in dark / deep teal in light), never
    // `colors.primary` — which in dark is the bright cyan `#46C2D6`, a forbidden
    // loud slab that also fails white-text contrast.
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
      // The Container fills the whole screen so the gradient is full-bleed.
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: decoration,
        child: SafeArea(
          // LANDSCAPE / LARGE-TEXT SAFETY. The gate's fixed content is ~424dp
          // tall (logo 56 + icon tile 104 + copy + a 52dp button + a 48dp escape
          // + the token gaps), which is MORE than a phone's landscape viewport.
          // Laid out as a plain Column the Spacers collapse to zero and both
          // controls — Unlock AND the "use password instead" escape — are pushed
          // off-screen with no way to reach them (rotation is not locked anywhere
          // in this app). This is the recipe every other auth screen already uses
          // (register / mfa_challenge / mfa_setup / reset_password): scroll when
          // the content is taller than the viewport, while ConstrainedBox
          // (minHeight) + IntrinsicHeight let the Spacers keep the
          // founder-approved vertical centering when it is not.
          child: LayoutBuilder(
            builder: (ctx, constraints) {
              final available = constraints.maxHeight - dimens.lg * 2;
              return SingleChildScrollView(
                padding: EdgeInsetsDirectional.all(dimens.lg),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: available > 0 ? available : 0,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      children: [
                        const Spacer(),
                        // Reversed brand mark (DF-16 reversed variant pending —
                        // the WumiLogo widget is the seam; on the gradient the
                        // primary PNG sits on teal which is acceptable until the
                        // reversed asset lands).
                        const WumiLogo(height: 56),
                        SizedBox(height: dimens.xl),
                        // Static adaptive icon in a soft translucent circle.
                        Container(
                          padding: EdgeInsetsDirectional.all(dimens.lg),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: onHero.withValues(alpha: 0.16),
                            border: Border.all(
                              color: onHero.withValues(alpha: 0.24),
                            ),
                          ),
                          child: Icon(icon, size: 56, color: onHero),
                        ),
                        SizedBox(height: dimens.xl),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(
                                  color: onHero, fontWeight: FontWeight.w600),
                        ),
                        SizedBox(height: dimens.sm),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: onHero.withValues(alpha: 0.85),
                              ),
                        ),
                        if (note != null) ...[
                          SizedBox(height: dimens.sm),
                          Text(
                            note!,
                            textAlign: TextAlign.center,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: onHero.withValues(alpha: 0.75),
                                    ),
                          ),
                        ],
                        // Attempt counter — just under the prompt, above the button.
                        if (attemptCounter != null) ...[
                          SizedBox(height: dimens.md),
                          _AttemptCounter(count: attemptCounter!),
                        ],
                        SizedBox(height: dimens.xl),
                        // Primary CTA — flat-legible (floor rule): a solid surface
                        // button with high-contrast text, NOT a glass control.
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: isBusy ? null : onPrimary,
                            style: FilledButton.styleFrom(
                              backgroundColor: onHero,
                              foregroundColor: colors.primary,
                              disabledBackgroundColor:
                                  onHero.withValues(alpha: 0.7),
                              minimumSize: const Size.fromHeight(52),
                            ),
                            child: isBusy
                                ? SizedBox(
                                    height: 22,
                                    width: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                          colors.primary),
                                    ),
                                  )
                                : Text(primaryLabel),
                          ),
                        ),
                        SizedBox(height: dimens.sm),
                        TextButton(
                          onPressed: onEscape,
                          style: TextButton.styleFrom(
                            foregroundColor: onHero,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: Text(escapeLabel),
                        ),
                        const Spacer(),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The attempt counter chip (icon + text — never color-only, a11y requirement).
class _AttemptCounter extends StatelessWidget {
  const _AttemptCounter({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    const onHero = AppColorTokens.white;

    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.sm,
      ),
      decoration: BoxDecoration(
        color: onHero.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Symbols.warning, size: 18, color: onHero),
          SizedBox(width: dimens.xs),
          // Flexible so the counter WRAPS instead of overflowing: a
          // `mainAxisSize.min` Row takes its children's NATURAL width, so at a
          // large text scale this label would run past the gate's padded column
          // and be clipped. It is a security signal the user must be able to
          // read, so it wraps rather than ellipsising.
          Flexible(
            child: Text(
              l10n.biometricAttemptCounter(count),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: onHero,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
