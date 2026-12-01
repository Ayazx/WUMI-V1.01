import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_color_tokens.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/fresh_row_marker.dart';
import '../../../core/widgets/inbox_kit.dart';
import '../../../core/widgets/priority_chip.dart';
import '../../../core/widgets/reconnecting_banner.dart';
import '../../../core/widgets/soon_pill.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../../analytics/widgets/role_analytics_panel.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../../shell/widgets/shell_widgets.dart';
import '../data/pharmacy_inbox_repository.dart';
import '../domain/pharmacy_inbox.dart';
import '../providers/pharmacy_inbox_provider.dart';

/// The pharmacist home = the realtime prescription **inbox** (RX-03, D6-01..05/26/28;
/// UI-SPEC §1). Clones the shipped Phase-5 lab-inbox kit as the inbox body and mounts
/// the pharmacy `postgres_changes` channel here (via [pharmacyInboxProvider]),
/// subscribed to the masked `pharmacy_inbox_feed` projection (D6-39).
///
/// Built to the gate-approved composition (`phase6-01-pharmacy-inbox.html`, founder
/// 2026-07-17): Glass-Sky identity header (pharmacy · pharmacist + a cosmetic
/// notification bell) → 3 stat tiles (New / In progress / On-hold; New in `labCritical`
/// when a STAT waits) → pinned "Needs attention · N urgent" strip with inline
/// **Accept** → lanes (New / In progress / On hold) → the "N new prescriptions" live
/// pill → masked New rows (**App-ID · priority chip · COARSE class · time · inline
/// Accept — NO patient name, NO specific drug**, D6-28) → the honest DF-76 "Inventory —
/// Coming later" tile.
///
/// Tokens only (`context.wumiColors.*` / `context.wumiDimens.*` / Material Symbols) —
/// never a raw hex or magic number. Light + dark, WCAG-AA. Realtime motion (row-insert
/// accent wash, pill entrance) honours `MediaQuery.disableAnimations` — degrading to a
/// STATIC accent marker (not to nothing — founder-approved 2026-07-17: the wash IS the
/// "this row is new" signal).
///
/// A [ConsumerStatefulWidget] because the D6-26 buffer-vs-live-insert decision needs a
/// [ScrollController] to report "idle at top" to the notifier.
class PharmacistHomeScreen extends ConsumerStatefulWidget {
  const PharmacistHomeScreen({super.key});

  @override
  ConsumerState<PharmacistHomeScreen> createState() =>
      _PharmacistHomeScreenState();
}

class _PharmacistHomeScreenState extends ConsumerState<PharmacistHomeScreen> {
  final ScrollController _scroll = ScrollController();

  /// Offset (px) under which the list counts as "idle at the top" — an arrival then
  /// inserts live; above it, arrivals buffer behind the "N new prescriptions" pill.
  static const double _idleTopThreshold = 24;

  /// Owns which New rows count as "just arrived", and for how long. The lab
  /// inbox uses the same tracker — one implementation, so the two arrival
  /// treatments cannot drift apart again (M-006).
  late final FreshRowTracker _fresh;

  bool _atTop = true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // A dwell expiring is the ONLY thing that retires a marker, so it has to be
    // able to ask for the rebuild that drops it.
    _fresh = FreshRowTracker(
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  void _onScroll() {
    final atTop = !_scroll.hasClients || _scroll.offset <= _idleTopThreshold;
    if (atTop != _atTop) {
      _atTop = atTop;
      ref.read(pharmacyInboxProvider.notifier).setIdleAtTop(atTop);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _fresh.dispose();
    super.dispose();
  }

  /// "N new prescriptions" pill tap — flush the buffer (refetch) then scroll to top.
  Future<void> _flushNewScripts() async {
    await ref.read(pharmacyInboxProvider.notifier).flushNewScripts();
    if (!mounted || !_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }

  /// Inline **Accept** — routes the atomic claim through the keepAlive REPOSITORY
  /// (never an autoDispose notifier method from a row — DF-56/DF-63 / T-06-24),
  /// capturing messenger + repo + notifier BEFORE the await, then reconciles. A losing
  /// claim (`claimed:false`) is not an error — it shows "Another pharmacy just accepted
  /// this prescription" and the reconcile drops the row.
  Future<void> _accept(PharmacyScriptRow row) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(pharmacyInboxRepositoryProvider);
    final notifier = ref.read(pharmacyInboxProvider.notifier);
    try {
      final result = await repo.accept(
        row.id,
        errorMessage: l10n.pharmacyInboxAcceptError,
      );
      await notifier.refresh();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              result.claimed
                  ? l10n.pharmacyInboxAcceptSuccess
                  : l10n.pharmacyInboxAcceptLost,
            ),
          ),
        );
    } on PharmacyInboxException catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final email = ref.watch(authStateProvider).value?.email ?? '';
    final name = shellDisplayNameFromEmail(
      email,
      fallback: l10n.rolePharmacist,
    );
    final reduceMotion = shellReduceMotion(context);

    final async = ref.watch(pharmacyInboxProvider);
    final inbox = async.value;
    final newCount = inbox?.newCount ?? 0;
    final reconnecting =
        inbox?.connection == PharmacyInboxConnection.reconnecting;

    return Column(
      children: [
        ShellGlassHeader(
          greeting: l10n.shellGreeting(name),
          roleLabel: l10n.rolePharmacist,
          action: _NotificationBell(
            label: l10n.pharmacyInboxNotificationsLabel,
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              RefreshIndicator(
                onRefresh: () =>
                    ref.read(pharmacyInboxProvider.notifier).refresh(),
                child: async.when(
                  loading: () => const _PharmacyInboxSkeleton(),
                  error: (_, __) => _PharmacyInboxError(
                    onRetry: () =>
                        ref.read(pharmacyInboxProvider.notifier).refresh(),
                  ),
                  data: (inbox) => _InboxBody(
                    inbox: inbox,
                    controller: _scroll,
                    onAccept: _accept,
                    freshIds: _fresh.compute(
                      inbox.newScripts.map((s) => s.id),
                    ),
                    reduceMotion: reduceMotion,
                  ),
                ),
              ),
              // Top overlay: the quiet reconnecting affordance + the "N new
              // prescriptions" live pill (announced live-region), never covering the
              // list interactively.
              PositionedDirectional(
                top: dimens.sm,
                start: dimens.md,
                end: dimens.md,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (reconnecting)
                      ReconnectingBanner(label: l10n.pharmacyInboxReconnecting),
                    if (newCount > 0) ...[
                      if (reconnecting) SizedBox(height: dimens.xs),
                      NewItemsPill(
                        label: l10n.pharmacyInboxNewPrescriptions(newCount),
                        onTap: _flushNewScripts,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

}

// ── The cosmetic header notification bell (Phase 10 owns the real center) ──────
// Honest per UI-SPEC §5 / the DF-76 honesty rule: NOT a button (no dead tap) and NO
// unread dot (no notification read wired this phase) — a decorative icon with an
// announced "Notifications — coming soon" semantic.
class _NotificationBell extends StatelessWidget {
  const _NotificationBell({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: const Icon(Symbols.notifications, color: AppColorTokens.white),
    );
  }
}

// ── The scrollable inbox body (stat tiles + attention strip + lanes + Inventory) ─
class _InboxBody extends StatelessWidget {
  const _InboxBody({
    required this.inbox,
    required this.controller,
    required this.onAccept,
    required this.freshIds,
    required this.reduceMotion,
  });

  final PharmacyInbox inbox;
  final ScrollController controller;
  final Future<void> Function(PharmacyScriptRow) onAccept;
  final Set<String> freshIds;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    return ListView(
      controller: controller,
      // AlwaysScrollable so pull-to-refresh fires even on a short list (M-029).
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        _PharmacyStatTiles(inbox: inbox),
        SizedBox(height: dimens.md),
        if (inbox.hasNeedsAttention) ...[
          _NeedsAttention(
            inbox: inbox,
            onAccept: onAccept,
            freshIds: freshIds,
            reduceMotion: reduceMotion,
          ),
          SizedBox(height: dimens.md),
        ],
        if (inbox.isEmpty)
          const _PharmacyInboxEmpty()
        else ...[
          InboxLane<PharmacyScriptRow>(
            label: l10n.pharmacyInboxLaneNew,
            icon: Symbols.inbox,
            rows: inbox.newScripts,
            emptyText: l10n.pharmacyInboxEmptyTitle,
            rowBuilder: (row) => _InboxRow(
              row: row,
              trailing: AcceptButton(
                label: l10n.pharmacyInboxAccept,
                onAccept: () => onAccept(row),
              ),
              isFresh: freshIds.contains(row.id),
              reduceMotion: reduceMotion,
              card: true,
            ),
          ),
          if (inbox.inProgress.isNotEmpty) ...[
            SizedBox(height: dimens.md),
            InboxLane<PharmacyScriptRow>(
              label: l10n.pharmacyInboxLaneInProgress,
              icon: Symbols.pending_actions,
              rows: inbox.inProgress,
              emptyText: '',
              rowBuilder: (row) => _InboxRow(
                row: row,
                trailing: StatusPill(
                  label: l10n.pharmacyInboxLaneInProgress,
                  fg: context.wumiColors.labNormal,
                  lightTint: context.wumiColors.labNormalBg,
                  icon: Symbols.check,
                ),
                isFresh: false,
                reduceMotion: reduceMotion,
                card: true,
              ),
            ),
          ],
          if (inbox.onHold.isNotEmpty) ...[
            SizedBox(height: dimens.md),
            InboxLane<PharmacyScriptRow>(
              label: l10n.pharmacyInboxLaneOnHold,
              icon: Symbols.pause_circle,
              rows: inbox.onHold,
              emptyText: '',
              rowBuilder: (row) => _InboxRow(
                row: row,
                trailing: StatusPill(
                  label: l10n.pharmacyInboxLaneOnHold,
                  fg: context.wumiColors.labAbnormal,
                  lightTint: context.wumiColors.labAbnormalBg,
                  icon: Symbols.pause_circle,
                ),
                isFresh: false,
                reduceMotion: reduceMotion,
                card: true,
              ),
            ),
          ],
        ],
        SizedBox(height: dimens.md),
        // DF-76 — the Inventory feature is deferred (not excluded, D6-32). An HONEST
        // disabled "Coming later" tile: no tap affordance at all (not a dead tap).
        const _InventoryComingLaterTile(),
        SizedBox(height: dimens.md),
        const RoleAnalyticsPanel(roleView: 'pharmacy', silentOnError: true),
      ],
    );
  }
}

// ── The three real-count stat tiles (New count reddened if a STAT waits) ───────
class _PharmacyStatTiles extends StatelessWidget {
  const _PharmacyStatTiles({required this.inbox});

  final PharmacyInbox inbox;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    // New count turns red (labCritical) when any STAT waits (composition ①).
    final newColor = inbox.hasStatWaiting ? colors.labCritical : colors.primary;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _PharmacyStatTile(
              label: l10n.pharmacyInboxLaneNew,
              value: '${inbox.newCountLane}',
              valueColor: newColor,
            ),
          ),
          SizedBox(width: dimens.sm),
          Expanded(
            child: _PharmacyStatTile(
              label: l10n.pharmacyInboxLaneInProgress,
              value: '${inbox.inProgressCount}',
              valueColor: colors.primary,
            ),
          ),
          SizedBox(width: dimens.sm),
          Expanded(
            child: _PharmacyStatTile(
              label: l10n.pharmacyInboxLaneOnHold,
              value: '${inbox.onHoldCount}',
              valueColor: colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _PharmacyStatTile extends StatelessWidget {
  const _PharmacyStatTile({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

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
              // Locked stat-callout weight is 600 (UI-SPEC Typography; the Phase-5
              // checker flagged a 700 override — not repeated here).
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: valueColor,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: dimens.xs),
            // NOT truncated. The label is what gives the number above it its
            // meaning, and the tile is only ~88dp wide, so "In progress"
            // ellipsised to "In progr…" somewhere around 1.3× system text
            // scale. `_PharmacyStatTiles` wraps the row in `IntrinsicHeight`,
            // so a second line simply makes all three tiles equally taller.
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

// ── Pinned "Needs attention · N urgent" strip (STAT/urgent New + Accept) ───────
class _NeedsAttention extends StatelessWidget {
  const _NeedsAttention({
    required this.inbox,
    required this.onAccept,
    required this.freshIds,
    required this.reduceMotion,
  });

  final PharmacyInbox inbox;
  final Future<void> Function(PharmacyScriptRow) onAccept;
  final Set<String> freshIds;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final rows = inbox.attentionScripts;

    // The framed critical-tinted container, the header line and the dividers
    // all live in the shared `NeedsAttentionStrip` now — this file and the lab
    // inbox each carried their own copy of it, including their own copy of the
    // dark-mode 0.14-wash branch, which is exactly how two "mirrored" surfaces
    // drift apart. What stays here is the only per-feature part: WHICH rows.
    return NeedsAttentionStrip(
      title: l10n.pharmacyInboxNeedsAttention(inbox.attentionCount),
      rows: [
        for (final row in rows)
          _InboxRow(
            row: row,
            trailing: AcceptButton(
              label: l10n.pharmacyInboxAccept,
              onAccept: () => onAccept(row),
            ),
            isFresh: freshIds.contains(row.id),
            reduceMotion: reduceMotion,
          ),
      ],
    );
  }
}

// Lane: now the shared `InboxLane` (core/widgets/inbox_kit.dart) — the private
// `_Lane` was body-identical to the lab inbox's, differing only in the row
// model, which is why the shared one is generic.

// ── A dense inbox row — App-ID · [priority chip] · coarse class · time · trailing ─
// NO patient name AND NO drug name (D6-28): the bold identifier is the opaque App-ID;
// the sub-line is the priority chip + the coarse category + placed time. Matches the
// gate-approved `phase6-01-pharmacy-inbox.html` row (no avatar). Tapping the row body
// opens the prescription detail (06-10 — the masked-until-claim reveal screen), the
// masked [PharmacyScriptRow] riding as GoRouter `extra` for an instant pre-claim
// render; the inline **Accept** trailing button absorbs its own tap (claim in place).
class _InboxRow extends StatelessWidget {
  const _InboxRow({
    required this.row,
    required this.trailing,
    required this.isFresh,
    required this.reduceMotion,
    this.card = false,
  });

  final PharmacyScriptRow row;
  final Widget trailing;
  final bool isFresh;
  final bool reduceMotion;

  /// Whether to wrap in a bordered [Card] (lanes) or render flat (the attention strip,
  /// which already sits inside a framed container).
  final bool card;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final meta = l10n.pharmacyInboxRowMeta(
      row.categoryLabel,
      _time(context, row.authoredOn),
    );

    final content = Padding(
      padding: EdgeInsetsDirectional.all(dimens.sm + dimens.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // The App-ID is the row's whole identity under the D6-28 mask —
                // no patient name, no drug name — so it wraps rather than
                // ellipsising.
                Text(
                  row.appIdLabel,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                SizedBox(height: dimens.xs),
                // A Wrap, not a Row: the priority chip is a non-flex sibling, so
                // in a Row it takes its natural width and overflows a narrow
                // column — the same shape measured overflowing by 134px on the
                // lab clone of this row at 2.0 text scale. Here the coarse
                // category + time simply flows to its own run.
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: dimens.xs,
                  runSpacing: dimens.xs / 2,
                  children: [
                    PriorityChip(priority: row.priority),
                    Text(
                      meta,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(width: dimens.sm),
          // NOTE — as in the lab clone of this row, the trailing is still a
          // NON-FLEX sibling of the content column, so a raised system text
          // scale grows the labelled `FilledButton` at the masked identity
          // line's expense. Moving it onto its own line is the right fix, but it
          // makes the row taller than the viewport
          // `test/features/pharmacist/pharmacy_inbox_test.dart` taps in, and
          // that test also pins the trailing to `FilledButton`. The row anatomy
          // and that test have to change together.
          trailing,
        ],
      ),
    );

    // The whole row body opens the detail (06-10); the trailing Accept button, when
    // present, absorbs its own tap so a claim never doubles as a navigation.
    final tappable = InkWell(
      onTap: () => context.push(
        RouteNames.pharmacistPrescriptionDetailPath(row.id),
        extra: row,
      ),
      borderRadius: BorderRadius.circular(dimens.radiusMd),
      child: content,
    );

    final row0 = card
        ? Card(
            margin: EdgeInsetsDirectional.zero,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(dimens.radiusMd),
              side: BorderSide(color: colors.border),
            ),
            child: tappable,
          )
        : tappable;

    // The fresh-arrival marker (D6-26), through the ONE shared treatment.
    // The reduced-motion form here was already STATIC, which was right -- but
    // BOTH forms composited an accent wash over the row INCLUDING its
    // StatusPill, and that is measurably sub-AA (8 of 24 pill pairings at 0.14,
    // all 24 at the 0.24 peak). The bar carries the same meaning over nothing.
    return FreshRowMarker(
      isFresh: isFresh,
      reduceMotion: reduceMotion,
      child: row0,
    );
  }
}

// Accept button, "N new prescriptions" pill and the "Reconnecting…" banner: now
// the shared `AcceptButton` / `NewItemsPill` / `ReconnectingBanner`
// (core/widgets/inbox_kit.dart, core/widgets/reconnecting_banner.dart). All
// three were body-identical to the lab inbox's copies — and the pill had a THIRD
// twin on the provider schedule named `_ChangesPill`, which no name-based sweep
// could ever have paired with this one.

// Priority chip: now the shared `PriorityChip` (core/widgets/priority_chip.dart)
// — D7-34 / DF-90 consolidation of the seven identical copies.

// ── The DF-76 honest "Inventory — Coming later" tile (non-interactive) ─────────
class _InventoryComingLaterTile extends StatelessWidget {
  const _InventoryComingLaterTile();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    // No InkWell / no onTap — a genuinely disabled affordance (DF-76: honest, not a
    // dead tap). textSecondary + a "Coming later" chip announce it is not yet built.
    return Semantics(
      label:
          '${l10n.pharmacyInboxInventory} — ${l10n.pharmacyInboxComingLater}',
      child: Card(
        margin: EdgeInsetsDirectional.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dimens.radiusMd),
          side: BorderSide(color: colors.border),
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.all(dimens.md),
          child: Row(
            children: [
              Icon(Symbols.inventory_2, size: 22, color: colors.textSecondary),
              SizedBox(width: dimens.sm),
              Expanded(
                child: Text(
                  l10n.pharmacyInboxInventory,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
                ),
              ),
              // The shared `SoonPill` (core/widgets/soon_pill.dart). The private
              // `_ComingLaterChip` this replaces was byte-identical to the shell
              // quick-action card's `_SoonPill` — same container, same tokens,
              // same text style, two names, so no name-based sweep paired them.
              SoonPill(label: l10n.pharmacyInboxComingLater),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Empty / error / skeleton states (cloned from the labs kit) ─────────────────
class _PharmacyInboxEmpty extends StatelessWidget {
  const _PharmacyInboxEmpty();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return Padding(
      padding: EdgeInsetsDirectional.only(top: dimens.xl),
      child: Column(
        children: [
          Icon(Symbols.inbox, size: 48, color: colors.textSecondary),
          SizedBox(height: dimens.md),
          Text(
            l10n.pharmacyInboxEmptyTitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.pharmacyInboxEmptyBody,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _PharmacyInboxError extends StatelessWidget {
  const _PharmacyInboxError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      // Same RefreshIndicator as the data branch, same requirement: this list
      // always fits the viewport, so without AlwaysScrollable the pull is inert
      // exactly when the pharmacist most wants to retry (M-029).
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.all(dimens.xl),
      children: [
        SizedBox(height: dimens.xl),
        Icon(Symbols.cloud_off, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Text(
          l10n.pharmacyInboxErrorTitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          l10n.pharmacyInboxErrorBody,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        ),
        SizedBox(height: dimens.md),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: onRetry,
            icon: const Icon(Symbols.refresh),
            label: Text(l10n.pharmacyInboxRetry),
          ),
        ),
      ],
    );
  }
}

class _PharmacyInboxSkeleton extends StatelessWidget {
  const _PharmacyInboxSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    Widget bar(double h) => Container(
      height: h,
      width: double.infinity,
      margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(dimens.radiusSm),
      ),
    );
    return ListView(
      // As above (M-029) — the skeleton also sits under the RefreshIndicator.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        Row(
          children: [
            Expanded(child: bar(64)),
            SizedBox(width: dimens.sm),
            Expanded(child: bar(64)),
            SizedBox(width: dimens.sm),
            Expanded(child: bar(64)),
          ],
        ),
        SizedBox(height: dimens.md),
        bar(60),
        bar(60),
        bar(60),
      ],
    );
  }
}

// ── 12-hour local time ("9:40 AM") for a nullable timestamp (UI-SPEC) ──────────
String _time(BuildContext context, DateTime? t) =>
    t == null ? '' : AppDateFormat.of('h:mm a').format(t.toLocal());
