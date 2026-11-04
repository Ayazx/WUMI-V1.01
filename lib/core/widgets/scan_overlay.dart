import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../theme/app_theme_extension.dart';

/// The ONE QR-scan camera-surface kit — the frosted instruction band
/// ([ScanOverlay]) and the camera-denied fallback ([ScanCameraDenied]) shared by
/// every `mobile_scanner` hero.
///
/// Before this file both pieces were copy-pasted **twice**: `_ScanOverlay` +
/// `_CameraDenied` in `scan_card_screen.dart` (clinician scans a patient health
/// card) and again in `scan_provider_badge_screen.dart` (patient scans a
/// provider badge). Diffed, the two ~100-line blocks were identical except for
/// their `l10n` key names and the denied-state CTA — so the strings and the CTA
/// are the PARAMETERS here, and nothing else is. Founder rule: a widget used in
/// more than one place MUST be ONE shared widget (ENGINEERING.md §2 principle 8,
/// memory `reusable-widgets-shared`); UX-PATTERNS P6/P10 likewise make the scan
/// surface one pattern each screen *instantiates*, never re-authors.
///
/// ## The chrome is deep in BOTH modes — the locked app-bar rule
///
/// Both deleted copies painted their chrome from a raw `colors.primary` and drew
/// `Colors.white` on it, while their own screen doc-comments claimed the hero
/// "uses the DEEP chrome gradient (never the bright dark-mode cyan — the locked
/// app-bar rule)". That claim was false in dark, where `primary` IS the bright
/// cyan (`#46C2D6` Sky / `#2DD4BF` Teal·Navy·Gold / `#38BED4` Cyan·Peach).
/// Measured with `scripts/wcag_audit.py`'s formula, the camera-denied title — an
/// OPAQUE fill with no camera behind it — came out at **2.11 / 1.86 / 2.21**
/// against the 4.5 AA floor, and its `white@0.85` body at **1.89 / 1.69 / 1.96**.
/// That body also failed in LIGHT on two of the three themes: 4.71 Sky,
/// **4.42** Teal·Navy·Gold, **4.34** Cyan·Peach.
///
/// [scanChrome] therefore applies the rule `app_theme.dart`'s `appBarTheme`
/// already locks, so the code now does what those comments always said. In light
/// `onPrimary` is `#FFFFFF` in all three variants — pixel-identical to the
/// `Colors.white` it replaces — and the title measures 5.85 / 5.47 / 5.36. In
/// dark the pairing becomes the app's canonical `onSurface`-on-`surface`, the
/// same pair the AppBar and every body text already use and which
/// `test/core/theme/text_secondary_contrast_test.dart` holds ≥ 4.5 in CI for the
/// strictly DIMMER `textSecondary`.
///
/// ## What is still indeterminate: the instruction band
///
/// [ScanOverlay]'s band is a 55 %-alpha scrim over a LIVE camera image, so no
/// static ratio can be asserted for it — the effective background is whatever
/// the lens happens to see. Deepening the chrome raises the floor substantially
/// (worst case, a fully white frame behind it: 1.51 → 3.42 in dark) but cannot
/// reach 4.5 without dimming the preview further, and that is a founder design
/// call on the approved "C · Glass Sky" hero, not a refactor. The alpha is
/// therefore UNCHANGED here and the residual is recorded rather than silently
/// "fixed".

/// The chrome behind a scan surface: the branded deep teal `primary` in LIGHT, a
/// calm deep `surface` in DARK, each with its matching foreground.
///
/// This is `app_theme.dart`'s `appBarTheme` rule verbatim — "the dark `primary`
/// is a bright cyan that reads too loud as a full-width band" (founder,
/// 2026-06-22). A scan hero is exactly a full-width band.
///
/// Public because a scan screen's `Scaffold` is the THIRD surface painted from
/// this chrome, alongside [ScanOverlay]'s scrim and [ScanCameraDenied]'s fill:
/// it shows through while the camera warms up and wherever the preview letter-
/// boxes. Fixing only the two widgets would leave the same root cause live on
/// the same screen, which ENGINEERING.md §2 principle 8 calls a blocking partial fix.
({Color bg, Color fg}) scanChrome(BuildContext context) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.dark
      ? (bg: theme.colorScheme.surface, fg: theme.colorScheme.onSurface)
      : (bg: context.wumiColors.primary, fg: theme.colorScheme.onPrimary);
}

/// The frosted scan-frame + instruction band drawn over a live camera preview
/// (pass to `MobileScanner.overlayBuilder`).
///
/// The blur degrades to a flat scrim under reduced motion: a [BackdropFilter] is
/// per-frame GPU work over live video, which is precisely the cost
/// `MediaQuery.disableAnimations` asks us to drop on low-end devices.
class ScanOverlay extends StatelessWidget {
  const ScanOverlay({super.key, required this.instruction});

  /// The one-line "point the camera at …" instruction, already localized by the
  /// calling screen — the two scan surfaces use different `l10n` keys for it.
  final String instruction;

  @override
  Widget build(BuildContext context) {
    final chrome = scanChrome(context);
    final dimens = context.wumiDimens;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    // The frame sits directly on the camera image with no scrim behind it, so
    // its legibility is inherently scene-dependent. It is decorative: the
    // instruction text below carries the meaning (WCAG 1.4.1), which is why a
    // ratio is neither asserted nor assertable for it.
    final frame = Container(
      width: 240,
      height: 240,
      decoration: BoxDecoration(
        border: Border.all(color: chrome.fg.withValues(alpha: 0.9), width: 3),
        borderRadius: BorderRadius.circular(dimens.radiusXl),
      ),
    );

    return Stack(
      children: [
        Center(child: frame),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ClipRect(
            child: BackdropFilter(
              filter: reduceMotion
                  ? ImageFilter.blur()
                  : ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
                padding: EdgeInsetsDirectional.all(dimens.lg),
                color: chrome.bg.withValues(alpha: 0.55),
                child: SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      Icon(Symbols.qr_code_scanner, color: chrome.fg),
                      SizedBox(width: dimens.sm),
                      Expanded(
                        child: Text(
                          instruction,
                          style: Theme.of(
                            context,
                          ).textTheme.bodyMedium?.copyWith(color: chrome.fg),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Camera permission denied / unavailable (pass to `MobileScanner.errorBuilder`).
///
/// Never a dead end: every caller supplies a real way forward — the clinician
/// card scan offers **Enter CNIC**, the provider-badge scan offers **Go back**
/// (the directory-search grant path stays available on the consent list).
///
/// Unlike [ScanOverlay] this replaces the preview entirely, so its fill is
/// opaque and fully deterministic — which is why the AA failure described at the
/// top of this file was measurable here, and is fixed here.
class ScanCameraDenied extends StatelessWidget {
  const ScanCameraDenied({
    super.key,
    required this.title,
    required this.body,
    required this.actionIcon,
    required this.actionLabel,
    required this.onAction,
  });

  /// Heading — "Camera access is off".
  final String title;

  /// The explanatory line beneath [title]: what to enable, and what to do
  /// instead.
  final String body;

  /// Glyph for the way-forward CTA (e.g. `Symbols.badge`, `Symbols.arrow_back`).
  final IconData actionIcon;

  /// Label for the way-forward CTA.
  final String actionLabel;

  /// Invoked by the CTA. Both current callers pop back to the screen that
  /// pushed the scanner, which is what keeps this from being a dead end.
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final chrome = scanChrome(context);
    final dimens = context.wumiDimens;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      color: chrome.bg,
      child: Center(
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Symbols.no_photography, size: 64, color: chrome.fg),
              SizedBox(height: dimens.lg),
              Text(
                title,
                textAlign: TextAlign.center,
                style: textTheme.titleMedium?.copyWith(color: chrome.fg),
              ),
              SizedBox(height: dimens.sm),
              // Full-strength foreground, not the old `fg@0.85`: that alpha is
              // what dropped this line to 4.42 / 4.34 in LIGHT on two of the
              // three themes. The title/body hierarchy is carried by the type
              // scale (titleMedium vs bodyMedium), which costs no contrast.
              Text(
                body,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(color: chrome.fg),
              ),
              SizedBox(height: dimens.lg),
              FilledButton.icon(
                onPressed: onAction,
                icon: Icon(actionIcon),
                label: Text(actionLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
