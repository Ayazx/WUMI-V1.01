import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/consent_grant.dart';
import '../providers/consent_list_provider.dart';
import 'grant_access_sheet.dart';

/// The consent grant/revoke list (Plan 06 §A3, CONSENT-01/02) — Treatment
/// **B · Warm Depth**, the LOCKED "grouped-by-status + airy cards" composition
/// (02-UI-SPEC.md). Sections: Pending requests / Active / Revoked & expired.
///
/// This screen is the COSMETIC surface over the Plan-03 RLS-enforced consent
/// (AUTHZ-05/CONSENT-03) — a revoke takes effect at the DB immediately via
/// `api_revoke_consent`; the UI is never the security boundary. Per-single-
/// record grants are OUT of scope (D2-12) — the grant flow only offers
/// whole-record or category-level scope.
class ConsentListScreen extends ConsumerWidget {
  const ConsentListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(consentListProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.consentListTitle)),
      body: SafeArea(
        child: asyncState.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => Center(child: Text(l10n.consentActionError)),
          data: (state) => _ConsentListBody(state: state),
        ),
      ),
    );
  }
}

class _ConsentListBody extends ConsumerWidget {
  const _ConsentListBody({required this.state});

  final ConsentListState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    if (state.grants.isEmpty) {
      return _ConsentEmptyState(l10n: l10n);
    }

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.lg),
      children: [
        if (state.actionError != null) ...[
          InlineBanner(message: state.actionError!, isError: true),
          SizedBox(height: dimens.md),
        ],
        if (state.queuedOffline) ...[
          InlineBanner(message: l10n.consentOfflineQueued),
          SizedBox(height: dimens.md),
        ],
        // Patient-initiated grant entry point (Plans 02-10/02-11 — the CR-02
        // gap closure): opens GrantAccessSheet, which resolves a REAL
        // grantee via the api_search_consent_grantees directory before
        // api_grant_consent is ever called. Rendered in BOTH the populated
        // list and _ConsentEmptyState (fix-everywhere, ENGINEERING.md §2.8).
        _GrantAccessCta(l10n: l10n),
        SizedBox(height: dimens.sm),
        _ScanBadgeCta(l10n: l10n),
        SizedBox(height: dimens.lg),
        if (state.pending.isNotEmpty) ...[
          Text(
            l10n.consentSectionPending,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...state.pending.map(
            (g) => Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: _ConsentCard(grant: g),
            ),
          ),
          SizedBox(height: dimens.lg),
        ],
        if (state.active.isNotEmpty) ...[
          Text(
            l10n.consentSectionActive,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...state.active.map(
            (g) => Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: _ConsentCard(grant: g),
            ),
          ),
          SizedBox(height: dimens.lg),
        ],
        if (state.revokedOrExpired.isNotEmpty) ...[
          Text(
            l10n.consentSectionRevoked,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          ...state.revokedOrExpired.map(
            (g) => Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: _ConsentCard(grant: g),
            ),
          ),
          SizedBox(height: dimens.lg),
        ],
        // Audit-reassurance footer (P5) — the history VIEW itself is Phase 3/P7.
        Row(
          children: [
            Icon(Symbols.shield, size: 16, color: colors.textSecondary),
            SizedBox(width: dimens.xs),
            Expanded(
              child: Text(
                l10n.consentAuditFooter,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ConsentEmptyState extends ConsumerWidget {
  const _ConsentEmptyState({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.shield, size: 64, color: colors.primary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.consentEmptyTitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            Text(
              l10n.consentEmptyBody,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
            SizedBox(height: dimens.lg),
            // The locked §A3 empty-state CTA — the SAME grant entry point as
            // the populated list (fix-everywhere, ENGINEERING.md §2.8).
            _GrantAccessCta(l10n: l10n),
            SizedBox(height: dimens.sm),
            _ScanBadgeCta(l10n: l10n),
          ],
        ),
      ),
    );
  }
}

/// The patient-initiated "Grant access" CTA (Plans 02-10/02-11 — the CR-02
/// gap closure). One shared widget so the populated list and the empty state
/// can never drift apart (ENGINEERING.md §2.8): opens [GrantAccessSheet], whose
/// target step resolves a REAL grantee through the Plan-10 directory before
/// `api_grant_consent` is ever called — free text is never submittable.
class _GrantAccessCta extends StatelessWidget {
  const _GrantAccessCta({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52, // locked 52 dp primary CTA
      child: FilledButton.icon(
        onPressed: () => GrantAccessSheet.show(context),
        icon: const Icon(Symbols.person_add),
        label: Text(l10n.consentGrantCta),
      ),
    );
  }
}

/// The DF-45 alternative to directory search: scan a provider's badge QR to
/// grant them access. Routes to the patient-side scan screen, which resolves the
/// badge and reuses the SAME `api_grant_consent` flow (no forked grant path).
/// One shared widget so the populated list + empty state never drift.
class _ScanBadgeCta extends StatelessWidget {
  const _ScanBadgeCta({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: OutlinedButton.icon(
        onPressed: () => context.push(RouteNames.patientScanProviderBadge),
        icon: const Icon(Symbols.qr_code_scanner),
        label: Text(l10n.consentScanProviderBadgeCta),
      ),
    );
  }
}

/// A single Warm-Depth grant card (avatar initials, name, description, scope
/// chips, expiry caption, a color+icon+text status pill, and the per-status
/// actions — Revoke for active/pending patient-initiated grants, Approve/Deny
/// for a provider-initiated pending request).
class _ConsentCard extends ConsumerWidget {
  const _ConsentCard({required this.grant});

  final ConsentGrant grant;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final label = grant.granteeLabel ?? l10n.consentUnnamedGrantee;
    final scopeLabel = _scopeLabel(l10n, grant);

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
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: colors.accentSoft,
                  child: Text(
                    _initials(label),
                    style: Theme.of(
                      context,
                    ).textTheme.labelLarge?.copyWith(color: colors.primary),
                  ),
                ),
                SizedBox(width: dimens.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      SizedBox(height: dimens.xs / 2),
                      Text(
                        grant.isProviderRequest
                            ? l10n.consentProviderRequestLabel(
                                label,
                                scopeLabel,
                              )
                            : scopeLabel,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: dimens.sm),
            // The status pill is grant METADATA, not a header control, so it
            // sits with the scope chip rather than beside the identity column.
            // As a non-flex sibling of the `Expanded` it was served its ~73dp
            // intrinsic width first and left the grantee name ~151dp of the
            // card's 280dp — a cramped column that re-wrapped verbose request
            // copy to 4–5 lines. Here it costs the name nothing.
            Wrap(
              spacing: dimens.xs,
              runSpacing: dimens.xs,
              children: [
                _StatusPill(status: grant.effectiveStatus),
                _ScopeChip(grant: grant, l10n: l10n),
              ],
            ),
            if (grant.expiresAt != null) ...[
              SizedBox(height: dimens.xs),
              Row(
                children: [
                  Icon(Symbols.schedule, size: 14, color: colors.textSecondary),
                  SizedBox(width: dimens.xs / 2),
                  Text(
                    _formatExpiry(grant.expiresAt!),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(height: dimens.sm),
            if (grant.isProviderRequest &&
                grant.effectiveStatus == ConsentStatus.pending)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => _deny(context, ref, grant),
                    child: Text(l10n.consentDenyCta),
                  ),
                  SizedBox(width: dimens.sm),
                  FilledButton(
                    onPressed: () => _approve(context, ref, grant),
                    child: Text(l10n.consentApproveCta),
                  ),
                ],
              )
            else if (grant.effectiveStatus == ConsentStatus.active ||
                grant.effectiveStatus == ConsentStatus.pending)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => _confirmRevoke(context, ref, grant, label),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.labCritical,
                  ),
                  child: Text(l10n.consentRevokeCta),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _initials(String label) {
    final parts = label.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
    final letters = parts.take(2).map((s) => s[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }

  String _scopeLabel(AppLocalizations l10n, ConsentGrant grant) {
    if (grant.scope == ConsentScope.whole) return l10n.consentScopeWhole;
    return switch (grant.category) {
      ConsentCategory.labs => l10n.consentCategoryLabs,
      ConsentCategory.prescriptions => l10n.consentCategoryPrescriptions,
      ConsentCategory.encounters => l10n.consentCategoryEncounters,
      ConsentCategory.imaging => l10n.consentCategoryImaging,
      null => l10n.consentScopeWhole,
    };
  }

  String _formatExpiry(DateTime date) =>
      '${date.day}/${date.month}/${date.year}';

  Future<void> _confirmRevoke(
    BuildContext context,
    WidgetRef ref,
    ConsentGrant grant,
    String label,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.consentRevokeConfirmTitle(label)),
        content: Text(l10n.consentRevokeConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.healthCardCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.consentRevokeCta,
              style: TextStyle(color: colors.labCritical),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    await ref
        .read(consentListProvider.notifier)
        .revoke(consentId: grant.id, errorMessage: l10n.consentActionError);
  }

  Future<void> _approve(
    BuildContext context,
    WidgetRef ref,
    ConsentGrant grant,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    await ref
        .read(consentListProvider.notifier)
        .approveRequest(request: grant, errorMessage: l10n.consentActionError);
  }

  Future<void> _deny(
    BuildContext context,
    WidgetRef ref,
    ConsentGrant grant,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    await ref
        .read(consentListProvider.notifier)
        .denyRequest(
          consentId: grant.id,
          errorMessage: l10n.consentActionError,
        );
  }
}

/// The (foreground, light-tint, icon) for a consent-status pill — extracted from
/// [_StatusPill] so its WCAG-AA contrast is unit-testable (C-2 regression: `pending`
/// previously used the pale `accent` BACKGROUND token as its FOREGROUND → ~1.4:1,
/// effectively invisible in the default Sky theme). `pending` uses the neutral/slate
/// status slot (`pending`/`pendingBg`, 6.73:1 light / ≥4.67:1 dark), matching every
/// other "pending" pill in the app; active/revoked keep their dark clinical fgs.
({Color fg, Color tint, IconData icon}) consentStatusPillStyle(
    ConsentStatus status, WumiColors colors) {
  return switch (status) {
    ConsentStatus.active => (
        fg: colors.consentGranted,
        tint: colors.consentGranted.withValues(alpha: 0.14),
        icon: Icons.check_circle,
      ),
    ConsentStatus.pending => (
        fg: colors.pending,
        tint: colors.pendingBg,
        icon: Icons.pending,
      ),
    ConsentStatus.revoked => (
        fg: colors.consentRevoked,
        tint: colors.consentRevoked.withValues(alpha: 0.14),
        icon: Icons.error,
      ),
  };
}

/// A status pill — ALWAYS color + icon + text, never color-only (WCAG 1.4.1).
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final ConsentStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final style = consentStatusPillStyle(status, context.wumiColors);

    final label = switch (status) {
      ConsentStatus.active => l10n.consentStatusActive,
      ConsentStatus.pending => l10n.consentStatusPending,
      ConsentStatus.revoked => l10n.consentStatusRevoked,
    };

    return Semantics(
      label: label,
      child: StatusPill(
        label: label,
        fg: style.fg,
        lightTint: style.tint,
        icon: style.icon,
      ),
    );
  }
}

/// A single scope chip (`accentSoft` tint + a Material Symbol per category).
///
/// A thin wrapper over the shared [StatusPill] (DF-71): this was a body-identical
/// hand-rolled twin of it — same `Container(padding sym(sm, xs/2), radiusSm)` →
/// `Row(mainAxisSize.min)`[Icon 14, xs/2 gap, labelSmall] — living in a file that
/// already imports and renders [StatusPill] two classes above. A fourth copy of
/// the pill that a name-based `_StatusChip`/`_PriorityChip` sweep could not see,
/// and a `Text` with no `Flexible` + ellipsis backstop. `primary` on `accentSoft`
/// measures 4.66–5.22:1 across the three light themes and 5.9–7.2:1 in dark.
class _ScopeChip extends StatelessWidget {
  const _ScopeChip({required this.grant, required this.l10n});

  final ConsentGrant grant;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;

    final (icon, label) = grant.scope == ConsentScope.whole
        ? (Symbols.folder_shared, l10n.consentScopeWhole)
        : switch (grant.category) {
            ConsentCategory.labs => (Symbols.science, l10n.consentCategoryLabs),
            ConsentCategory.prescriptions => (
              Symbols.medication,
              l10n.consentCategoryPrescriptions,
            ),
            ConsentCategory.encounters => (
              Symbols.description,
              l10n.consentCategoryEncounters,
            ),
            ConsentCategory.imaging => (
              Symbols.image,
              l10n.consentCategoryImaging,
            ),
            null => (Symbols.folder_shared, l10n.consentScopeWhole),
          };

    return StatusPill(
      label: label,
      fg: colors.primary,
      lightTint: colors.accentSoft,
      icon: icon,
    );
  }
}

// The patient-initiated grant-flow bottom sheet (target -> scope -> expiry
// -> confirm) lives in grant_access_sheet.dart (Plans 02-10/02-11 gap
// closure): its target step resolves a REAL grantee via the
// api_search_consent_grantees directory (locked Variant A "Directory
// search"), so `api_grant_consent` always receives a concrete
// grantee_user_id/grantee_facility_id — the historical free-text/NULL-
// grantee defect the CR-02 review removed cannot recur (free text is never
// submittable; Continue is selection-gated).
