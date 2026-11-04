import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_color_tokens.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';

/// Splash / onboarding entry (UI-SPEC 1.1 — Treatment C · Glass Sky).
///
/// FOUNDER-APPROVED DESIGN (2026-06-22, 01-10): **Splash 2 · Hero + pinned
/// actions** — the brand mark + value line are vertically centred in the upper
/// area; the primary "Get started" CTA and the "I already have an account"
/// text-button are pinned to the bottom safe-area. Treatment C Glass Sky: a
/// `primary`→`primaryDark` gradient that degrades to a flat `primary` surface
/// under reduced-motion / low-end (DESIGN-SYSTEM §1.3). The logo is the DF-16
/// PATH-B primary mark (no recolor) until `wumi-health-dark.png` lands.
///
/// Foreground text stays AA on the gradient (white-on-`#126E84` ≈ 5:1). Tokens
/// only — never raw hex (D-08).
///
/// Routing: this is the onboarding surface for first-run / a deliberate "start
/// over" entry. The authenticated-session loading state is handled by the
/// GoRouter redirect (which holds position while `authStateProvider` resolves);
/// this screen offers the two explicit onboarding actions (Sign in / Register).
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    // Gradient ends mirror GlassSkyGate / ShellGlassHeader (DESIGN-SYSTEM §1.3):
    // light = primary → primaryDark; dark = a calm deep-teal pair. White
    // foreground stays AA on both.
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
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: decoration,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsetsDirectional.all(dimens.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── Upper hero: logo + value line, vertically centred ────────
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const WumiLogo(height: 96),
                        SizedBox(height: dimens.xl),
                        Text(
                          l10n.splashValueLine,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(
                                color: onHero,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),

                // ── Pinned actions (bottom safe-area) ────────────────────────
                // Primary CTA stays flat-legible (floor rule): a solid surface
                // button with high-contrast text, not a glass control.
                FilledButton(
                  onPressed: () => context.go(RouteNames.register),
                  style: FilledButton.styleFrom(
                    backgroundColor: onHero,
                    foregroundColor: colors.primary,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(l10n.splashGetStarted),
                ),
                SizedBox(height: dimens.sm),
                TextButton(
                  onPressed: () => context.go(RouteNames.login),
                  style: TextButton.styleFrom(
                    foregroundColor: onHero,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: Text(l10n.splashHaveAccount),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
