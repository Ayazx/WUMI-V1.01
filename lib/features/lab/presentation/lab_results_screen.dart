import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/lab_results_list.dart';
import '../providers/lab_results_provider.dart';
import 'lab_published_report_screen.dart';

/// The lab **Results tab** = "my work", status-filtered (LAB-03, D5-27; UI-SPEC
/// Locked Composition ④). Every diagnostic_report THIS lab holds
/// (`api_get_lab_results`, …0088) — Draft surfaced first so half-entered results
/// aren't buried under finals. A Draft row's **"Resume ›"** reopens the result grid
/// (keyed by the ORDER id). NO realtime (this is my work, not the incoming queue);
/// search is client-side over the loaded page. Treatment B (Warm Depth list).
class LabResultsScreen extends ConsumerStatefulWidget {
  const LabResultsScreen({super.key});

  @override
  ConsumerState<LabResultsScreen> createState() => _LabResultsScreenState();
}

class _LabResultsScreenState extends ConsumerState<LabResultsScreen> {
  /// Draft is surfaced first (D5-27) — the default filter is the resumable work.
  LabResultsFilter _filter = LabResultsFilter.draft;
  final TextEditingController _searchCtl = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final async = ref.watch(
      labResultsProvider(statusFilter: _filter.statusFilter),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.labResultsTitle)),
      body: Column(
        children: [
          // Search (App-ID / test / date) — filters the loaded page client-side.
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              dimens.md,
              dimens.md,
              dimens.md,
              dimens.sm,
            ),
            child: TextField(
              controller: _searchCtl,
              onChanged: (v) => setState(() => _search = v),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Symbols.search),
                suffixIcon: _search.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Symbols.close),
                        tooltip: l10n.commonClear,
                        onPressed: () {
                          _searchCtl.clear();
                          setState(() => _search = '');
                        },
                      ),
                hintText: l10n.labResultsSearchHint,
              ),
            ),
          ),
          // Filter chips — All · Draft · Preliminary · Final.
          _FilterChips(
            selected: _filter,
            onSelected: (f) => setState(() => _filter = f),
          ),
          SizedBox(height: dimens.sm),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => ref.invalidate(
                labResultsProvider(statusFilter: _filter.statusFilter),
              ),
              child: async.when(
                loading: () => const _ResultsSkeleton(),
                error: (_, __) => _ResultsError(
                  onRetry: () => ref.invalidate(
                    labResultsProvider(statusFilter: _filter.statusFilter),
                  ),
                ),
                data: (list) {
                  final rows = list.search(_search);
                  if (rows.isEmpty) {
                    return _ResultsEmpty(
                      filter: _filter,
                      searching: _search.trim().isNotEmpty,
                    );
                  }
                  return ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsetsDirectional.only(
                      start: dimens.md,
                      end: dimens.md,
                      bottom: dimens.xl,
                    ),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => SizedBox(height: dimens.sm),
                    itemBuilder: (context, i) => _ResultRow(report: rows[i]),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Filter chips (All · Draft · Preliminary · Final) ───────────────────────────
class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.selected, required this.onSelected});

  final LabResultsFilter selected;
  final ValueChanged<LabResultsFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    // Draft first (D5-27), then All / Preliminary / Final.
    final options = <(LabResultsFilter, String)>[
      (LabResultsFilter.all, l10n.labResultsFilterAll),
      (LabResultsFilter.draft, l10n.labReportStatusDraft),
      (LabResultsFilter.preliminary, l10n.labReportStatusPreliminary),
      (LabResultsFilter.finalized, l10n.labReportStatusFinal),
    ];
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.md),
        itemCount: options.length,
        separatorBuilder: (_, __) => SizedBox(width: dimens.sm),
        itemBuilder: (context, i) {
          final (value, label) = options[i];
          return ChoiceChip(
            label: Text(label),
            selected: selected == value,
            onSelected: (_) => onSelected(value),
          );
        },
      ),
    );
  }
}

// ── One report row — test · App-ID · date · status chip · Resume (drafts) ──────
class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.report});

  final LabReportRow report;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final canResume = const {'registered', 'partial', 'preliminary'}
            .contains(report.status) &&
        report.serviceRequestId != null;
    final canOpen = report.statusGroup == LabReportStatusGroup.finalized &&
        report.id.isNotEmpty && report.serviceRequestId != null;
    final interactive = canResume || canOpen;

    // THE ANALYTE NAME OWNS THE FULL CARD WIDTH; the status chip and the Resume
    // affordance sit on a FOOTER line under it — the founder-approved
    // `AppointmentActionRow` shape ("collapsed, nothing competes for width, so
    // nothing truncates"). As an intrinsic-width trailing COLUMN the chip was
    // measured first and left the title ~192dp ≈ 23 characters a line, and the
    // seeded LOINC vocabulary genuinely exceeds two of those lines:
    // 'Comprehensive metabolic 2000 panel - Serum or Plasma' (52) and
    // 'Erythrocytes [#/volume] in Blood by Automated count' (51) both clipped.
    // A non-draft row is not tappable, so the clipped name was recoverable
    // NOWHERE. Hence no `maxLines` / no ellipsis: it wraps.
    final row = Padding(
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            report.testLabel,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.xs),
          Text(
            _subLine(context, l10n),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.sm),
          // A Wrap, so at a large text scale the chip and "Resume ›" flow onto
          // separate runs instead of overflowing the card.
          Wrap(
            spacing: dimens.sm,
            runSpacing: dimens.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _ReportStatusChip(group: report.statusGroup),
              if (interactive)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      canResume ? l10n.labResultsResume : l10n.reportsOpen,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Icon(
                      Symbols.chevron_right,
                      size: 18,
                      color: colors.primary,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );

    return Card(
      margin: EdgeInsetsDirectional.zero,
      clipBehavior: interactive ? Clip.antiAlias : Clip.none,
      child: interactive
          ? InkWell(
              onTap: () {
                if (canResume) {
                  context.push(RouteNames.labResultEntryPath(report.serviceRequestId!));
                } else {
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => LabPublishedReportScreen(report: report),
                  ));
                }
              },
              child: row,
            )
          : row,
    );
  }

  String _subLine(BuildContext context, AppLocalizations l10n) {
    final parts = <String>[l10n.labResultsAppIdShort(report.appIdLabel)];
    final d = report.effectiveDate;
    if (d != null) parts.add(AppDateFormat.of('d MMM yyyy').format(d.toLocal()));
    return parts.join('  ·  ');
  }
}

// ── Report-status chip → §2.6 tokens (Draft=pending · Prelim=amber · Final=green) ─
class _ReportStatusChip extends StatelessWidget {
  const _ReportStatusChip({required this.group});

  final LabReportStatusGroup group;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    final (Color fg, Color bg, IconData icon, String label) = switch (group) {
      LabReportStatusGroup.draft => (
        colors.pending,
        colors.pendingBg,
        Symbols.edit_note,
        l10n.labReportStatusDraft,
      ),
      LabReportStatusGroup.preliminary => (
        colors.labAbnormal,
        colors.labAbnormalBg,
        Symbols.hourglass_empty,
        l10n.labReportStatusPreliminary,
      ),
      LabReportStatusGroup.finalized => (
        colors.labNormal,
        colors.labNormalBg,
        Symbols.verified,
        l10n.labReportStatusFinal,
      ),
    };

    return StatusPill(label: label, fg: fg, lightTint: bg, icon: icon);
  }
}

// ── P2 states ──────────────────────────────────────────────────────────────────
class _ResultsSkeleton extends StatelessWidget {
  const _ResultsSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final fill = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ListView.separated(
      padding: EdgeInsetsDirectional.all(dimens.md),
      itemCount: 6,
      separatorBuilder: (_, __) => SizedBox(height: dimens.sm),
      itemBuilder: (_, __) => Container(
        height: 72,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          border: Border.all(color: colors.border),
        ),
      ),
    );
  }
}

class _ResultsEmpty extends StatelessWidget {
  const _ResultsEmpty({required this.filter, required this.searching});

  final LabResultsFilter filter;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final (String title, String body) = switch ((searching, filter)) {
      (true, _) => (
        l10n.labResultsSearchEmptyTitle,
        l10n.labResultsSearchEmptyBody,
      ),
      (false, LabResultsFilter.finalized) => (
        l10n.labResultsFinalEmptyTitle,
        l10n.labResultsFinalEmptyBody,
      ),
      _ => (l10n.labResultsEmptyTitle, l10n.labResultsEmptyBody),
    };

    return ListView(
      // ListView (not Center) so pull-to-refresh works over the empty state.
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: dimens.xxl * 2),
        Icon(Symbols.science, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Padding(
          padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.xl),
          child: Column(
            children: [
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
      ],
    );
  }
}

class _ResultsError extends StatelessWidget {
  const _ResultsError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: dimens.xxl * 2),
        Icon(Symbols.cloud_off, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Padding(
          padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.xl),
          child: Text(
            l10n.labResultsError,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
        ),
        SizedBox(height: dimens.md),
        Center(
          child: FilledButton.tonal(
            onPressed: onRetry,
            child: Text(l10n.labResultsRetry),
          ),
        ),
      ],
    );
  }
}
