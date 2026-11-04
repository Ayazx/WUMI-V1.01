import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/asserted_fact.dart';
import '../providers/medical_info_provider.dart';
import 'add_fact_sheet.dart';
import 'provider_fact_detail_sheet.dart';

/// The patient-reported **medical info** screen (PAT-02 / PAT-05, UI-SPEC §6).
///
/// TWO labeled layers on ONE screen (D3-16):
///  1. **"Recorded by your provider"** — read-only Warm-Depth (B) cards; each row
///     drills into full provenance (who · when · which visit). An edit attempt
///     shows the PAT-05 block, never a delete.
///  2. **"Added by you"** — editable asserter='patient' cards; the owner can edit
///     or delete (behind the "Delete this note?" confirm).
///
/// Adds go through a coded-catalog SEARCH (never free-typing a code) with an
/// "other / not listed" free-note fallback — the add form is Treatment A (Calm
/// Clinical, flat), the read layer is Treatment B (Warm Depth).
class MedicalInfoScreen extends ConsumerWidget {
  const MedicalInfoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(medicalInfoProvider);

    // One-shot feedback: a queued-offline enqueue or a saved success surfaces as
    // a SnackBar (the list itself refreshes on an online write).
    ref.listen(medicalInfoProvider, (prev, next) {
      final state = next.value;
      if (state == null) return;
      if (state.queuedOffline) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l10n.medicalInfoQueuedOffline)),
          );
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(l10n.medicalInfoTitle)),
      body: SafeArea(
        child: asyncState.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => _MedicalInfoError(l10n: l10n, ref: ref),
          data: (state) => _MedicalInfoBody(state: state),
        ),
      ),
    );
  }
}

/// The error state (UI-SPEC §6): the specific load-error copy + a Retry button.
class _MedicalInfoError extends StatelessWidget {
  const _MedicalInfoError({required this.l10n, required this.ref});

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
            Icon(Symbols.cloud_off, size: 64, color: colors.textSecondary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.medicalInfoLoadError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            SizedBox(height: dimens.lg),
            FilledButton.icon(
              onPressed: () => ref.invalidate(medicalInfoProvider),
              icon: const Icon(Symbols.refresh),
              label: Text(l10n.medicalInfoRetry),
            ),
          ],
        ),
      ),
    );
  }
}

class _MedicalInfoBody extends ConsumerWidget {
  const _MedicalInfoBody({required this.state});

  final MedicalInfoState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        if (state.actionError != null) ...[
          InlineBanner(message: state.actionError!, isError: true),
          SizedBox(height: dimens.md),
        ],

        // ── Layer 1: Recorded by your provider (read-only) ──────────────────
        _SectionHeader(
          title: l10n.medicalInfoProviderLayerTitle,
          icon: Symbols.stethoscope,
        ),
        SizedBox(height: dimens.sm),
        if (state.providerRecorded.isEmpty)
          _EmptyLayer(message: l10n.medicalInfoProviderEmpty)
        else
          for (final fact in state.providerRecorded)
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: _FactCard(fact: fact),
            ),

        SizedBox(height: dimens.lg),

        // ── Layer 2: Added by you (editable) ────────────────────────────────
        _SectionHeader(
          title: l10n.medicalInfoAddedByYouLayerTitle,
          icon: Symbols.person_edit,
        ),
        SizedBox(height: dimens.sm),
        if (state.addedByYou.isEmpty)
          _EmptyLayer(message: l10n.medicalInfoAddedByYouEmpty)
        else
          for (final fact in state.addedByYou)
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
              child: _FactCard(fact: fact),
            ),

        SizedBox(height: dimens.lg),

        // ── Add CTAs (UI-SPEC §6) ───────────────────────────────────────────
        const _AddCtas(),
      ],
    );
  }
}

/// A labeled section header (`primary`-tinted icon in an `accentSoft` tile).
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: BorderRadius.circular(dimens.radiusSm),
          ),
          child: Icon(icon, size: 18, color: colors.primary),
        ),
        SizedBox(width: dimens.sm),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
      ],
    );
  }
}

/// An empty-layer placeholder (per-section empty copy, UI-SPEC §6).
class _EmptyLayer extends StatelessWidget {
  const _EmptyLayer({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Row(
          children: [
            Icon(Symbols.info, size: 20, color: colors.textSecondary),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One fact card (UI-SPEC §6 Warm-Depth B): a leading kind-icon tile · a content
/// column holding the coded display, the subtitle, and the status + provider/self
/// chips · a chevron. Only the tile and the chevron are non-flex siblings of the
/// content column, so nothing competes with the coded name for width. Tapping a
/// PROVIDER row
/// opens the provenance drill-down (+ the PAT-05 block); tapping a SELF row opens
/// the edit/delete detail. Never renders a delete on a provider row.
class _FactCard extends ConsumerWidget {
  const _FactCard({required this.fact});

  final AssertedFact fact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        onTap: () => _onTap(context),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _IconTile(icon: _kindIcon(fact.kind)),
              SizedBox(width: dimens.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fact.codeDisplay,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    SizedBox(height: dimens.xs / 2),
                    Text(
                      _subtitle(l10n, fact),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    SizedBox(height: dimens.xs),
                    // The status chip lives INSIDE the content column, not
                    // beside it. As a non-flex sibling of the `Expanded` it was
                    // measured at its intrinsic width FIRST and starved the
                    // clinical column to ~130dp of a 296dp row, so a seeded
                    // ICD-10 display like "Respiratory tuberculosis unspecified,
                    // confirmed bacteriologically and histologically" wrapped
                    // into a ~9-line ribbon and broke MID-WORD inside
                    // "bacteriologically" (17 chars, no break opportunity, wider
                    // than the column). Same founder-approved f9182ae shape the
                    // timeline row now uses: tile | content | chevron.
                    // `codeDisplay` deliberately carries no maxLines — clinical
                    // identity wraps, it never truncates.
                    Wrap(
                      spacing: dimens.xs,
                      runSpacing: dimens.xs,
                      children: [
                        if (fact.clinicalStatus != null)
                          _StatusChip(status: fact.clinicalStatus!),
                        fact.isEditable
                            ? const _SelfBadge()
                            : const _ProviderBadge(),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: dimens.sm),
              Icon(
                Symbols.chevron_right,
                size: 20,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _onTap(BuildContext context) {
    if (fact.isEditable) {
      SelfFactDetailSheet.show(context, fact);
    } else {
      ProviderFactDetailSheet.show(context, fact);
    }
  }

  String _subtitle(AppLocalizations l10n, AssertedFact fact) {
    final date = fact.recordedDate == null
        ? null
        : AppDateFormat.of('d MMM yyyy').format(fact.recordedDate!);
    if (fact.note != null && fact.note!.isNotEmpty) {
      return date == null ? fact.note! : '${fact.note!} · $date';
    }
    return date ?? '';
  }
}

/// The "Recorded by your provider" badge (with the drill-in affordance implied by
/// the row chevron).
class _ProviderBadge extends StatelessWidget {
  const _ProviderBadge();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    return StatusPill(
      icon: Symbols.verified_user,
      label: l10n.medicalInfoProviderBadge,
      fg: colors.primary,
      lightTint: colors.accentSoft,
    );
  }
}

/// The "Added by you · self-reported" badge (matches the timeline self-authored
/// badge — `accentSoft` bg, `person_edit` icon).
class _SelfBadge extends StatelessWidget {
  const _SelfBadge();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    return StatusPill(
      icon: Symbols.person_edit,
      label: l10n.medicalInfoSelfBadge,
      fg: colors.primary,
      lightTint: colors.accentSoft,
    );
  }
}

/// The three add CTAs (UI-SPEC §6): Add allergy · Add condition · Set blood group.
class _AddCtas extends StatelessWidget {
  const _AddCtas();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: () => AddFactSheet.show(context, AddFactMode.allergy),
          icon: const Icon(Symbols.add),
          label: Text(l10n.medicalInfoAddAllergyCta),
        ),
        SizedBox(height: dimens.sm),
        OutlinedButton.icon(
          onPressed: () => AddFactSheet.show(context, AddFactMode.condition),
          icon: const Icon(Symbols.add),
          label: Text(l10n.medicalInfoAddConditionCta),
        ),
        SizedBox(height: dimens.sm),
        OutlinedButton.icon(
          onPressed: () => AddFactSheet.show(context, AddFactMode.bloodGroup),
          icon: const Icon(Symbols.bloodtype),
          label: Text(l10n.medicalInfoSetBloodGroupCta),
        ),
      ],
    );
  }
}

/// A clinical-status chip (color + icon + text — never color-only, WCAG 1.4.1).
/// Uses the existing clinical-status tokens: active = normal (green), inactive/
/// resolved = the neutral `pending` slot. This is a real clinical status, so the
/// semantic tokens apply (unlike the timeline's neutral resource-status chip).
///
/// A thin wrapper over the shared [StatusPill] (DF-71): this was a body-identical
/// hand-rolled twin of it under a different NAME — same tinted `Container`, same
/// padding/radius, same `Row(mainAxisSize.min)`[icon, gap, labelSmall/600] — and
/// a name-based consolidation sweep is exactly what let it survive. It re-painted
/// the raw `fg.withValues(alpha: 0.14)` wash that `status_pill.dart` documents as
/// ~4.2:1 (sub-AA) and that in light mode also bypassed the approved D3-33 `*Bg`
/// tokens. `resolved`/`inactive` also moved `textSecondary` → the rated
/// `pending`/`pendingBg` pair (6.73:1 light / 5.07:1 dark), matching the "pending"
/// pill everywhere else in the app.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final ClinicalStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    // fg + its MATCHING D3-33 light tint, always as a pair.
    final (fg, tint, icon, label) = switch (status) {
      ClinicalStatus.active => (
        colors.labNormal,
        colors.labNormalBg,
        Symbols.check_circle,
        l10n.medicalInfoStatusActive,
      ),
      ClinicalStatus.resolved => (
        colors.pending,
        colors.pendingBg,
        Symbols.task_alt,
        l10n.medicalInfoStatusResolved,
      ),
      _ => (
        colors.pending,
        colors.pendingBg,
        Symbols.pause_circle,
        l10n.medicalInfoStatusInactive,
      ),
    };

    return Semantics(
      label: label,
      child: StatusPill(label: label, fg: fg, lightTint: tint, icon: icon),
    );
  }
}

/// A leading kind-icon tile (`accentSoft` bg + a `primary` Material Symbol).
class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Icon(icon, size: 20, color: colors.primary),
    );
  }
}

IconData _kindIcon(AssertedFactKind kind) => switch (kind) {
  AssertedFactKind.allergy => Symbols.allergy,
  AssertedFactKind.condition => Symbols.health_metrics,
};
