import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/theme/app_color_tokens.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../admin/presentation/widgets/role_label.dart';
import '../domain/provider_badge.dart';
import '../providers/provider_badge_provider.dart';

/// The provider-badge QR screen (UI-SPEC §4, DF-45 / D4-06) — Treatment
/// **C · Glass Sky**, the "boarding pass" composition (like the patient health
/// card, P6). Renders the caller's OPAQUE badge token (carries NO PHI) as a QR a
/// PATIENT scans to share their record with this provider; the grant itself goes
/// through the standard Phase-2 consent flow (the patient-side scan screen).
///
/// The badge token has a named home column on `practitioners.badge_token`
/// (…0066); "Regenerate badge" rotates it (`api_regenerate_provider_badge_token`,
/// rate-limited) so a copied/compromised badge stops resolving.
class ProviderBadgeScreen extends ConsumerWidget {
  const ProviderBadgeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(providerBadgeProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.providerBadgeTitle)),
      body: SafeArea(
        child: asyncState.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => _ProviderBadgeError(l10n: l10n, ref: ref),
          data: (state) => state.badge == null
              ? _ProviderBadgeError(l10n: l10n, ref: ref)
              : _ProviderBadgeBody(badge: state.badge!, saving: state.saving),
        ),
      ),
    );
  }
}

/// The P2 problem+fix error state — never a dead end (message + Retry).
class _ProviderBadgeError extends StatelessWidget {
  const _ProviderBadgeError({required this.l10n, required this.ref});

  final AppLocalizations l10n;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.error_outline, size: 48, color: colors.labCritical),
            SizedBox(height: dimens.lg),
            Text(
              l10n.providerBadgeError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
            ),
            SizedBox(height: dimens.lg),
            OutlinedButton.icon(
              onPressed: () => ref.invalidate(providerBadgeProvider),
              icon: const Icon(Symbols.refresh, size: 20),
              label: Text(l10n.providerBadgeRetry),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Glass-Sky "boarding pass" badge body.
class _ProviderBadgeBody extends ConsumerWidget {
  const _ProviderBadgeBody({required this.badge, required this.saving});

  final ProviderBadge badge;
  final bool saving;

  Future<void> _confirmRegenerate(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.providerBadgeRegenerateConfirmTitle),
        content: Text(l10n.providerBadgeRegenerateConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.providerBadgeCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.providerBadgeRegenerateCta,
              style: TextStyle(color: colors.labCritical),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    await ref.read(providerBadgeProvider.notifier).regenerate(
          errorMessage: l10n.providerBadgeRegenerateError,
          rateLimitedMessage: l10n.providerBadgeRegenerateRateLimited,
        );

    if (!context.mounted) return;
    final actionError = ref.read(providerBadgeProvider).value?.actionError;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(actionError ?? l10n.providerBadgeRegenerateSuccess),
      ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    // App-bar / hero rule (UI-SPEC 🔒): the DEEP chrome gradient, never the bright
    // dark-mode cyan; the reduced-motion flat fallback uses the gradient START.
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

    final decoration = reduceMotion
        ? BoxDecoration(color: start)
        : BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [start, end],
            ),
          );

    final roleFacility = [
      if (badge.role != null && badge.role!.isNotEmpty)
        roleLabel(l10n, badge.role!),
      if (badge.facilityName != null && badge.facilityName!.isNotEmpty)
        badge.facilityName!,
    ].join(' · ');

    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.all(dimens.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: decoration.copyWith(
              borderRadius: BorderRadius.circular(dimens.radiusXl),
            ),
            padding: EdgeInsetsDirectional.all(dimens.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // ── Identity zone ────────────────────────────────────────
                Image.asset(
                  'assets/brand/wumi-health-primary.png',
                  height: 40,
                  fit: BoxFit.contain,
                  semanticLabel: 'Wumi Health',
                ),
                SizedBox(height: dimens.lg),
                if (badge.label != null && badge.label!.isNotEmpty)
                  Text(
                    badge.label!,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          color: onHero,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                if (roleFacility.isNotEmpty) ...[
                  SizedBox(height: dimens.xs),
                  Text(
                    roleFacility,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: onHero.withValues(alpha: 0.9),
                        ),
                  ),
                ],
                SizedBox(height: dimens.md),
                Text(
                  l10n.providerBadgeInstruction,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: onHero.withValues(alpha: 0.9),
                      ),
                ),
                SizedBox(height: dimens.lg),

                // ── Perforation tear-line ────────────────────────────────
                _PerforationLine(color: onHero.withValues(alpha: 0.3)),
                SizedBox(height: dimens.lg),

                // ── QR stub — flat white legible tile (floor rule) ───────
                Center(
                  child: Container(
                    padding: EdgeInsetsDirectional.all(dimens.md),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(dimens.radiusLg),
                    ),
                    child: saving
                        ? const SizedBox(
                            width: 180,
                            height: 180,
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : QrImageView(
                            key: ValueKey<String>(badge.badgeToken),
                            data: badge.badgeToken,
                            size: 180,
                            backgroundColor: Colors.white,
                            semanticsLabel: l10n.providerBadgeQrSemanticsLabel,
                          ),
                  ),
                ),
                SizedBox(height: dimens.md),

                // ── Text-equivalent badge code (a11y) ────────────────────
                Text(
                  l10n.providerBadgeCodeLabel,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: onHero.withValues(alpha: 0.75),
                      ),
                ),
                SizedBox(height: dimens.xs / 2),
                Semantics(
                  label: '${l10n.providerBadgeCodeLabel}: ${badge.badgeToken}',
                  child: ExcludeSemantics(
                    child: Text(
                      badge.badgeToken,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: onHero,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            fontFamilyFallback: const ['monospace'],
                          ),
                    ),
                  ),
                ),
                SizedBox(height: dimens.md),

                // ── Privacy reassurance line ──────────────────────────────
                Text(
                  l10n.providerBadgeReassurance,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: onHero.withValues(alpha: 0.85),
                      ),
                ),
              ],
            ),
          ),
          SizedBox(height: dimens.lg),

          // ── Regenerate badge action ───────────────────────────────────
          OutlinedButton.icon(
            onPressed: saving ? null : () => _confirmRegenerate(context, ref),
            icon: const Icon(Symbols.refresh, size: 20),
            label: Text(l10n.providerBadgeRegenerateCta),
          ),
        ],
      ),
    );
  }
}

/// A dashed perforation tear-line separating the identity zone from the QR stub
/// (the "boarding pass" composition — mirrors the health card).
class _PerforationLine extends StatelessWidget {
  const _PerforationLine({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          const dashWidth = 6.0;
          const dashSpace = 4.0;
          final dashCount =
              (constraints.maxWidth / (dashWidth + dashSpace)).floor();
          return Flex(
            direction: Axis.horizontal,
            children: List.generate(
              dashCount,
              (_) => SizedBox(
                width: dashWidth,
                height: 1,
                child: DecoratedBox(decoration: BoxDecoration(color: color)),
              ),
            ).expand((w) => [w, const SizedBox(width: dashSpace)]).toList(),
          );
        },
      ),
    );
  }
}
