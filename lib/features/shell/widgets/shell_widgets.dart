import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_color_tokens.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/soon_pill.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../../patient/providers/patient_identity_provider.dart';

/// Shared building blocks for the Phase-1 role-home shells (UI-SPEC 6.1, D-58).
///
/// Two treatments are realised here, both tokens-only (D-08 — never raw hex):
///   * [ShellGlassHeader] — Treatment **C · Glass Sky**: a `primary`→`primaryDark`
///     gradient identity band. Degrades to a flat `primary` surface under
///     reduced-motion / low-end (DESIGN-SYSTEM §1.3 guardrail).
///   * [ShellStatTile] / [ShellPrimaryCard] / [ShellQuickActionCard] —
///     Treatment **B · Warm Depth**: flat white cards (`Card` is `elevation 0`
///     per §5) carrying the role-home body's honest empty placeholders.
///
/// Everything is directional (RTL-ready) and routed through [AppLocalizations];
/// quick-action cards are explicit NON-functional placeholders (ENGINEERING.md §2.1)
/// that show a "Coming soon" SnackBar — they never open a fake screen or render
/// fake data.

/// Whether to suppress the animated gradient and heavier depth (reduced-motion).
///
/// Honors `MediaQuery.disableAnimations` (DESIGN-SYSTEM §1.3 / §5 motion bar).
bool shellReduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Treatment C · Glass Sky identity header band.
///
/// Renders the greeting + a role chip + optional [trailing] (the patient
/// health-card summary panel). Uses a `primary`→`primaryDark` gradient in light;
/// in dark a CALM deep-teal gradient built from `primaryDark` (we deliberately do
/// NOT flood the dark header with the bright dark-`primary` — that reads "too
/// loud"; the bright accent is reserved for the greeting + active nav). Degrades
/// to a flat `primary` fill under reduced-motion / low-end.
class ShellGlassHeader extends StatelessWidget {
  const ShellGlassHeader({
    super.key,
    required this.greeting,
    required this.roleLabel,
    this.trailing,
    this.action,
  });

  /// The localized greeting line, e.g. "Hello, Sara".
  final String greeting;

  /// The localized role noun shown in the chip, e.g. "Patient".
  final String roleLabel;

  /// Optional hero content under the greeting (the patient health-card panel).
  final Widget? trailing;

  /// Optional action shown left of the role chip (e.g. the lab inbox's cosmetic
  /// notification bell, UI-SPEC composition ①). Null for every existing role
  /// home — purely additive.
  ///
  /// It travels with the role chip, so on a narrow header the two flow together
  /// onto a second line rather than eating into the greeting. Keep it
  /// icon-scale: it is the one non-flex sibling in the cluster.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = shellReduceMotion(context);

    // Gradient ends per brightness. Light: primary → primaryDark. Dark: a calm
    // deep-teal pair derived from the dark primaryDark token (NOT the loud
    // dark-primary). Reduced-motion / low-end: flat primary surface.
    final Color start;
    final Color end;
    if (colors.primary == AppColorTokens.lagoonAccent) {
      start = AppColorTokens.lagoonSurface;
      end = AppColorTokens.lagoonBackground;
    } else if (colors.primary == AppColorTokens.paperInk) {
      start = AppColorTokens.paperInk;
      end = AppColorTokens.lagoonSurface;
    } else if (isDark) {
      start = AppColorTokens.skyDarkPrimaryDark;
      end = AppColorTokens.skyDarkBackground;
    } else {
      start = colors.primary; // skyPrimary (variant-aware)
      end = AppColorTokens.skyPrimaryDark;
    }

    // White-on-teal foreground (≈5:1, DESIGN-SYSTEM §2.1). In dark the deep-teal
    // gradient is dark enough that white text stays AA.
    const onHero = AppColorTokens.white;

    // App-bar rule (UI-SPEC 🔒): the reduced-motion FLAT fallback must use the
    // gradient START (deep chrome `skyDarkPrimaryDark` in dark / `skyPrimary`
    // in light) — NOT `colors.primary`, which in dark is the bright cyan
    // `skyDarkPrimary #46C2D6` (a forbidden loud top-slab that also fails white-
    // text contrast). Cyan stays reserved for accents/active-nav (03-09 sweep).
    final decoration = reduceMotion
        ? BoxDecoration(color: start)
        : BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [start, end],
            ),
          );

    return Container(
      width: double.infinity,
      decoration: decoration,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            dimens.lg,
            dimens.lg,
            dimens.lg,
            dimens.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // A Wrap, NOT a Row. In a Row the trailing cluster is non-flex, so
              // RenderFlex lays it out at its natural width FIRST and the
              // `Expanded` greeting divides only what is left — measured at
              // ~189dp on a 360dp device, which breaks an ordinary long name
              // MID-WORD once the system text scale rises (the local-part
              // derivation at [shellDisplayNameFromEmail] yields single
              // unbreakable tokens like "Abdulrehmankhan").
              //
              // A Wrap gives the greeting the FULL width whenever it needs it
              // and flows the cluster to a second run instead of starving it,
              // while `spaceBetween` keeps the familiar greeting-left /
              // chip-right line whenever both do fit. Same reasoning as
              // `AppointmentStatusChip`, which is a Wrap so two tags sit side by
              // side when there is room and stack when there is not.
              //
              // The `SizedBox` is load-bearing: a Wrap shrinks to its widest run
              // under loose constraints, and `spaceBetween` has no free space to
              // distribute unless the Wrap itself spans the header.
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: dimens.sm,
                  runSpacing: dimens.sm,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppColorTokens.white.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(dimens.radiusSm),
                          ),
                          child: const WumiLogo.mark(height: 20),
                        ),
                        SizedBox(width: dimens.sm),
                        Flexible(
                          child: Text(
                            greeting,
                            style: Theme.of(
                              context,
                            ).textTheme.titleLarge?.copyWith(color: onHero),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (action != null) ...[
                          action!,
                          SizedBox(width: dimens.sm),
                        ],
                        // Flexible so the chip is bounded by what the action
                        // leaves rather than taking its natural width and
                        // overflowing the run (status_pill.dart's shape).
                        Flexible(child: _HeroRoleChip(label: roleLabel)),
                      ],
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[SizedBox(height: dimens.lg), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

/// A translucent role chip shown on the glass header (on-hero contrast).
class _HeroRoleChip extends StatelessWidget {
  const _HeroRoleChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs,
      ),
      decoration: BoxDecoration(
        // A faint frosted accent over the gradient (kept AA via white text).
        color: AppColorTokens.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Flexible + ellipsis, the status_pill.dart shape. A bare Text inside
          // a Container that a Row hands unbounded main-axis constraints takes
          // its NATURAL width and overflows the run instead of shrinking — real
          // exposure for a longer localized role noun (the app targets Urdu/RTL)
          // at a raised text scale. The role noun is a short fixed label, so an
          // ellipsis is the correct last resort here; identity content elsewhere
          // wraps instead.
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: AppColorTokens.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The patient health-card SUMMARY panel shown inside [ShellGlassHeader.trailing].
///
/// Plan 06 (REC-04/AUTH-06, D2-19/20) — REPLACES the Phase-1 "App ID ····"
/// placeholder with the real `app_id` + a real QR encoding the opaque
/// `card_token` (fix-everywhere, ENGINEERING.md §2.8 — the OTHER placeholder half
/// is the full `/health-card` screen, `health_card_screen.dart`, fixed
/// alongside this widget). Before an identity is set, the panel shows a
/// calm "not set up yet" affordance rather than a placeholder value.
class HealthCardSummaryPanel extends ConsumerWidget {
  const HealthCardSummaryPanel({super.key, required this.displayName});

  /// The user's display name (derived from the login email local-part in Phase 1).
  final String displayName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    const onHero = AppColorTokens.white;

    final identity = ref.watch(patientIdentityProvider).value?.identity;
    final cardToken = identity?.cardToken;
    final appId = identity?.appId;

    // The whole panel opens the full health card (DF-62 — was a dead Container
    // with no onTap; founder on-device 2026-07-10). Mirrors the quick-action
    // tile's Material(transparency)+InkWell; the /health-card route already exists.
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(dimens.radiusLg),
          onTap: () => context.push(RouteNames.healthCard),
          child: Container(
            width: double.infinity,
            padding: EdgeInsetsDirectional.all(dimens.md),
            decoration: BoxDecoration(
              color: AppColorTokens.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(dimens.radiusLg),
              border: Border.all(
                color: AppColorTokens.white.withValues(alpha: 0.22),
              ),
            ),
            child: Row(
              children: [
                // The real QR (encodes ONLY the opaque card_token, REC-04) on a
                // flat white legible tile (floor rule) — replaces the QR-glyph
                // placeholder. Before an identity exists, keeps the neutral glyph.
                Container(
                  padding: EdgeInsetsDirectional.all(dimens.sm),
                  decoration: BoxDecoration(
                    color: cardToken == null
                        ? AppColorTokens.white.withValues(alpha: 0.20)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(dimens.radiusMd),
                  ),
                  child: cardToken == null
                      ? const Icon(Symbols.qr_code_2, size: 40, color: onHero)
                      : QrImageView(
                          key: ValueKey<String>(cardToken),
                          data: cardToken,
                          size: 40,
                          backgroundColor: Colors.white,
                          semanticsLabel: l10n.healthCardQrSemanticsLabel,
                        ),
                ),
                SizedBox(width: dimens.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Neither line is truncated: the name and the App-ID are
                      // the panel's whole payload — the two facts a patient
                      // holds this card up to prove — and an ellipsised
                      // identifier is worse than a two-line one. The panel is a
                      // `mainAxisSize.min` Column in the header, so it grows.
                      Text(
                        displayName,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: onHero,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      SizedBox(height: dimens.xs),
                      Text(
                        appId ?? l10n.healthCardEmptyTitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: onHero.withValues(alpha: 0.85),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A single Treatment-B stat tile showing a label + an honest "0" placeholder.
///
/// No data exists in Phase 1, so every tile reads "0" (ENGINEERING.md §2.1 — honest
/// empty placeholder, never fake data).
class ShellStatTile extends StatelessWidget {
  const ShellStatTile({super.key, required this.label, this.value = '0'});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        side: BorderSide(color: colors.border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: dimens.sm,
          vertical: dimens.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: dimens.xs),
            // NOT truncated. The label is what gives the number above it its
            // meaning, and three equal-thirds tiles leave only ~86dp of text on
            // a 360dp handset — the clinician worklist's "Patients seen today"
            // (~89dp) and "Draft encounters" (~93dp) both ellipsised there while
            // fitting on the 411dp emulator, which is exactly the blind spot
            // that let it ship. [ShellStatRow] wraps the row in `IntrinsicHeight`
            // with `CrossAxisAlignment.stretch`, so a second line simply makes
            // all the tiles equally taller.
            Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// A row of [ShellStatTile]s (equal-width).
class ShellStatRow extends StatelessWidget {
  const ShellStatRow({super.key, required this.tiles});

  final List<ShellStatTile> tiles;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final children = <Widget>[];
    for (var i = 0; i < tiles.length; i++) {
      if (i > 0) children.add(SizedBox(width: dimens.sm));
      children.add(Expanded(child: tiles[i]));
    }
    // Wrap in IntrinsicHeight so CrossAxisAlignment.stretch has a BOUNDED height
    // to stretch to. Inside the role-home SingleChildScrollView the row's vertical
    // extent is otherwise unbounded, and stretching to it throws
    // "BoxConstraints forces an infinite height" (blanks the whole body).
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// The role-home primary placeholder card (Treatment B) — a titled card with a
/// few subtle skeleton lines + a forward-looking helper. Honest empty state
/// (UI-SPEC 6.1 — the empty state is the primary body this phase).
class ShellPrimaryCard extends StatelessWidget {
  const ShellPrimaryCard({
    super.key,
    required this.title,
    required this.helper,
    this.skeletonLines = 3,
  });

  final String title;
  final String helper;
  final int skeletonLines;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            SizedBox(height: dimens.md),
            // Subtle skeleton lines — purely decorative placeholder, never data.
            for (var i = 0; i < skeletonLines; i++) ...[
              if (i > 0) SizedBox(height: dimens.sm),
              _SkeletonLine(
                widthFactor: i.isEven ? 1.0 : 0.66,
                color: colors.accentSoft,
                radius: dimens.radiusSm,
              ),
            ],
            SizedBox(height: dimens.md),
            Text(
              helper,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonLine extends StatelessWidget {
  const _SkeletonLine({
    required this.widthFactor,
    required this.color,
    required this.radius,
  });

  final double widthFactor;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: Container(
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
      ),
    );
  }
}

/// A quick-action card: icon tile + label + a small "Soon" pill.
///
/// NON-functional placeholder (ENGINEERING.md §2.1): tapping shows a brief
/// "Coming soon" SnackBar via [onComingSoon]. Pass [onTap] instead ONLY for an
/// action that is genuinely wired (e.g. admin "Manage users" → the real Plan 06
/// list); when [onTap] is supplied the "Soon" pill is hidden.
class ShellQuickActionCard extends StatelessWidget {
  const ShellQuickActionCard({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;

  /// When non-null, the card is a real action and the "Soon" pill is hidden.
  /// When null, the card is a placeholder that shows the "Coming soon" SnackBar.
  final VoidCallback? onTap;

  void _comingSoon(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.shellComingSoon)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final isPlaceholder = onTap == null;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        onTap: onTap ?? () => _comingSoon(context),
        child: Padding(
          // 48dp+ tap target via the icon tile + padding.
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // A Wrap, not a `spaceBetween` Row. Both children are non-flex, so
              // in a Row they are laid out at their natural width and simply
              // overflow a cell that cannot grow: measured at 2.0 system text
              // scale, the 40dp icon tile plus the "Soon" pill overflowed the
              // ~120dp cell by 26px. In a Wrap the pill drops below the tile
              // instead, and the card (no longer pinned to a fixed aspect ratio)
              // grows to hold it. With one child, or with both fitting, the
              // layout is exactly what the Row produced.
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: dimens.sm,
                  runSpacing: dimens.sm,
                  children: [
                    Container(
                      padding: EdgeInsetsDirectional.all(dimens.sm),
                      decoration: BoxDecoration(
                        color: colors.accentSoft,
                        borderRadius: BorderRadius.circular(dimens.radiusSm),
                      ),
                      child: Icon(icon, size: 24, color: colors.primary),
                    ),
                    if (isPlaceholder) SoonPill(label: l10n.shellSoonPill),
                  ],
                ),
              ),
              SizedBox(height: dimens.sm),
              // NOT truncated. The label IS the affordance — it is the only text
              // on the card and there is no second copy of it on screen — so a
              // clipped one leaves the user guessing what the tile does.
              // "Book appointment" (~125dp) exceeded the ~118dp cell on a 360dp
              // handset and rendered "Book appointmen…", while fitting on the
              // 411dp emulator. [ShellQuickActionGrid] no longer pins the cell
              // height to a fixed aspect ratio, so the wrapped line has room.
              Text(label, style: Theme.of(context).textTheme.labelLarge),
            ],
          ),
        ),
      ),
    );
  }
}

// "Soon" pill: now the shared [SoonPill] (core/widgets/soon_pill.dart). The
// private `_SoonPill` it replaces was byte-identical to the pharmacist inbox's
// `_ComingLaterChip` — two names, one widget, so no name-based sweep paired them.

/// A 2-column grid of [ShellQuickActionCard]s.
///
/// Two `Expanded` cells per row inside an [IntrinsicHeight], NOT a
/// `GridView.count`. A grid derives each cell's HEIGHT from its width via
/// `childAspectRatio`, which makes the cell height a function of the device
/// width and of nothing else — so a label that wraps to a second line, or any
/// raised system text scale, overflows a box that cannot grow. (At the shipped
/// 1.7 the cells were ~89dp tall on a 360dp handset against ~100dp of content,
/// and only the 411dp emulator's ~104dp hid it.)
///
/// `IntrinsicHeight` + `CrossAxisAlignment.stretch` is the same technique
/// [ShellStatRow] uses: the row is exactly as tall as its tallest card and both
/// cards match it, so the cards stay a tidy grid while the content decides the
/// height. An odd final card keeps its half-width cell.
class ShellQuickActionGrid extends StatelessWidget {
  const ShellQuickActionGrid({super.key, required this.cards});

  final List<ShellQuickActionCard> cards;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final rows = <Widget>[];
    for (var i = 0; i < cards.length; i += 2) {
      if (i > 0) rows.add(SizedBox(height: dimens.sm));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[i]),
              SizedBox(width: dimens.sm),
              // A lone trailing card keeps the left half rather than stretching
              // across the row — the grid's own behaviour.
              if (i + 1 < cards.length)
                Expanded(child: cards[i + 1])
              else
                const Expanded(child: SizedBox.shrink()),
            ],
          ),
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}

/// A generic empty-state body for non-home role-shell tabs (UI-SPEC 6.1 / P2).
///
/// Honest placeholder: a neutral icon + title + forward-looking body. Used by the
/// role-shell tab branches whose real content lands in a later phase.
class ShellTabPlaceholder extends StatelessWidget {
  const ShellTabPlaceholder({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Center(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: colors.textSecondary),
            SizedBox(height: dimens.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            Text(
              body,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// A single NavigationBar destination descriptor for a role shell.
class ShellDestination {
  const ShellDestination({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

/// Builds the [Scaffold] + Material 3 [NavigationBar] wrapper shared by every
/// role shell.
///
/// [shell] is GoRouter's [StatefulNavigationShell]; the NavigationBar drives
/// `shell.goBranch(index)` (preserving each tab's state via the underlying
/// `indexedStack`). The bar is themed centrally (`navigationBarTheme` in
/// app_theme.dart) to the DESIGN-SYSTEM §5 tokens — surface bg, selected
/// `primary`, unselected `textSecondary` — so no inline Theme/colors are needed
/// here. Labels are always visible (≥48 dp targets, RTL-mirrored).
class RoleNavScaffold extends StatelessWidget {
  const RoleNavScaffold({
    super.key,
    required this.shell,
    required this.destinations,
  });

  final StatefulNavigationShell shell;
  final List<ShellDestination> destinations;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (index) => shell.goBranch(
          index,
          // Re-tapping the active branch returns it to its initial location.
          initialLocation: index == shell.currentIndex,
        ),
        destinations: [
          for (final d in destinations)
            NavigationDestination(icon: Icon(d.icon), label: d.label),
        ],
      ),
    );
  }
}

/// Derives a friendly first-name-ish display string from a login email.
///
/// Phase 1 has no profile name field on [AppUser]; we use the email local-part
/// (before `@`, before any `.`/`_`), title-cased. Falls back to a neutral label
/// when the email is empty. This is a cosmetic greeting only.
String shellDisplayNameFromEmail(String email, {required String fallback}) {
  if (email.isEmpty) return fallback;
  final local = email.split('@').first;
  final firstToken = local.split(RegExp(r'[._-]')).first;
  if (firstToken.isEmpty) return fallback;
  return firstToken[0].toUpperCase() + firstToken.substring(1);
}
