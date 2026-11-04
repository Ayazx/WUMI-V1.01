import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/access_receipt.dart';
import '../providers/access_history_provider.dart';

/// The **Access history** surface (CONSENT-04, UI-SPEC §8) — Treatment
/// **B · Warm Depth**, the **P7 access-history** reverse-chron receipt list.
///
/// A READ-ONLY projection over `api_get_my_access_history` (…0054): the patient
/// sees exactly WHO accessed or changed THEIR record and WHEN, as enriched
/// receipts in the P7 voice ("Dr. Ayesha Khan (Doctor · City Clinic) viewed your
/// lab reports — 14 Jun 2026, 3:09 PM."). Emergency / break-glass entries are
/// flagged HIGH-visibility (D3-24): a CRITICAL-toned banner chip (icon + label,
/// never colour-only) and a stand-out row. Filter chips (All / Views / Changes /
/// Emergency) re-query; load-more paginates. The audit log stays REVOKE'd at the
/// DB — this screen only reads the owner-scoped projection.
class AccessHistoryScreen extends ConsumerWidget {
  const AccessHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final asyncState = ref.watch(accessHistoryProvider);

    // Dispatch prioritizes the terminal states over a refined-loading: an
    // errored initial load surfaces the error state (even while Riverpod holds
    // it as AsyncLoading(hasError) mid-resolution) — never a skeleton that spins
    // forever on a genuinely-failed load. Once data exists, the body owns its
    // own inline reloading/error affordances (a filter re-query never blanks).
    final Widget child;
    if (asyncState.hasValue) {
      child = _AccessHistoryBody(state: asyncState.requireValue);
    } else if (asyncState.hasError) {
      child = _AccessHistoryError(l10n: l10n, ref: ref);
    } else {
      child = const _AccessHistorySkeleton();
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.accessHistoryTitle)),
      body: SafeArea(child: child),
    );
  }
}

/// The loading state (UI-SPEC §8): skeleton receipt rows (calm, non-spinner).
class _AccessHistorySkeleton extends StatelessWidget {
  const _AccessHistorySkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        for (var i = 0; i < 6; i++)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
            child: Container(
              height: 72,
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(dimens.radiusLg),
              ),
            ),
          ),
      ],
    );
  }
}

/// The error state (UI-SPEC §8): the specific load-error copy + a Retry button.
class _AccessHistoryError extends StatelessWidget {
  const _AccessHistoryError({required this.l10n, required this.ref});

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
              l10n.accessHistoryLoadError,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            SizedBox(height: dimens.lg),
            FilledButton.icon(
              onPressed: () => ref.invalidate(accessHistoryProvider),
              icon: const Icon(Symbols.refresh),
              label: Text(l10n.accessHistoryRetry),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccessHistoryBody extends ConsumerWidget {
  const _AccessHistoryBody({required this.state});

  final AccessHistoryState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    // Whether any break-glass entry is present in the CURRENT (filtered) feed —
    // drives the top HIGH-visibility banner (D3-24).
    final hasBreakGlass = state.receipts.any((r) => r.isBreakGlass);

    return Column(
      children: [
        _FilterBar(state: state),
        if (hasBreakGlass) const _BreakGlassBanner(),
        if (state.actionError != null)
          Padding(
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: dimens.md,
              vertical: dimens.xs,
            ),
            child: _InlineError(message: state.actionError!),
          ),
        Expanded(
          child: state.receipts.isEmpty
              ? _AccessHistoryEmpty(
                  l10n: l10n,
                  filtered: state.filter != AccessFilter.all,
                )
              : _ReceiptList(state: state),
        ),
      ],
    );
  }
}

/// The empty state (UI-SPEC §8 Copywriting Contract, verbatim). When a filter is
/// active but matches nothing, the same calm copy is shown (the filter chips stay
/// above so the user can widen back to All).
class _AccessHistoryEmpty extends StatelessWidget {
  const _AccessHistoryEmpty({required this.l10n, required this.filtered});

  final AppLocalizations l10n;
  final bool filtered;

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
            Icon(
              filtered ? Symbols.filter_alt_off : Symbols.history,
              size: 64,
              color: colors.primary,
            ),
            SizedBox(height: dimens.lg),
            Text(
              filtered
                  ? l10n.accessHistoryEmptyFiltered
                  : l10n.accessHistoryEmpty,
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

/// The filter chips (UI-SPEC §8): "All / Views / Changes / Emergency" — the
/// selected chip = `primary`. Each re-queries the RPC for its category.
class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.state});

  final AccessHistoryState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final notifier = ref.read(accessHistoryProvider.notifier);

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        dimens.md,
        dimens.sm,
        dimens.md,
        dimens.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final filter in AccessFilter.values) ...[
                  ChoiceChip(
                    label: Text(_filterLabel(l10n, filter)),
                    selected: state.filter == filter,
                    showCheckmark: false,
                    avatar: Icon(_filterIcon(filter), size: 16),
                    onSelected: (_) => notifier.setFilter(
                      filter,
                      errorMessage: l10n.accessHistoryLoadError,
                    ),
                  ),
                  SizedBox(width: dimens.xs),
                ],
              ],
            ),
          ),
          if (state.loadingMore)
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
}

/// The D3-24 HIGH-visibility break-glass banner — a CRITICAL-toned chip (icon +
/// "Emergency access" label, NEVER colour-only), surfacing that an emergency
/// access appears in the list. Uses the `labCritical` clinical token.
class _BreakGlassBanner extends StatelessWidget {
  const _BreakGlassBanner();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Padding(
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: dimens.md,
        vertical: dimens.xs,
      ),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: EdgeInsetsDirectional.all(dimens.md),
          decoration: BoxDecoration(
            color: colors.labCritical.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(dimens.radiusMd),
            border: Border.all(color: colors.labCritical),
          ),
          child: Row(
            children: [
              Icon(Symbols.emergency, size: 20, color: colors.labCritical),
              SizedBox(width: dimens.sm),
              Expanded(
                child: Text(
                  l10n.accessHistoryBreakGlassBanner,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.labCritical,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The scrollable reverse-chron receipt list, with a load-more footer that
/// appends the next page on tap (and via a near-end scroll trigger).
class _ReceiptList extends ConsumerWidget {
  const _ReceiptList({required this.state});

  final AccessHistoryState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        // Infinite scroll: when the user nears the end, request the next page.
        if (notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 240 &&
            state.hasMore &&
            !state.loadingMore) {
          ref
              .read(accessHistoryProvider.notifier)
              .loadMore(errorMessage: l10n.accessHistoryLoadError);
        }
        return false;
      },
      child: ListView.separated(
        padding: EdgeInsetsDirectional.all(dimens.md),
        itemCount: state.receipts.length + (state.hasMore ? 1 : 0),
        separatorBuilder: (_, __) => SizedBox(height: dimens.sm),
        itemBuilder: (context, index) {
          if (index >= state.receipts.length) {
            return _LoadMoreFooter(state: state);
          }
          return _ReceiptRow(receipt: state.receipts[index]);
        },
      ),
    );
  }
}

/// The load-more footer (UI-SPEC §8 pagination): a button that fetches the next
/// page; shows a spinner while loading.
class _LoadMoreFooter extends ConsumerWidget {
  const _LoadMoreFooter({required this.state});

  final AccessHistoryState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    if (state.loadingMore) {
      return Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    return Center(
      child: TextButton.icon(
        onPressed: () => ref
            .read(accessHistoryProvider.notifier)
            .loadMore(errorMessage: l10n.accessHistoryLoadError),
        icon: const Icon(Symbols.expand_more),
        label: Text(l10n.accessHistoryLoadMore),
      ),
    );
  }
}

/// One access-history receipt row (UI-SPEC §8 P7 voice). A leading event icon in
/// an `accentSoft` tile · the enriched sentence (actor name + role + facility +
/// friendly action + object) · the `intl`-formatted date + 12-hour time. A
/// break-glass row gets a stand-out treatment: a `labCritical` tinted tile + an
/// "Emergency access" chip (icon + label, never colour-only).
class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({required this.receipt});

  final AccessReceipt receipt;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    final isBreakGlass = receipt.isBreakGlass;
    final accent = isBreakGlass ? colors.labCritical : colors.primary;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusLg),
        side: BorderSide(
          color: isBreakGlass ? colors.labCritical : colors.border,
          width: isBreakGlass ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.all(dimens.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: isBreakGlass
                    ? colors.labCritical.withValues(alpha: 0.14)
                    : colors.accentSoft,
                borderRadius: BorderRadius.circular(dimens.radiusMd),
              ),
              child: Icon(
                _eventIcon(receipt.eventType),
                size: 20,
                color: accent,
              ),
            ),
            SizedBox(width: dimens.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _receiptSentence(l10n, receipt),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  SizedBox(height: dimens.xs / 2),
                  Text(
                    _dateTimeLabel(receipt.ts),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  if (isBreakGlass) ...[
                    SizedBox(height: dimens.xs),
                    const _EmergencyChip(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The per-row "Emergency access" chip (icon + label, never colour-only) — the
/// D3-24 stand-out treatment on a break-glass receipt row.
///
/// This is a thin naming wrapper over the SHARED [StatusPill], not a chip of its
/// own. It used to be a hand-rolled twin: the same padding / radius / min-Row /
/// size-14 icon / labelSmall-600 label, minus the two things that make a status
/// surface correct — the `Flexible` + ellipsis that stop a `mainAxisSize.min`
/// Row overflowing under a narrow parent, and [statusTintBg]'s mode-adaptive
/// background. It painted `labCritical.withValues(alpha: 0.14)` in BOTH modes,
/// which is exactly the wash `status_pill.dart` records as landing fg-text chips
/// at ~4.2:1 in dark — below the 4.5:1 AA floor this project mandates. Passing
/// the `labCritical` / `labCriticalBg` D3-33 PAIR to the shared pill gets the
/// light tint in light and the faint surface wash in dark (DF-71, memory
/// `reusable-widgets-shared`).
class _EmergencyChip extends StatelessWidget {
  const _EmergencyChip();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;

    return StatusPill(
      label: l10n.accessHistoryEmergencyChip,
      fg: colors.labCritical,
      lightTint: colors.labCriticalBg,
      icon: Symbols.emergency,
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: EdgeInsetsDirectional.all(dimens.md),
        decoration: BoxDecoration(
          color: colors.accentSoft,
          borderRadius: BorderRadius.circular(dimens.radiusMd),
        ),
        child: Row(
          children: [
            Icon(Symbols.error, size: 20, color: colors.labCritical),
            SizedBox(width: dimens.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: colors.labCritical),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Shared receipt-copy + mapping helpers (top-level so the row + chip reuse the
//    same mapping — no drift) ──────────────────────────────────────────────────

/// The P7 receipt sentence, composed from the enriched fields via localized
/// templates. Actor label = "{name} ({Role} · {Facility})" folding gracefully
/// when a part is missing (a system actor → a generic "Someone"; no facility →
/// name + role only). The verb + object come from the friendly event_type.
String _receiptSentence(AppLocalizations l10n, AccessReceipt r) {
  final actor = _actorLabel(l10n, r);
  final action = _actionPhrase(l10n, r.eventType);
  return l10n.accessHistoryReceiptLine(actor, action);
}

/// The enriched actor label — NAME + ROLE + FACILITY only (the RPC never returns
/// contact/PHI). Folds when parts are absent so the sentence always reads well.
String _actorLabel(AppLocalizations l10n, AccessReceipt r) {
  final name = r.actorName?.trim();
  final role = r.actorRole?.trim();
  final facility = r.facilityName?.trim();

  // A break-glass grant row may have no name/role (no role column on the grant);
  // fall back to a generic "Someone" so the emergency is never mislabelled.
  final displayName = (name != null && name.isNotEmpty)
      ? name
      : l10n.accessHistoryUnknownActor;

  final roleLabel = (role != null && role.isNotEmpty) ? _humanRole(role) : null;
  final hasFacility = facility != null && facility.isNotEmpty;

  if (roleLabel != null && hasFacility) {
    return l10n.accessHistoryActorFull(displayName, roleLabel, facility);
  }
  if (roleLabel != null) {
    return l10n.accessHistoryActorRole(displayName, roleLabel);
  }
  if (hasFacility) {
    return l10n.accessHistoryActorFacility(displayName, facility);
  }
  return displayName;
}

/// The friendly verb + object for a receipt (P7 voice), from the event type.
String _actionPhrase(AppLocalizations l10n, AccessEventType type) =>
    switch (type) {
      AccessEventType.viewed => l10n.accessHistoryActionViewed,
      AccessEventType.added => l10n.accessHistoryActionAdded,
      AccessEventType.updated => l10n.accessHistoryActionUpdated,
      AccessEventType.removed => l10n.accessHistoryActionRemoved,
      AccessEventType.breakGlass => l10n.accessHistoryActionBreakGlass,
      AccessEventType.consentChange => l10n.accessHistoryActionConsentChange,
    };

IconData _eventIcon(AccessEventType type) => switch (type) {
  AccessEventType.viewed => Symbols.visibility,
  AccessEventType.added => Symbols.add_circle,
  AccessEventType.updated => Symbols.edit,
  AccessEventType.removed => Symbols.delete,
  AccessEventType.breakGlass => Symbols.emergency,
  AccessEventType.consentChange => Symbols.key,
};

String _filterLabel(AppLocalizations l10n, AccessFilter filter) =>
    switch (filter) {
      AccessFilter.all => l10n.accessHistoryFilterAll,
      AccessFilter.views => l10n.accessHistoryFilterViews,
      AccessFilter.changes => l10n.accessHistoryFilterChanges,
      AccessFilter.emergency => l10n.accessHistoryFilterEmergency,
    };

IconData _filterIcon(AccessFilter filter) => switch (filter) {
  AccessFilter.all => Symbols.list,
  AccessFilter.views => Symbols.visibility,
  AccessFilter.changes => Symbols.edit,
  AccessFilter.emergency => Symbols.emergency,
};

/// A human-cased role label from the wire role token (`doctor` → "Doctor",
/// `lab_technician` → "Lab technician"). Stable authz role enums, not free text.
String _humanRole(String role) {
  final cleaned = role.replaceAll('_', ' ');
  if (cleaned.isEmpty) return cleaned;
  return cleaned[0].toUpperCase() + cleaned.substring(1);
}

/// `d MMM yyyy` + a 12-hour time (e.g. "14 Jun 2026, 3:09 PM") — the UI-SPEC §8
/// date/time contract via `intl`.
String _dateTimeLabel(DateTime ts) {
  final local = ts.toLocal();
  return '${AppDateFormat.of('d MMM yyyy').format(local)}, '
      '${AppDateFormat.of('h:mm a').format(local)}';
}
