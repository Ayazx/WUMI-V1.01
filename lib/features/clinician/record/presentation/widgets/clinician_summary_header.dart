import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../../core/theme/app_theme_extension.dart';
import '../../../../../core/widgets/status_pill.dart';
import '../../../../../l10n/app_localizations.dart';
import '../../domain/clinician_summary.dart';

/// The clinician SAFETY SUMMARY card (UI-SPEC §5, Treatment B · Warm Depth) — the
/// compact header above the reused, denser cross-facility timeline.
///
/// ALLERGIES are rendered FIRST (flagged highest — a `labCritical` chip + the
/// `warning` Symbol + text, never color-only) because they feed the D4-26
/// prescribe-time check. Then active problems / current meds / recent results.
/// A category the provider has no consent on shows the quiet "Restricted — request
/// access" state (never a scary error, never silently blank — D4-13); an empty
/// group shows a calm "None recorded."
///
/// Every status is COLOR + ICON + TEXT (DESIGN-SYSTEM §2.6 hard rule), read via
/// `context.wumiColors.*` / `Theme.of(context).textTheme.*` (never raw hex).
class ClinicianSummaryHeader extends StatelessWidget {
  const ClinicianSummaryHeader({super.key, required this.summary});

  final ClinicianSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Card(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── 1 · ALLERGIES — flagged highest (always shown; vault-excluded
            //    server-side). No restricted state: allergies feed prescribing. ──
            _AllergiesSection(allergies: summary.allergies),
            _Divider(),
            // ── 2 · Active problems (conditions) ──────────────────────────────
            _FactSection(
              icon: Symbols.coronavirus,
              title: l10n.clinicianSummarySectionProblems,
              facts: summary.activeProblems,
              restricted: summary.access.restrictedProblems,
            ),
            _Divider(),
            // ── 3 · Current medications ───────────────────────────────────────
            _MedicationsSection(
              medications: summary.currentMedications,
              restricted: summary.access.restrictedMedications,
            ),
            _Divider(),
            // ── 4 · Recent results ────────────────────────────────────────────
            _ResultsSection(
              results: summary.recentResults,
              restricted: summary.access.restrictedResults,
            ),
          ],
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(vertical: dimens.sm),
      child: Divider(height: 1, color: context.wumiColors.border),
    );
  }
}

/// A section header: a `primary`-tinted Symbol in an `accentSoft` tile + the title.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Row(
      children: [
        Container(
          padding: EdgeInsetsDirectional.all(dimens.xs),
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

/// The quiet "Restricted — request access" row (D4-13) — a neutral `pending`
/// visibility-off affordance, never a scary error.
class _RestrictedNote extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.xs),
      child: Row(
        children: [
          Icon(Symbols.visibility_off, size: 16, color: colors.textSecondary),
          SizedBox(width: dimens.xs),
          Expanded(
            child: Text(
              l10n.clinicianSummaryRestricted,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final l10n = AppLocalizations.of(context)!;
    return Text(
      l10n.clinicianSummaryNone,
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
    );
  }
}

class _AllergiesSection extends StatelessWidget {
  const _AllergiesSection({required this.allergies});

  final List<SummaryCodedFact> allergies;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The allergy section header is itself the high-priority flag: a
        // labCritical warning icon + "Allergies" (color + icon + text).
        Row(
          children: [
            Container(
              padding: EdgeInsetsDirectional.all(dimens.xs),
              decoration: BoxDecoration(
                color: statusTintBg(
                  context,
                  fg: colors.labCritical,
                  lightTint: colors.labCriticalBg,
                ),
                borderRadius: BorderRadius.circular(dimens.radiusSm),
              ),
              child: Icon(Symbols.warning, size: 18, color: colors.labCritical),
            ),
            SizedBox(width: dimens.sm),
            Text(
              l10n.clinicianSummarySectionAllergies,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
        SizedBox(height: dimens.sm),
        if (allergies.isEmpty)
          _EmptyNote()
        else
          Wrap(
            spacing: dimens.sm,
            runSpacing: dimens.xs,
            children: [
              for (final a in allergies)
                StatusPill(
                  icon: Symbols.warning,
                  label: a.codeDisplay ?? l10n.clinicianSummaryUnspecifiedFact,
                  fg: colors.labCritical,
                  lightTint: colors.labCriticalBg,
                ),
            ],
          ),
      ],
    );
  }
}

class _FactSection extends StatelessWidget {
  const _FactSection({
    required this.icon,
    required this.title,
    required this.facts,
    required this.restricted,
  });

  final IconData icon;
  final String title;
  final List<SummaryCodedFact> facts;
  final bool restricted;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(icon: icon, title: title),
        SizedBox(height: dimens.sm),
        if (facts.isEmpty && !restricted) _EmptyNote(),
        for (final f in facts)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    f.codeDisplay ?? l10n.clinicianSummaryUnspecifiedFact,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                SizedBox(width: dimens.sm),
                f.isConfirmed
                    ? StatusPill(
                        icon: Symbols.verified,
                        label: l10n.clinicianSummaryConfirmed,
                        fg: colors.labNormal,
                        lightTint: colors.labNormalBg,
                      )
                    : StatusPill(
                        icon: Symbols.help,
                        label: l10n.clinicianSummaryUnconfirmed,
                        fg: colors.pending,
                        lightTint: colors.pendingBg,
                      ),
              ],
            ),
          ),
        if (restricted) _RestrictedNote(),
      ],
    );
  }
}

class _MedicationsSection extends StatelessWidget {
  const _MedicationsSection({
    required this.medications,
    required this.restricted,
  });

  final List<SummaryMedication> medications;
  final bool restricted;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: Symbols.medication,
          title: l10n.clinicianSummarySectionMedications,
        ),
        SizedBox(height: dimens.sm),
        if (medications.isEmpty && !restricted) _EmptyNote(),
        for (final m in medications)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
            child: Row(
              children: [
                Icon(
                  Symbols.pill,
                  size: 16,
                  color: context.wumiColors.textSecondary,
                ),
                SizedBox(width: dimens.sm),
                Expanded(
                  child: Text(
                    m.display ?? l10n.clinicianSummaryUnspecifiedFact,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        if (restricted) _RestrictedNote(),
      ],
    );
  }
}

class _ResultsSection extends StatelessWidget {
  const _ResultsSection({required this.results, required this.restricted});

  final List<SummaryResult> results;
  final bool restricted;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final visibleResults =
        results.where((r) => r.status != 'entered-in-error').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: Symbols.labs,
          title: l10n.clinicianSummarySectionResults,
        ),
        SizedBox(height: dimens.sm),
        if (visibleResults.isEmpty && !restricted) _EmptyNote(),
        for (final r in visibleResults)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: dimens.xs),
            child: Row(
              // Either side can wrap to two lines, so align the analyte and its
              // value at the TOP rather than centring one against the other.
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.codeDisplay ?? l10n.clinicianSummaryUnspecifiedFact,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      if (r.isProvisionalResult) ...[
                        SizedBox(height: dimens.xs / 2),
                        StatusPill(
                          icon: Symbols.schedule,
                          label: 'PROVISIONAL',
                          fg: colors.pending,
                          lightTint: colors.pendingBg,
                        ),
                      ],
                    ],
                  ),
                ),
                if (r.valueLabel != null) ...[
                  SizedBox(width: dimens.sm),
                  // BOTH texts must be flex. `SummaryResult.valueLabel` returns
                  // the raw `valueString` verbatim for any non-quantity result,
                  // and that field is unbounded free text (the lab result-entry
                  // string field has no maxLength) — so as a NON-flex Row child
                  // the value was laid out at maxWidth: infinity, took its
                  // natural width FIRST, and left the analyte name max(0,
                  // remainder): a long culture comment collapsed the analyte to
                  // 0dp and overflowed the row, clipping the value too. Both
                  // halves are clinical content a prescriber reads, so both WRAP
                  // (no maxLines / no ellipsis) inside a 3:2 split.
                  Flexible(
                    flex: 2,
                    child: Text(
                      r.valueLabel!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (restricted) _RestrictedNote(),
      ],
    );
  }
}
