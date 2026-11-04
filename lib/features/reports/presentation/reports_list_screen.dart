import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../../patient/domain/patient_identity.dart';
import '../../patient/providers/patient_identity_provider.dart';
import '../data/pdf_export_service.dart';
import '../data/reports_repository.dart';
import '../domain/report_attachment.dart';
import '../providers/reports_provider.dart';
import 'report_viewer_screen.dart';

/// The Records-tab **Reports** section (PAT-04, UI-SPEC §3) — Treatment
/// **B · Warm Depth**. READ-only: lists the caller's report-file metadata
/// (`public.attachments`), and on tap mints a short-TTL signed URL → downloads to
/// a temp file → opens in the OS viewer, falling back to the in-app viewer ONLY
/// when the OS has no app (D3-27). Per-file "Download for offline"; header
/// actions "Export summary" (record-summary PDF) + "Save card as PDF"
/// (health-card PDF) via `printing`/`pdf` (DF-42). Upload is Phase 4.
class ReportsListScreen extends ConsumerWidget {
  const ReportsListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(reportsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.reportsTitle),
        actions: [
          PopupMenuButton<_ExportAction>(
            icon: const Icon(Symbols.ios_share),
            tooltip: l10n.reportsExportTooltip,
            onSelected: (action) => _onExport(context, ref, action),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: _ExportAction.recordSummary,
                child: Text(l10n.reportsExportSummary),
              ),
              PopupMenuItem(
                value: _ExportAction.healthCard,
                child: Text(l10n.reportsSaveCardPdf),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        // The refresh gesture belongs to the WHOLE surface, not just the
        // populated list. It used to wrap only _ReportsList, so a patient
        // awaiting their FIRST report — precisely the person who pulls to check
        // for one — had no refresh at all, and neither did the error state.
        // Each of the three SETTLED states below is a scrollable carrying
        // AlwaysScrollableScrollPhysics, so the drag reaches this indicator even
        // when the content is shorter than the viewport (the pattern
        // lab_results_screen.dart already uses). The loading spinner is
        // deliberately not one — a read is already in flight.
        child: RefreshIndicator(
          onRefresh: () => ref
              .read(reportsProvider.notifier)
              .reload(errorMessage: l10n.reportsLoadError),
          child: asyncState.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => _ReportsError(l10n: l10n),
            data: (state) => state.isEmpty
                ? _ReportsEmpty(l10n: l10n)
                : _ReportsList(items: state.items),
          ),
        ),
      ),
    );
  }

  Future<void> _onExport(
    BuildContext context,
    WidgetRef ref,
    _ExportAction action,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final identity = ref.read(patientIdentityProvider).value?.identity;
    if (identity == null) {
      _snack(context, l10n.reportsExportNoIdentity);
      return;
    }
    const service = PdfExportService();
    try {
      switch (action) {
        case _ExportAction.healthCard:
          await service.exportHealthCard(identity);
        case _ExportAction.recordSummary:
          final items = ref.read(reportsProvider).value?.items ?? const [];
          await service.exportRecordSummary(
            identity,
            title: l10n.reportsSummaryDocTitle,
            generatedOnLabel: l10n.reportsSummaryGeneratedOn(
              AppDateFormat.of('d MMM yyyy').format(DateTime.now()),
            ),
            sections: _summarySections(l10n, identity, items),
            footerNote: l10n.reportsSummaryFooter,
          );
      }
    } catch (_) {
      if (context.mounted) _snack(context, l10n.reportsExportError);
    }
  }

  /// Assembles the record-summary PDF sections from REAL data (the patient's
  /// identity + their report list) — never a stub. Decryption / clinical
  /// narratives are out of this read-only surface's scope (they live behind the
  /// owner-decrypt RPCs); the summary lists the identity + the report inventory,
  /// which is honest and non-empty.
  List<PdfSummarySection> _summarySections(
    AppLocalizations l10n,
    PatientIdentity identity,
    List<ReportAttachment> items,
  ) =>
      [
        PdfSummarySection(
          heading: l10n.reportsSummarySectionReports,
          emptyLabel: l10n.reportsEmptyBody,
          rows: [
            for (final r in items)
              '${r.title}'
              '${r.createdAt != null ? ' — ${AppDateFormat.of('d MMM yyyy').format(r.createdAt!)}' : ''}'
              '${r.sizeBytes != null ? ' (${_formatBytes(r.sizeBytes!)})' : ''}',
          ],
        ),
      ];
}

enum _ExportAction { healthCard, recordSummary }

/// The first-run empty state (UI-SPEC §3 Copywriting Contract, verbatim).
class _ReportsEmpty extends StatelessWidget {
  const _ReportsEmpty({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return ListView(
      // ListView (not Center) so pull-to-refresh works over the empty state.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.xl),
      children: [
        SizedBox(height: dimens.xxl * 2),
        Icon(Symbols.lab_panel, size: 64, color: colors.primary),
        SizedBox(height: dimens.lg),
        Text(
          l10n.reportsEmptyBody,
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .bodyLarge
              ?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

/// The error state (UI-SPEC §3): the generic list-load error copy + Retry.
class _ReportsError extends ConsumerWidget {
  const _ReportsError({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return ListView(
      // ListView (not Center) so pull-to-refresh works over the error state too
      // — the explicit Retry button stays, but a pull now reloads as well.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.xl),
      children: [
        SizedBox(height: dimens.xxl * 2),
        Icon(Symbols.cloud_off, size: 64, color: colors.textSecondary),
        SizedBox(height: dimens.lg),
        Text(
          l10n.reportsLoadError,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        SizedBox(height: dimens.lg),
        Center(
          child: FilledButton.icon(
            onPressed: () => ref
                .read(reportsProvider.notifier)
                .reload(errorMessage: l10n.reportsLoadError),
            icon: const Icon(Symbols.refresh),
            label: Text(l10n.reportsRetry),
          ),
        ),
      ],
    );
  }
}

/// The scrollable Warm-Depth reports list. The [RefreshIndicator] itself lives
/// one level up, around every state (see [ReportsListScreen]).
class _ReportsList extends StatelessWidget {
  const _ReportsList({required this.items});

  final List<ReportAttachment> items;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;

    return ListView.separated(
      // A one-to-three-report list is shorter than the viewport, which makes
      // the scroll position non-scrollable and swallows the pull-to-refresh
      // drag before it reaches the indicator. AlwaysScrollable keeps the
      // gesture alive at any list length.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.all(dimens.md),
      itemCount: items.length,
      separatorBuilder: (_, __) => SizedBox(height: dimens.sm),
      itemBuilder: (context, i) => _ReportRow(report: items[i]),
    );
  }
}

/// One report-file row (UI-SPEC §3 anatomy): leading type icon in an `accentSoft`
/// tile · title + source facility + date + size · an "Open report" affordance ·
/// an overflow menu (Download for offline). Tap → open flow.
class _ReportRow extends ConsumerStatefulWidget {
  const _ReportRow({required this.report});

  final ReportAttachment report;

  @override
  ConsumerState<_ReportRow> createState() => _ReportRowState();
}

class _ReportRowState extends ConsumerState<_ReportRow> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final report = widget.report;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        onTap: _busy ? null : _open,
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _TypeTile(report: report),
              SizedBox(width: dimens.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.title.isEmpty ? l10n.reportsUntitled : report.title,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    SizedBox(height: dimens.xs / 2),
                    Text(
                      _metaLine(l10n),
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              SizedBox(width: dimens.sm),
              if (_busy)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                PopupMenuButton<_RowAction>(
                  icon: Icon(Symbols.more_vert, color: colors.textSecondary),
                  tooltip: l10n.reportsRowActionsTooltip,
                  onSelected: (a) => switch (a) {
                    _RowAction.open => _open(),
                    _RowAction.download => _download(),
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _RowAction.open,
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Symbols.open_in_new, size: 20),
                        title: Text(l10n.reportsOpen),
                      ),
                    ),
                    PopupMenuItem(
                      value: _RowAction.download,
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Symbols.download, size: 20),
                        title: Text(l10n.reportsDownloadOffline),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _open() async {
    final l10n = AppLocalizations.of(context)!;
    final repo = ref.read(reportsRepositoryProvider);
    setState(() => _busy = true);
    try {
      final result =
          await repo.openReport(widget.report, errorMessage: l10n.reportsOpenError);
      if (!mounted) return;
      // The in-app viewer fallback renders ONLY when the OS has no app (D3-27).
      if (result.outcome == ReportOpenOutcome.needsInAppViewer) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                ReportViewerScreen(file: result.file, report: widget.report),
          ),
        );
      }
    } on ReportsException catch (e) {
      if (mounted) _snack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() async {
    final l10n = AppLocalizations.of(context)!;
    final repo = ref.read(reportsRepositoryProvider);
    setState(() => _busy = true);
    try {
      await repo.downloadForOffline(widget.report, errorMessage: l10n.reportsOpenError);
      if (mounted) _snack(context, l10n.reportsDownloadedForOffline);
    } on ReportsException catch (e) {
      if (mounted) _snack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _metaLine(AppLocalizations l10n) {
    final parts = <String>[
      // The RPC returns a facility id, not a name; show a neutral localized
      // source label (never a raw UUID — ENGINEERING.md §2), mirroring the timeline.
      l10n.reportsSourceGeneric,
      if (widget.report.createdAt != null)
        AppDateFormat.of('d MMM yyyy').format(widget.report.createdAt!),
      if (widget.report.sizeBytes != null) _formatBytes(widget.report.sizeBytes!),
    ];
    return parts.join(' · ');
  }
}

enum _RowAction { open, download }

/// The leading type tile — a `primary` Material Symbol in an `accentSoft` square.
/// (A thumbnail via cached_network_image is deferred to a live surface: a report
/// thumbnail needs a per-file signed URL, which is minted only on open — the
/// type icon is the correct at-rest affordance, never a broken image.)
class _TypeTile extends StatelessWidget {
  const _TypeTile({required this.report});

  final ReportAttachment report;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final icon = report.isImage
        ? Symbols.image
        : report.isPdf
            ? Symbols.picture_as_pdf
            : Symbols.description;

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Icon(icon, size: 22, color: colors.primary),
    );
  }
}

// ── shared helpers ──────────────────────────────────────────────────────────

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// A compact human file size ("842 KB", "1.2 MB"). Base-1000 (SI) to match how
/// file sizes are shown to end users.
String _formatBytes(int bytes) {
  if (bytes < 1000) return '$bytes B';
  const units = ['KB', 'MB', 'GB'];
  double value = bytes / 1000;
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  final rounded = value >= 10 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  return '$rounded ${units[unit]}';
}
