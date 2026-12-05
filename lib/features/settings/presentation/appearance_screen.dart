import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/providers/theme_mode_provider.dart';
import '../../../core/theme/app_color_scheme.dart';
import '../../../core/theme/app_color_tokens.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';

/// The **Appearance picker** (UI-SPEC §10, D3-32, QUAL-04/DF-15 — Treatment
/// **B · Warm Depth**).
///
/// A PURE-UI surface over the already-wired, now-persisted theme providers
/// (`themeVariantProvider` + `themeModeProvider`, Phase 1 + plan 03-09):
/// - **3 swatch/preview cards** (Sky Clinical · Teal·Navy·Gold · Cyan·Peach) —
///   each shows a mini card + `primary` + `accent` swatch rendered in the
///   CURRENT mode; tapping live-applies the variant (`setVariant`, no spinner —
///   a persisted write). The selected card gets a `primary` border + check.
/// - A **Light / Dark / System** segmented control → live-applies the mode
///   (`setMode`); the choice now survives a cold restart (`kThemeMode`).
///
/// Both light AND dark render correctly (founder hard rule); the preview
/// swatches reflect the active mode so switching mode live-updates the previews.
/// All strings from `app_en.arb`; all color/spacing via `context.wumiColors.*`/
/// `.wumiDimens.*` (no raw hex).
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    final activeVariant = ref.watch(themeVariantProvider).maybeWhen(
          data: (v) => v,
          orElse: () => ThemeVariant.wumiHealth,
        );
    final activeMode = ref.watch(themeModeProvider).maybeWhen(
          data: (m) => m,
          orElse: () => ThemeMode.system,
        );

    // The brightness the PREVIEW swatches render in — the active mode resolved
    // against the OS brightness for `system` (so previews match what the app
    // currently shows). Switching the segmented control live-updates this.
    final Brightness previewBrightness = switch (activeMode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };

    const variants = [ThemeVariant.wumiHealth, ThemeVariant.skyClinical, ThemeVariant.tealNavyGold, ThemeVariant.cyanPeach];
    final themeLabels = <ThemeVariant, String>{
      ThemeVariant.wumiHealth: l10n.themeWumiHealth,
      ThemeVariant.skyClinical: l10n.themeSkyClinical,
      ThemeVariant.tealNavyGold: l10n.themeTealNavyGold,
      ThemeVariant.cyanPeach: l10n.themeCyanPeach,
    };

    return Scaffold(
      appBar: AppBar(title: Text(l10n.appearanceTitle)),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          children: [
            // ── Theme swatch/preview cards ─────────────────────────────────
            Text(
              l10n.appearanceThemeHeading,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.md),
            for (final v in variants) ...[
              _ThemeSwatchCard(
                variant: v,
                label: themeLabels[v]!,
                selected: v == activeVariant,
                previewBrightness: previewBrightness,
                onTap: () =>
                    ref.read(themeVariantProvider.notifier).setVariant(v),
              ),
              SizedBox(height: dimens.sm),
            ],
            SizedBox(height: dimens.lg),

            // ── Light / Dark / System segmented control ────────────────────
            Text(
              l10n.appearanceModeHeading,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.md),
            _ModeSegmentedControl(
              mode: activeMode,
              onChanged: (m) => ref.read(themeModeProvider.notifier).setMode(m),
            ),
          ],
        ),
      ),
    );
  }
}

/// One theme swatch/preview card: a mini card + `primary` + `accent` swatch
/// rendered in the [variant]'s own colors at [previewBrightness] (so it previews
/// the theme regardless of the app's current theme). Selected = `primary` border
/// + a check; tapping live-applies via [onTap].
class _ThemeSwatchCard extends StatelessWidget {
  const _ThemeSwatchCard({
    required this.variant,
    required this.label,
    required this.selected,
    required this.previewBrightness,
    required this.onTap,
  });

  final ThemeVariant variant;
  final String label;
  final bool selected;
  final Brightness previewBrightness;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    // The APP's own tokens for the card frame + selected state (so the card
    // chrome matches the running theme); the PREVIEW uses the target variant's.
    final appColors = context.wumiColors;

    // The target variant's own colors at the active mode (the preview palette).
    final preview = WumiColors.fromVariant(variant, previewBrightness);
    final scheme = previewBrightness == Brightness.dark
        ? AppColorSchemes.dark(variant)
        : AppColorSchemes.light(variant);
    final previewSurface = scheme.surface;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Card(
        margin: EdgeInsetsDirectional.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dimens.radiusLg),
          side: BorderSide(
            color: selected ? appColors.primary : appColors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(dimens.radiusLg),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Row(
              children: [
                // Mini preview card — the variant's surface with a primary bar,
                // a body line, and a primary + accent swatch pair.
                _MiniPreview(
                  primary: preview.primary,
                  accent: preview.accent,
                  surface: previewSurface,
                  border: preview.border,
                  previewLabel: l10n.appearancePreviewLabel,
                ),
                SizedBox(width: dimens.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      SizedBox(height: dimens.xs),
                      // The two named swatches (primary + accent) in the mode.
                      Row(
                        children: [
                          _SwatchDot(color: preview.primary),
                          SizedBox(width: dimens.xs),
                          _SwatchDot(color: preview.accent),
                        ],
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(Symbols.check_circle,
                      color: appColors.primary, size: 24)
                else
                  Icon(Symbols.radio_button_unchecked,
                      color: appColors.textSecondary, size: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The mini theme-preview tile: a small rounded card in the target variant's
/// surface with a `primary` header bar + a muted body line — a calm, on-brand
/// "how a screen looks" cameo.
class _MiniPreview extends StatelessWidget {
  const _MiniPreview({
    required this.primary,
    required this.accent,
    required this.surface,
    required this.border,
    required this.previewLabel,
  });

  final Color primary;
  final Color accent;
  final Color surface;
  final Color border;
  final String previewLabel;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        border: Border.all(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Primary "app bar" bar.
          Container(height: 16, color: primary),
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.all(dimens.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // A muted body line.
                  Container(
                    height: 4,
                    width: 28,
                    decoration: BoxDecoration(
                      color: border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  SizedBox(height: dimens.xs),
                  // An accent chip.
                  Container(
                    height: 8,
                    width: 16,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A single named-swatch dot (primary or accent) shown beside the theme label.
class _SwatchDot extends StatelessWidget {
  const _SwatchDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: AppColorTokens.white.withValues(alpha: 0.6)),
      ),
    );
  }
}

/// The Light / Dark / System segmented control (SegmentedButton) — live-applies
/// the [ThemeMode] via [onChanged]. Themed via the running app tokens.
class _ModeSegmentedControl extends StatelessWidget {
  const _ModeSegmentedControl({required this.mode, required this.onChanged});

  final ThemeMode mode;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SegmentedButton<ThemeMode>(
      segments: [
        ButtonSegment(
          value: ThemeMode.light,
          icon: const Icon(Symbols.light_mode),
          label: Text(l10n.appearanceModeLight),
        ),
        ButtonSegment(
          value: ThemeMode.dark,
          icon: const Icon(Symbols.dark_mode),
          label: Text(l10n.appearanceModeDark),
        ),
        ButtonSegment(
          value: ThemeMode.system,
          icon: const Icon(Symbols.brightness_auto),
          label: Text(l10n.appearanceModeSystem),
        ),
      ],
      selected: {mode},
      showSelectedIcon: false,
      onSelectionChanged: (set) => onChanged(set.first),
    );
  }
}
