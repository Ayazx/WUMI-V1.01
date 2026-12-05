import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/inline_banner.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../../vault/data/vault_repository.dart';
import '../../vault/presentation/vault_step_up_sheet.dart';
import '../../vault/providers/revealed_vault_provider.dart';
import '../../vault/providers/vault_provider.dart';
import '../domain/timeline_entry.dart';
import '../providers/timeline_provider.dart';
import 'add_record_sheet.dart';
import 'timeline_detail_sheet.dart';

/// The Records-tab **medical timeline** (PAT-01, UI-SPEC §2) — Treatment
/// **B · Warm Depth**, the founder-approved **Option A Visit-cards** language.
///
/// A READ-ONLY projection over the patient's consent-scoped core record
/// (`api_get_my_timeline`, …0048): three selectable layouts (persisted), a
/// type/date/facility filter bar, self-authored rows badged "Added by you ·
/// self-reported", and Vault-locked rows rendered as masked "Protected record"
/// placeholders (never silently hidden — D3-07). The UI is never the security
/// boundary: the Vault deny lands at the DB in …0055 (Plan 03-10); the
/// masked-row tap routes toward the `/vault` step-up.
class TimelineScreen extends ConsumerWidget {
  const TimelineScreen({super.key, this.extraActions = const []});

  /// Extra app-bar actions injected by the hosting Records tab (Plan 03-06) —
  /// e.g. the "Reports" entry point — placed BEFORE the built-in "Add a record"
  /// action. Empty by default so a standalone timeline is unchanged.
  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(timelineProvider);
    final revealed = ref.watch(revealedVaultProvider);

    // Offer "Lock vault" iff at least one vaulted item is currently REVEALED (a
    // member row that the owner unlocked AND the server returned un-masked). When
    // so, tapping Lock re-masks every item + revokes the grant (founder per-item
    // model, 2026-07-10) — the next tap on any vaulted row asks for its PIN again.
    final anyRevealed =
        asyncState.value?.entries.any(
          (e) =>
              e.isVaultMember &&
              !e.isVaulted &&
              revealed.contains(e.resourceId),
        ) ??
        false;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.timelineTitle),
        actions: [
          ...extraActions,
          if (anyRevealed)
            IconButton(
              icon: const Icon(Symbols.lock),
              tooltip: l10n.vaultLockNowCta,
              onPressed: () => _lockVault(context, ref),
            ),
          IconButton(
            icon: const Icon(Symbols.add),
            tooltip: l10n.timelineAddRecordCta,
            onPressed: () => AddRecordSheet.show(context),
          ),
        ],
      ),
      body: SafeArea(
        child: asyncState.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => _TimelineError(l10n: l10n, ref: ref),
          data: (state) => _TimelineBody(state: state),
        ),
      ),
    );
  }

  /// Re-locks the Vault on demand (founder per-item model, 2026-07-10): clears the
  /// client reveal set (every revealed item re-masks) AND revokes the server grant
  /// (`api_vault_lock`) so the RLS deny returns. Repo-direct (the vaultProvider
  /// notifier auto-disposes in this screen); then refetch so the rows come back as
  /// locked masked placeholders needing a fresh PIN.
  Future<void> _lockVault(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    // Re-mask immediately in the UI (does not depend on the RPC round-trip).
    ref.read(revealedVaultProvider.notifier).clear();
    try {
      await ref
          .read(vaultRepositoryProvider)
          .lockNow(
            errorMessage: l10n.vaultActionError,
            offlineMessage: l10n.vaultOffline,
          );
      if (!context.mounted) return;
      ref.invalidate(timelineProvider);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.vaultLockedSnack)));
    } on VaultException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

/// The error state (UI-SPEC §2): the specific load-error copy + a Retry button.
class _TimelineError extends StatelessWidget {
  const _TimelineError({required this.l10n, required this.ref});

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
              l10n.timelineLoadError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            SizedBox(height: dimens.lg),
            FilledButton.icon(
              onPressed: () => ref.invalidate(timelineProvider),
              icon: const Icon(Symbols.refresh),
              label: Text(l10n.timelineRetry),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineBody extends ConsumerWidget {
  const _TimelineBody({required this.state});

  final TimelineState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    // Empty state (no filters active + no rows) — the verbatim heading + CTA.
    if (state.entries.isEmpty && !state.hasActiveFilters) {
      return _TimelineEmpty(l10n: l10n);
    }

    return Column(
      children: [
        _LayoutBar(state: state),
        _FilterBar(state: state),
        if (state.actionError != null)
          Padding(
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: dimens.md,
              vertical: dimens.xs,
            ),
            child: InlineBanner(message: state.actionError!, isError: true),
          ),
        Expanded(
          child: state.entries.isEmpty
              // Filtered to nothing — not the first-run empty; keep the bars.
              ? _FilteredEmpty(l10n: l10n, ref: ref)
              : _TimelineList(state: state),
        ),
      ],
    );
  }
}

/// The first-run empty state (UI-SPEC §2 Copywriting Contract, verbatim).
class _TimelineEmpty extends StatelessWidget {
  const _TimelineEmpty({required this.l10n});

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
            Icon(Symbols.timeline, size: 64, color: colors.primary),
            SizedBox(height: dimens.lg),
            Text(
              l10n.timelineEmptyTitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            Text(
              l10n.timelineEmptyBody,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
            SizedBox(height: dimens.lg),
            SizedBox(
              height: 52, // locked 52dp primary CTA
              child: FilledButton.icon(
                onPressed: () => AddRecordSheet.show(context),
                icon: const Icon(Symbols.add),
                label: Text(l10n.timelineAddRecordCta),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when the active filters match no rows (distinct from the first-run
/// empty — the layout/filter bars stay so the user can clear the filter).
class _FilteredEmpty extends StatelessWidget {
  const _FilteredEmpty({required this.l10n, required this.ref});

  final AppLocalizations l10n;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Center(
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.filter_alt_off, size: 48, color: colors.textSecondary),
            SizedBox(height: dimens.md),
            Text(
              l10n.timelineEmptyTitle,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
            SizedBox(height: dimens.md),
            TextButton.icon(
              onPressed: () => ref
                  .read(timelineProvider.notifier)
                  .clearFilters(errorMessage: l10n.timelineLoadError),
              icon: const Icon(Symbols.clear_all),
              label: Text(l10n.timelineClearFilters),
            ),
          ],
        ),
      ),
    );
  }
}

/// The 3-layout segmented control (UI-SPEC §2) — selected segment = `primary`.
class _LayoutBar extends ConsumerWidget {
  const _LayoutBar({required this.state});

  final TimelineState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        dimens.md,
        dimens.sm,
        dimens.md,
        dimens.xs,
      ),
      child: Semantics(
        label: l10n.timelineLayoutLabel,
        child: SegmentedButton<TimelineLayout>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: TimelineLayout.groupedByVisit,
              icon: const Icon(Symbols.event, size: 18),
              label: Text(l10n.timelineLayoutGrouped),
            ),
            ButtonSegment(
              value: TimelineLayout.unifiedReverseChron,
              icon: const Icon(Symbols.timeline, size: 18),
              label: Text(l10n.timelineLayoutUnified),
            ),
            ButtonSegment(
              value: TimelineLayout.sectionedByType,
              icon: const Icon(Symbols.category, size: 18),
              label: Text(l10n.timelineLayoutSectioned),
            ),
          ],
          selected: {state.layout},
          onSelectionChanged: (selection) =>
              ref.read(timelineProvider.notifier).setLayout(selection.first),
        ),
      ),
    );
  }
}

/// The filter bar (UI-SPEC §2 D3-05): per-type toggle chips + date/facility
/// entry points, with removable active-filter chips.
class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.state});

  final TimelineState state;

  static const _filterableTypes = [
    TimelineEntryType.encounter,
    TimelineEntryType.report,
    TimelineEntryType.prescription,
    TimelineEntryType.vital,
    TimelineEntryType.selfReported,
    // D6-21: `p_types` round-trips this via entryTypeToWire → 'medication_dispense'.
    TimelineEntryType.medicationDispense,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final notifier = ref.read(timelineProvider.notifier);

    return Padding(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final type in _filterableTypes) ...[
                  FilterChip(
                    label: Text(_typeLabel(l10n, type)),
                    selected: state.typeFilters.contains(type),
                    showCheckmark: false,
                    avatar: Icon(_typeIcon(type), size: 16),
                    onSelected: (_) => notifier.toggleTypeFilter(
                      type,
                      errorMessage: l10n.timelineLoadError,
                    ),
                  ),
                  SizedBox(width: dimens.xs),
                ],
                ActionChip(
                  avatar: const Icon(Symbols.calendar_month, size: 16),
                  label: Text(l10n.timelineFilterDate),
                  onPressed: () => _pickDateRange(context, ref),
                ),
                SizedBox(width: dimens.xs),
                if (state.facilityIds.isNotEmpty)
                  ActionChip(
                    avatar: const Icon(Symbols.location_on, size: 16),
                    label: Text(l10n.timelineFilterFacility),
                    onPressed: () => _pickFacility(context, ref, state),
                  ),
              ],
            ),
          ),
          if (state.hasActiveFilters) ...[
            SizedBox(height: dimens.xs),
            Wrap(
              spacing: dimens.xs,
              runSpacing: dimens.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final type in state.typeFilters)
                  InputChip(
                    label: Text(_typeLabel(l10n, type)),
                    onDeleted: () => notifier.toggleTypeFilter(
                      type,
                      errorMessage: l10n.timelineLoadError,
                    ),
                  ),
                if (state.dateRange != null)
                  InputChip(
                    label: Text(_dateRangeLabel(state.dateRange!)),
                    onDeleted: () => notifier.setDateRange(
                      null,
                      errorMessage: l10n.timelineLoadError,
                    ),
                  ),
                if (state.facilityFilter != null)
                  InputChip(
                    label: Text(l10n.timelineFilterFacility),
                    onDeleted: () => notifier.setFacilityFilter(
                      null,
                      errorMessage: l10n.timelineLoadError,
                    ),
                  ),
                TextButton(
                  onPressed: () => notifier.clearFilters(
                    errorMessage: l10n.timelineLoadError,
                  ),
                  child: Text(l10n.timelineClearFilters),
                ),
              ],
            ),
          ],
          if (state.reloading)
            Padding(
              padding: EdgeInsetsDirectional.only(top: dimens.xs),
              child: LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: colors.accentSoft,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickDateRange(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: now,
      initialDateRange: state.dateRange,
    );
    if (picked == null || !context.mounted) return;
    await ref
        .read(timelineProvider.notifier)
        .setDateRange(picked, errorMessage: l10n.timelineLoadError);
  }

  Future<void> _pickFacility(
    BuildContext context,
    WidgetRef ref,
    TimelineState state,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(dimens.radiusXl),
        ),
      ),
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsetsDirectional.all(dimens.md),
          children: [
            Text(
              l10n.timelineFilterFacility,
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
            SizedBox(height: dimens.sm),
            for (final id in state.facilityIds)
              ListTile(
                leading: const Icon(Symbols.location_on),
                title: Text(_facilityLabel(l10n, id)),
                selected: id == state.facilityFilter,
                onTap: () => Navigator.of(sheetContext).pop(id),
              ),
          ],
        ),
      ),
    );
    if (selected == null || !context.mounted) return;
    await ref
        .read(timelineProvider.notifier)
        .setFacilityFilter(selected, errorMessage: l10n.timelineLoadError);
  }

  String _dateRangeLabel(DateTimeRange range) {
    final fmt = AppDateFormat.of('d MMM');
    return '${fmt.format(range.start)} – ${fmt.format(range.end)}';
  }
}

/// The scrollable timeline list — renders per the active [TimelineLayout].
class _TimelineList extends StatelessWidget {
  const _TimelineList({required this.state});

  final TimelineState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    switch (state.layout) {
      case TimelineLayout.unifiedReverseChron:
        return ListView(
          padding: EdgeInsetsDirectional.all(dimens.md),
          children: [
            for (final entry in state.entries)
              Padding(
                padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
                child: _EntryRow(entry: entry, framed: true),
              ),
          ],
        );

      case TimelineLayout.groupedByVisit:
        return ListView(
          padding: EdgeInsetsDirectional.all(dimens.md),
          children: [
            for (final group in _groupByVisit(state.entries))
              Padding(
                padding: EdgeInsetsDirectional.only(bottom: dimens.md),
                child: _VisitCard(group: group),
              ),
          ],
        );

      case TimelineLayout.sectionedByType:
        return ListView(
          padding: EdgeInsetsDirectional.all(dimens.md),
          children: [
            for (final type in _typeOrder)
              if (_entriesOfType(state.entries, type).isNotEmpty) ...[
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    top: dimens.sm,
                    bottom: dimens.sm,
                  ),
                  child: Text(
                    _typeLabel(l10n, type),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final entry in _entriesOfType(state.entries, type))
                  Padding(
                    padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
                    child: _EntryRow(entry: entry, framed: true),
                  ),
              ],
          ],
        );
    }
  }

  static const _typeOrder = [
    TimelineEntryType
        .orderRequest, // action-needed items surface first in the sectioned view
    TimelineEntryType.encounter,
    TimelineEntryType.report,
    TimelineEntryType.prescription,
    // D6-21: directly after its prescription — a fill is the answer to the script
    // above it, and a type-section list that omitted it would silently swallow
    // every dispense in the sectioned layout while the other two layouts showed it.
    TimelineEntryType.medicationDispense,
    TimelineEntryType.vital,
    TimelineEntryType.selfReported,
  ];

  // Entries of one type for the sectioned-by-type layout. A Vault-locked row
  // keeps its emitted `entryType` (only its TITLE is masked), so it is grouped
  // under its own type here — never silently hidden (D3-07).
  List<TimelineEntry> _entriesOfType(
    List<TimelineEntry> entries,
    TimelineEntryType type,
  ) => entries.where((e) => e.entryType == type).toList(growable: false);
}

/// A grouping of entries under one visit/day (Option A visit card).
class _VisitGroup {
  const _VisitGroup({
    required this.facilityId,
    required this.date,
    required this.entries,
  });

  final String? facilityId;
  final DateTime? date;
  final List<TimelineEntry> entries;
}

/// Groups entries by (facility, calendar-day) so co-located same-day records
/// render under one Option A visit card (reverse-chron by the group's date).
List<_VisitGroup> _groupByVisit(List<TimelineEntry> entries) {
  final map = <String, List<TimelineEntry>>{};
  final order = <String>[];
  for (final e in entries) {
    final day = e.occurredAt == null
        ? 'nodate'
        : '${e.occurredAt!.year}-${e.occurredAt!.month}-${e.occurredAt!.day}';
    final key = '${e.facilityId ?? 'nofac'}|$day';
    (map[key] ??= (order..add(key), <TimelineEntry>[]).$2).add(e);
  }
  return [
    for (final key in order)
      _VisitGroup(
        facilityId: map[key]!.first.facilityId,
        date: map[key]!.first.occurredAt,
        entries: map[key]!,
      ),
  ];
}

/// An Option A **Visit card** (UI-SPEC §2): 16px radius, 1px hairline border,
/// soft elevation, a facility + date header + a visit-type pill, item rows below.
class _VisitCard extends StatelessWidget {
  const _VisitCard({required this.group});

  final _VisitGroup group;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Symbols.local_hospital, size: 18, color: colors.primary),
                SizedBox(width: dimens.xs),
                Expanded(
                  child: Text(
                    _facilityLabel(l10n, group.facilityId),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  _dateLabel(l10n, group.date),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
            SizedBox(height: dimens.sm),
            for (final entry in group.entries)
              _EntryRow(entry: entry, framed: false),
          ],
        ),
      ),
    );
  }
}

/// One timeline row (UI-SPEC §2 row anatomy): a leading type icon in an
/// `accentSoft` tile · a content column holding title + facility + date + the
/// row's chips (neutral status, self-authored, action-needed, vault item) · a
/// chevron → the lightweight detail sheet. Only the tile and the chevron are
/// non-flex siblings of the content column, so nothing competes with the title
/// for width. Vault-locked rows render masked.
class _EntryRow extends ConsumerWidget {
  const _EntryRow({required this.entry, required this.framed});

  final TimelineEntry entry;

  /// When true the row draws its own hairline frame (unified / sectioned
  /// layouts); when false it is an item row inside a visit card.
  final bool framed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final scheme = Theme.of(context).colorScheme;
    final dimens = context.wumiDimens;

    // Per-item Vault reveal (founder 2026-07-10). A vaulted MEMBER row is a masked
    // "Protected record" placeholder UNLESS the owner has explicitly revealed THIS
    // item this session (its id is in revealedVaultProvider) AND the server actually
    // returned its real content (`is_vaulted=false` — a live grant). So unlocking
    // ONE item reveals only that item (it resolves to a normal card + a "Vault item"
    // tag), while every OTHER vaulted item stays masked and needs its own PIN; a
    // stale reveal after the grant expires (`is_vaulted` flips true) safely re-masks.
    final revealed = ref.watch(revealedVaultProvider);
    final masked = entry.isVaulted ||
        (entry.isVaultMember && !revealed.contains(entry.resourceId));
    final title = masked ? l10n.timelineVaultLockedTitle : entry.title;

    // Every chip this row carries — status AND provenance — collected once so
    // they render together INSIDE the content column (see the Wrap below).
    final chips = <Widget>[
      if (!masked && (entry.isProvisional || (entry.status?.trim().isNotEmpty ?? false)))
        _StatusChip(status: entry.status?.trim() ?? '', provisional: entry.isProvisional),
      if (entry.isSelfAuthored && !masked) const _SelfAuthoredBadge(),
      // A provider-placed patient-fulfillable order (DF-46) is ACTIONABLE —
      // badge it so it reads as "you need to do this".
      if (entry.entryType == TimelineEntryType.orderRequest && !masked)
        const _ActionNeededBadge(),
      // A REVEALED vault item is a normal card marked with a "Vault item" tag,
      // so the owner always knows it is protected even while it is unlocked
      // (founder per-item model, 2026-07-10).
      if (entry.isVaultMember && !masked) const _VaultItemBadge(),
    ];

    final row = InkWell(
      borderRadius: BorderRadius.circular(dimens.radiusMd),
      onTap: () => _onTap(context, ref, masked),
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(vertical: dimens.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _IconTile(
              icon: masked ? Symbols.lock : _typeIcon(entry.entryType),
              // On the frosted (accentSoft) vaulted row, put the lock tile on the
              // surface so it stays legible against the tinted background.
              bgColor: masked ? scheme.surface : null,
            ),
            SizedBox(width: dimens.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: masked ? colors.primary : null,
                      fontWeight: masked ? FontWeight.w600 : null,
                    ),
                  ),
                  SizedBox(height: dimens.xs / 2),
                  Text(
                    masked
                        ? l10n.timelineVaultLockedHint
                        : _metaLine(l10n, entry),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  // Status + provenance chips live INSIDE the content column,
                  // never beside it. As non-flex siblings of the `Expanded` the
                  // status chip was measured at its intrinsic width FIRST and
                  // left the title 83–126dp on a 360dp handset, so a coded title
                  // like "Hemoglobin A1c/Hemoglobin.total in Blood" (seeded,
                  // `seed.sql`) broke MID-WORD. This is the founder-approved
                  // f9182ae row shape — gutter | content | caret, everything
                  // else inside the content column — which returns the title
                  // ~212dp so it wraps at SPACES. The title deliberately carries
                  // no maxLines/overflow: clinical identity never truncates.
                  if (chips.isNotEmpty) ...[
                    SizedBox(height: dimens.xs),
                    Wrap(
                      spacing: dimens.xs,
                      runSpacing: dimens.xs,
                      children: chips,
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: dimens.sm),
            Icon(
              masked ? Symbols.lock : Symbols.chevron_right,
              size: 20,
              color: masked ? colors.primary : colors.textSecondary,
            ),
          ],
        ),
      ),
    );

    // A vaulted row gets the frosted-lite "Protected" treatment (accentSoft fill +
    // a subtle primary outline) in BOTH the framed and in-card cases — founder-
    // approved 2026-07-09 (option A: no BackdropFilter → perf-safe on low-end
    // Android; the design system scopes real blur to Trends + the Vault gate).
    if (masked) {
      return Padding(
        padding: framed
            ? EdgeInsetsDirectional.zero
            : EdgeInsetsDirectional.symmetric(vertical: dimens.xs / 2),
        child: Material(
          color: colors.accentSoft,
          borderRadius: BorderRadius.circular(dimens.radiusLg),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(dimens.radiusLg),
              border: Border.all(color: colors.primary.withValues(alpha: 0.3)),
            ),
            padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.md),
            child: row,
          ),
        ),
      );
    }

    if (!framed) return row;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(color: colors.border),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(horizontal: dimens.md),
        child: row,
      ),
    );
  }

  Future<void> _onTap(BuildContext context, WidgetRef ref, bool masked) async {
    // A NON-masked row (a normal record, or an already-revealed vault item) → open
    // its detail sheet directly.
    if (!masked) {
      TimelineDetailSheet.show(context, entry);
      return;
    }
    // A MASKED vault item → present the INLINE PIN step-up sheet (founder per-item
    // model, 2026-07-10). On a correct PIN, reveal ONLY THIS item (add its id to
    // revealedVaultProvider) and refetch the timeline so the server returns its real
    // content — the row then resolves IN PLACE to a normal card + a "Vault item" tag
    // (a second tap opens its detail). Every OTHER vaulted item stays masked and
    // needs its own PIN. Capture the STABLE container BEFORE the awaits — this row
    // rebuilds when the reveal + refetch land, so its own context/ref must not be
    // used afterward.
    final container = ProviderScope.containerOf(context, listen: false);
    final resourceId = entry.resourceId;

    final unlocked = await VaultStepUpSheet.show(context);
    if (unlocked != true) return;

    container.read(revealedVaultProvider.notifier).reveal(resourceId);
    // Refetch so this row now carries its real content (the grant is live).
    await container.refresh(timelineProvider.future);
  }

  String _metaLine(AppLocalizations l10n, TimelineEntry entry) {
    final facility = _facilityLabel(l10n, entry.facilityId);
    final date = _dateLabel(l10n, entry.occurredAt);
    return '$facility · $date';
  }
}

/// The "Added by you · self-reported" badge (UI-SPEC §2): `accentSoft` tint,
/// `person_edit` icon, `primary` label — visually distinct from a
/// clinician-authored row, never styled as one.
///
/// Routed through the shared [StatusPill] (DF-71): the hand-rolled version was a
/// `Row(mainAxisSize.min)` whose `Text` sat in nothing, so in the bounded content
/// column its ~194dp natural width overflowed the ~126dp slot and clipped the
/// label. The pill brings the `Flexible` + ellipsis contract and the mode-adaptive
/// dark tint/border. The label moved `textSecondary` → `primary` at the same
/// time: `textSecondary` on `accentSoft` measures **4.34:1** in Sky light (below
/// the AA 4.5 floor), where `primary` measures 4.66–5.22:1 across the three light
/// themes and 5.9–7.2:1 in dark. It also now matches `_SelfBadge` on the medical-
/// info screen, which this badge's docs have always claimed to be twinned with.
class _SelfAuthoredBadge extends StatelessWidget {
  const _SelfAuthoredBadge();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    return StatusPill(
      label: l10n.timelineSelfAuthoredBadge,
      fg: colors.primary,
      lightTint: colors.accentSoft,
      icon: Symbols.person_edit,
    );
  }
}

/// The "Requested by your provider — add the result" badge (DF-46) on a
/// patient-fulfillable order row — `labAbnormal` (amber) tint + `assignment_late`
/// icon + text (color + icon + text, never color-only), visually distinct from a
/// clinician record. Signals the row is ACTIONABLE (the fulfil-via-upload
/// write-storage lands in Plan 07; this surfaces the request + the seam).
///
/// Deliberately NOT a [StatusPill]: the pill is single-line + ellipsis, and this
/// label is a 43-character INSTRUCTION, not a status word. At every phone width
/// the pill clipped it to "Requested by your…", and the clause that says what to
/// DO exists nowhere else in the app — `TimelineDetailSheet`'s `orderRequest`
/// branch renders no badge at all, and this is the string's only call site. So
/// the text WRAPS instead (founder rule: an action the patient must take is never
/// truncated) on the same mode-adaptive tint + border every status surface uses,
/// via the shared [statusTintBg] / [statusTintBorder] helpers.
class _ActionNeededBadge extends StatelessWidget {
  const _ActionNeededBadge();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.sm,
        vertical: dimens.xs / 2,
      ),
      decoration: BoxDecoration(
        color: statusTintBg(
          context,
          fg: colors.labAbnormal,
          lightTint: colors.labAbnormalBg,
        ),
        borderRadius: BorderRadius.circular(dimens.radiusSm),
        border: statusTintBorder(context, colors.labAbnormal),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        // `start` so the glyph sits on the first line of the wrapped sentence.
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.assignment_late, size: 14, color: colors.labAbnormal),
          SizedBox(width: dimens.xs / 2),
          // Flexible + NO maxLines: the sentence wraps rather than overflowing
          // (a bare `Text` in a `mainAxisSize.min` Row takes its natural width
          // and throws RenderFlex) and rather than ellipsizing.
          Flexible(
            child: Text(
              l10n.timelineOrderRequestBadge,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.labAbnormal,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The "Vault item" tag on a REVEALED vault record (founder per-item model,
/// 2026-07-10) — a small `accentSoft` chip with a `lock_open` glyph, so the owner
/// always knows an unlocked record is still protected. Color + icon + text
/// (never color-only, WCAG 1.4.1).
///
/// Routed through the shared [StatusPill] (DF-71) — the hand-rolled version was
/// the same unwrapped-`Text`-in-a-`mainAxisSize.min`-Row shape as the
/// self-authored badge: ~90dp natural against a column that narrows to ~84dp on
/// a 320dp handset (and further under Android font scaling, which this app never
/// clamps), with no `Flexible` to degrade gracefully — overflow or nothing. The
/// `primary`/`accentSoft` pairing and the glyph are unchanged.
class _VaultItemBadge extends StatelessWidget {
  const _VaultItemBadge();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    return StatusPill(
      label: l10n.timelineVaultItemBadge,
      fg: colors.primary,
      lightTint: colors.accentSoft,
      icon: Symbols.lock_open,
    );
  }
}

/// A NEUTRAL status chip for the source row's FHIR resource status (finished /
/// final / active / …). Always color + icon + text (WCAG 1.4.1), never
/// color-only. This is the RESOURCE lifecycle status — NOT a lab-result
/// clinical status (the D3-33 normal/abnormal/critical hues + chart markers are
/// owned by the trends surface, Plan 03-05); so this uses the neutral
/// `textSecondary`/`primary` tokens, not the clinical slots.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status, required this.provisional});

  final String status;
  final bool provisional;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;

    // Completed/terminal resource states read as done (normal/green slot); everything
    // else stays neutral (slate/pending slot). Route through the shared AA-safe
    // StatusPill — the old hand-rolled 0.14 tint over the neutral textSecondary fg was
    // sub-AA in both modes (W-10). Meaning is carried by color + icon + the label text.
    final isDone = !provisional &&
        const {'finished', 'final', 'completed', 'active'}.contains(status);
    final fg = isDone ? colors.labNormal : colors.pending;
    final tint = isDone ? colors.labNormalBg : colors.pendingBg;
    final icon = isDone ? Symbols.check_circle : Symbols.schedule;

    // No trailing padding: the chip now lives in the content column's Wrap,
    // which owns the inter-chip spacing (it used to sit beside the chevron and
    // needed its own gap).
    final statusLabel = _statusLabel(status);
    final l10n = AppLocalizations.of(context)!;
    final label = switch ((provisional, statusLabel)) {
      (false, _) => statusLabel,
      (true, '') => l10n.timelineProvisional,
      _ => l10n.timelineProvisionalStatus(statusLabel),
    };
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: StatusPill(
        label: label,
        fg: fg,
        lightTint: tint,
        icon: icon,
      ),
    );
  }

  // A human-cased status label from the FHIR resource-status token. Kept simple
  // (title-case the wire token) — these are stable FHIR enums, not free text.
  String _statusLabel(String status) {
    if (status.isEmpty) return status;
    final cleaned = status.replaceAll('-', ' ');
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }
}

/// A leading type-icon tile (`accentSoft` bg + a `primary` Material Symbol).
class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon, this.bgColor});

  final IconData icon;

  /// Overrides the default `accentSoft` tile fill — used by the frosted vaulted
  /// row so the lock tile stays legible on the `accentSoft` row background.
  final Color? bgColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: bgColor ?? colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusMd),
      ),
      child: Icon(icon, size: 20, color: colors.primary),
    );
  }
}

// ── Shared type/facility/date helpers (top-level so every widget above reuses
//    the same mapping — no drift) ─────────────────────────────────────────────

IconData _typeIcon(TimelineEntryType type) => switch (type) {
  TimelineEntryType.encounter => Symbols.stethoscope,
  TimelineEntryType.report => Symbols.lab_panel,
  TimelineEntryType.prescription => Symbols.medication,
  TimelineEntryType.vital => Symbols.monitor_heart,
  TimelineEntryType.selfReported => Symbols.person_edit,
  TimelineEntryType.orderRequest => Symbols.science,
  // D6-21: the drug the patient actually COLLECTED — distinct from
  // Symbols.medication (the prescription that authorised it), because a
  // prescription and its fill are two different rows in the same list.
  TimelineEntryType.medicationDispense => Symbols.pill,
};

String _typeLabel(AppLocalizations l10n, TimelineEntryType type) =>
    switch (type) {
      TimelineEntryType.encounter => l10n.timelineTypeEncounter,
      TimelineEntryType.report => l10n.timelineTypeReport,
      TimelineEntryType.prescription => l10n.timelineTypePrescription,
      TimelineEntryType.vital => l10n.timelineTypeVital,
      TimelineEntryType.selfReported => l10n.timelineTypeSelfReported,
      TimelineEntryType.orderRequest => l10n.timelineTypeOrderRequest,
      TimelineEntryType.medicationDispense =>
        l10n.timelineTypeMedicationDispense,
    };

String _dateLabel(AppLocalizations l10n, DateTime? date) =>
    date == null ? l10n.timelineNoDate : AppDateFormat.of('d MMM yyyy').format(date);

// The timeline RPC returns only `facility_id` (a UUID), never a facility name;
// a name-resolution join is a later plan's concern. So we show a NEUTRAL
// localized label (never a raw UUID — ENGINEERING.md §2, no misleading data): a
// present id → "Care facility", an absent id → "No facility recorded". The raw
// id is still used as the grouping/filter KEY (below), just not as display text.
String _facilityLabel(AppLocalizations l10n, String? facilityId) =>
    facilityId == null
    ? l10n.timelineUnknownFacility
    : l10n.timelineFacilityGeneric;
