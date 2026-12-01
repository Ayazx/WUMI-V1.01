import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_color_tokens.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/wumi_logo.dart';
import '../../../l10n/app_localizations.dart';
import '../../patient/domain/patient_identity.dart';
import '../../patient/providers/patient_identity_provider.dart';
import '../../reports/data/pdf_export_service.dart';

/// The real digital health card (Plan 06 §A2, D2-19/20/03/04) — Treatment
/// **C · Glass Sky**, the LOCKED "boarding pass" composition (02-UI-SPEC.md).
///
/// REPLACES the Phase-1 `Symbols.qr_code_2` placeholder screen (fix-everywhere,
/// ENGINEERING.md §2.8 — the OTHER placeholder half lives in
/// `HealthCardSummaryPanel`, `lib/features/shell/widgets/shell_widgets.dart`,
/// fixed alongside this file). Renders from [patientIdentityProvider] (the
/// caller's own cached identity — no network call needed to DISPLAY the card,
/// D2-20); "Regenerate card" calls `api_regenerate_card_token` (D2-04) so a
/// lost/compromised printed card stops resolving.
///
/// Documented-not-present (D2-20 — never improvised): NO patient photo
/// (DF-41, Phase 3) and NOT printable (DF-42, Phase 3). The QR **read** side
/// (`mobile_scanner`) is Phase 4 — this screen only GENERATES the QR.
class HealthCardScreen extends ConsumerWidget {
  const HealthCardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(patientIdentityProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.healthCardTitle)),
      body: SafeArea(
        child: asyncState.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(child: Text(l10n.identitySaveError)),
          data: (state) => state.identity == null
              ? _HealthCardEmptyState(l10n: l10n)
              : _HealthCardBody(identity: state.identity!, saving: state.saving),
        ),
      ),
    );
  }
}

/// Treatment B empty-state host (before identity is set) — hosts the §A1
/// soft-prompt CTA rather than a blank/broken card (D2-21).
class _HealthCardEmptyState extends StatelessWidget {
  const _HealthCardEmptyState({required this.l10n});

  final AppLocalizations l10n;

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
            Icon(Symbols.qr_code_2, size: 64, color: colors.primary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.healthCardEmptyTitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            Text(
              l10n.healthCardEmptyBody,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
            ),
            SizedBox(height: dimens.lg),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: () => context.go(RouteNames.identityCapture),
                child: Text(l10n.healthCardEmptyCta),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The real Glass-Sky "boarding pass" card body (identity set).
class _HealthCardBody extends ConsumerWidget {
  const _HealthCardBody({required this.identity, required this.saving});

  final PatientIdentity identity;
  final bool saving;

  Future<void> _confirmRegenerate(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.healthCardRegenerateConfirmTitle),
        content: Text(l10n.healthCardRegenerateConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.healthCardCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.healthCardRegenerateCta,
              style: TextStyle(color: colors.labCritical),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    await ref
        .read(patientIdentityProvider.notifier)
        .regenerateCard(errorMessage: l10n.healthCardRegenerateError);

    if (!context.mounted) return;
    final refreshedError = ref.read(patientIdentityProvider).value?.saveError;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(refreshedError ?? l10n.healthCardRegenerateSuccess),
      ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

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

    final fullName = [identity.givenName, identity.familyName]
        .where((s) => s != null && s.isNotEmpty)
        .join(' ');
    final dobGender = _dobGenderCaption(identity);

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
                Row(
                  children: [
                    Container(
                      padding: EdgeInsetsDirectional.all(dimens.xs),
                      decoration: BoxDecoration(
                        color: AppColorTokens.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(dimens.radiusSm),
                      ),
                      child: const WumiLogo.mark(height: 28),
                    ),
                    SizedBox(width: dimens.sm),
                    Flexible(
                      child: Text(
                        l10n.healthCardTitle,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: onHero,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4,
                            ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: dimens.lg),
                if (fullName.isNotEmpty)
                  Text(
                    fullName,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          color: onHero,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                if (dobGender.isNotEmpty) ...[
                  SizedBox(height: dimens.xs),
                  Text(
                    dobGender,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: onHero.withValues(alpha: 0.9),
                        ),
                  ),
                ],
                SizedBox(height: dimens.md),
                Text(
                  l10n.healthCardAppIdLabel,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: onHero.withValues(alpha: 0.75),
                      ),
                ),
                Semantics(
                  label: '${l10n.healthCardAppIdLabel}: ${identity.appId}',
                  child: ExcludeSemantics(
                    child: Text(
                      identity.appId,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: onHero,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            letterSpacing: 2,
                          ),
                    ),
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
                            key: ValueKey<String>(identity.cardToken),
                            data: identity.cardToken,
                            size: 180,
                            backgroundColor: Colors.white,
                            semanticsLabel: l10n.healthCardQrSemanticsLabel,
                          ),
                  ),
                ),
                SizedBox(height: dimens.md),

                // ── "Available offline" pill ─────────────────────────────
                Center(
                  child: Container(
                    padding: EdgeInsetsDirectional.symmetric(
                      horizontal: dimens.sm,
                      vertical: dimens.xs,
                    ),
                    decoration: BoxDecoration(
                      color: onHero.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(dimens.radiusSm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Symbols.cloud_off, size: 14, color: onHero),
                        SizedBox(width: dimens.xs / 2),
                        Text(
                          l10n.healthCardOfflinePill,
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: onHero,
                                  ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: dimens.md),

                // ── Privacy reassurance line ──────────────────────────────
                Text(
                  l10n.healthCardPrivacyLine,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: onHero.withValues(alpha: 0.85),
                      ),
                ),
              ],
            ),
          ),
          SizedBox(height: dimens.lg),

          // ── Save card as PDF action (DF-42, Plan 03-06) ───────────────
          // Exports the card to a printable/shareable PDF via printing/pdf
          // (the corporate logo on the document surface). Real generation.
          OutlinedButton.icon(
            onPressed: saving ? null : () => _exportPdf(context),
            icon: const Icon(Symbols.picture_as_pdf, size: 20),
            label: Text(l10n.reportsSaveCardPdf),
          ),
          SizedBox(height: dimens.sm),

          // ── Regenerate card action ────────────────────────────────────
          OutlinedButton.icon(
            onPressed: saving ? null : () => _confirmRegenerate(context, ref),
            icon: const Icon(Symbols.refresh, size: 20),
            label: Text(l10n.healthCardRegenerateCta),
          ),
        ],
      ),
    );
  }

  /// Exports the health-card PDF (DF-42) via the shared [PdfExportService] and
  /// opens the OS share/print sheet. On failure shows the calm export-error copy.
  Future<void> _exportPdf(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await const PdfExportService().exportHealthCard(identity);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.reportsExportError)));
      }
    }
  }

  String _dobGenderCaption(PatientIdentity identity) {
    final parts = <String>[];
    if (identity.birthDate != null) {
      parts.add(_formatDob(identity.birthDate!));
    }
    if (identity.gender != null && identity.gender!.isNotEmpty) {
      parts.add(identity.gender!);
    }
    return parts.join(' · ');
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// `d MMM yyyy` (e.g. "14 Mar 1990") — never hand-formatted differently
  /// elsewhere (UI-CONVENTIONS §3.3 / 02-UI-SPEC Note 2).
  String _formatDob(DateTime date) =>
      '${date.day} ${_months[date.month - 1]} ${date.year}';
}

/// A dashed perforation tear-line separating the identity zone from the QR
/// stub (the "boarding pass" Locked Composition).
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
