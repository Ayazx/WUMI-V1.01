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
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../../analytics/widgets/role_analytics_panel.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../../shell/widgets/shell_widgets.dart';
import '../../shell/widgets/staff_task_tile.dart';
import '../../clinician/orders/domain/service_order.dart' show OrderPriority;
import '../data/lab_inbox_repository.dart';
import '../domain/lab_inbox.dart';
import '../providers/lab_inbox_provider.dart';
import '../providers/lab_notifications_provider.dart';

/// The lab home = the realtime order **inbox** (LAB-02, D5-26 worklist-first;
/// UI-SPEC Locked Composition ①). Clones the clinician-worklist kit as the inbox
/// body and mounts the project's FIRST `postgres_changes` channel here (via
/// [labInboxProvider]).
///
/// Composition ①: Glass-Sky identity header (lab · tech + a cosmetic notification
/// bell) → 3 stat tiles (Available / In progress / On-hold; Available in
/// `labCritical` when a STAT waits) → pinned "Needs attention · N STAT" strip with
/// inline **Accept** → segmented lanes (Available / In progress / On hold) → the
/// "N new orders" live pill → Available rows (App-ID · priority chip · test · time
/// · inline Accept — **NO patient name**, D5-31).
///
/// Tokens only (`context.wumiColors.*` / `context.wumiDimens.*` / Material
/// Symbols) — never a raw hex or magic number. Light + dark, WCAG-AA. Realtime
/// motion (row-insert accent wash, pill entrance) honours
/// `MediaQuery.disableAnimations` (degrades to instant).
///
/// A [ConsumerStatefulWidget] because the D5-30 buffer-vs-live-insert decision
/// needs a [ScrollController] to report "idle at top" to the notifier.
class LabHomeScreen extends ConsumerStatefulWidget {
  const LabHomeScreen({super.key});

  @override
  ConsumerState<LabHomeScreen> createState() => _LabHomeScreenState();
}

class _LabHomeScreenState extends ConsumerState<LabHomeScreen> {
  final ScrollController _scroll = ScrollController();

  /// Offset (px) under which the list counts as "idle at the top" — an arrival
  /// then inserts live; above it, arrivals buffer behind the "N new orders" pill.
  static const double _idleTopThreshold = 24;

  /// Owns which Available rows count as "just arrived", and for how long. The
  /// pharmacy inbox uses the same tracker — one implementation, so the two
  /// arrival treatments cannot drift apart again (M-006).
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
      ref.read(labInboxProvider.notifier).setIdleAtTop(atTop);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _fresh.dispose();
    super.dispose();
  }

  /// "N new orders" pill tap — flush the buffer (refetch) then scroll to top.
  Future<void> _flushNewOrders() async {
    await ref.read(labInboxProvider.notifier).flushNewOrders();
    if (!mounted || !_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }

  /// Inline **Accept** — routes the atomic claim through the keepAlive REPOSITORY
  /// (never an autoDispose notifier method from a row — DF-56/DF-63 / T-05-13),
  /// capturing messenger + repo + notifier BEFORE the await, then reconciles. A
  /// losing claim (`claimed:false`) is not an error — it shows "Another lab just
  /// accepted this order" and the reconcile drops the row.
  Future<void> _accept(LabOrderRow row) async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(labInboxRepositoryProvider);
    final notifier = ref.read(labInboxProvider.notifier);
    try {
      final result = await repo.accept(
        row.id,
        errorMessage: l10n.labInboxAcceptError,
      );
      await notifier.refresh();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              result.claimed
                  ? l10n.labInboxAcceptSuccess
                  : l10n.labInboxAcceptLost,
            ),
          ),
        );
    } on LabInboxException catch (e) {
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
    final name = shellDisplayNameFromEmail(email, fallback: l10n.roleLab);
    final reduceMotion = shellReduceMotion(context);

    final async = ref.watch(labInboxProvider);
    final inbox = async.value;
    final newCount = inbox?.newCount ?? 0;
    final reconnecting = inbox?.connection == LabInboxConnection.reconnecting;

    return Column(
      children: [
        ShellGlassHeader(
          greeting: l10n.shellGreeting(name),
          roleLabel: l10n.roleLab,
          action: _NotificationBell(label: l10n.labInboxNotificationsLabel),
        ),
        Expanded(
          child: Stack(
            children: [
              RefreshIndicator(
                onRefresh: () => ref.read(labInboxProvider.notifier).refresh(),
                child: async.when(
                  loading: () => const _LabInboxSkeleton(),
                  error: (_, __) => _LabInboxError(
                    onRetry: () =>
                        ref.read(labInboxProvider.notifier).refresh(),
                  ),
                  data: (inbox) => _InboxBody(
                    inbox: inbox,
                    controller: _scroll,
                    onAccept: _accept,
                    freshIds: _fresh.compute(
                      inbox.available.map((o) => o.id),
                    ),
                    reduceMotion: reduceMotion,
                  ),
                ),
              ),
              // Top overlay: the quiet reconnecting affordance + the "N new
              // orders" live pill (announced live-region), never covering the
              // list interactively.
              PositionedDirectional(
                top: dimens.sm,
                start: dimens.md,
                end: dimens.md,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (reconnecting)
                      ReconnectingBanner(label: l10n.labInboxReconnecting),
                    if (newCount > 0) ...[
                      if (reconnecting) SizedBox(height: dimens.xs),
                      NewItemsPill(
                        label: l10n.labInboxNewOrders(newCount),
                        onTap: _flushNewOrders,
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

// ── The cosmetic header notification bell + unread dot (P10 owns the real center) ─
class _NotificationBell extends ConsumerWidget {
  const _NotificationBell({required this.label});

  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Cosmetic-only until Phase 10 (UI-SPEC §5) — a decorative icon (not a button,
    // so it is not a dead tap) carrying an unread DOT driven by the real
    // recipient-scoped count (api_list_my_notifications, …0077). NO list screen
    // this phase; Phase 10 / NOTIF-01 builds the center. White-on-teal over the
    // Glass-Sky gradient; the accent dot gets a white ring for gradient contrast.
    final unread = ref.watch(labUnreadNotificationCountProvider).value ?? 0;
    return Semantics(
      label: unread > 0 ? l10nUnread(context, label, unread) : label,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Symbols.notifications, color: AppColorTokens.white),
          if (unread > 0)
            PositionedDirectional(
              top: -1,
              end: -1,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: context.wumiColors.accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColorTokens.white, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The bell's unread semantic label (e.g. "Notifications, 3 unread"). Kept as a
/// small helper so the count is announced to screen readers (QUAL-01).
String l10nUnread(BuildContext context, String base, int count) =>
    AppLocalizations.of(context)!.labInboxNotificationsUnread(base, count);

// ── The scrollable inbox body (stat tiles + attention strip + lanes) ───────────
class _InboxBody extends StatelessWidget {
  const _InboxBody({
    required this.inbox,
    required this.controller,
    required this.onAccept,
    required this.freshIds,
    required this.reduceMotion,
  });

  final LabInbox inbox;
  final ScrollController controller;
  final Future<void> Function(LabOrderRow) onAccept;
  final Set<String> freshIds;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;

    final routine = inbox.available.where((row) => row.priority == OrderPriority.routine).toList();
    return ListView(
      controller: controller,
      // AlwaysScrollable so pull-to-refresh fires even on a short list (M-029).
      // Without it a list that fits the viewport reports a non-scrollable
      // position and never hands the overscroll drag to the RefreshIndicator —
      // i.e. the gesture is dead in exactly the quiet-inbox state a technician
      // pulls to refresh most.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        _LabStatTiles(inbox: inbox),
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
          const _LabInboxEmpty()
        else ...[
          if (routine.isNotEmpty)
            InboxLane<LabOrderRow>(
            label: l10n.labInboxLaneAvailable,
            icon: Symbols.inbox,
            rows: routine,
            emptyText: l10n.labInboxEmptyTitle,
            rowBuilder: (row) => _InboxRow(
              row: row,
              trailing: AcceptButton(
                label: l10n.labInboxAccept,
                onAccept: () => onAccept(row),
              ),
              isFresh: freshIds.contains(row.id),
              card: true,
            ),
          ),
          if (inbox.inProgress.isNotEmpty) ...[
            SizedBox(height: dimens.md),
            InboxLane<LabOrderRow>(
              label: l10n.labInboxLaneInProgress,
              icon: Symbols.pending_actions,
              rows: inbox.inProgress,
              emptyText: '',
              rowBuilder: (row) => _InboxRow(
                row: row,
                trailing: StatusPill(
                  label: l10n.labInboxLaneInProgress,
                  fg: context.wumiColors.labNormal,
                  lightTint: context.wumiColors.labNormalBg,
                  icon: Symbols.check,
                ),
                isFresh: false,
                card: true,
              ),
            ),
          ],
          if (inbox.onHold.isNotEmpty) ...[
            SizedBox(height: dimens.md),
            InboxLane<LabOrderRow>(
              label: l10n.labInboxLaneOnHold,
              icon: Symbols.pause_circle,
              rows: inbox.onHold,
              emptyText: '',
              rowBuilder: (row) => _InboxRow(
                row: row,
                trailing: StatusPill(
                  label: l10n.labInboxLaneOnHold,
                  fg: context.wumiColors.labAbnormal,
                  lightTint: context.wumiColors.labAbnormalBg,
                  icon: Symbols.pause_circle,
                ),
                isFresh: false,
                card: true,
              ),
            ),
          ],
        ],
        SizedBox(height: dimens.md),
        StaffTaskTile(
          icon: Symbols.lab_profile,
          label: l10n.navResults,
          onTap: () => context.go(RouteNames.labResults),
        ),
        SizedBox(height: dimens.md),
        const RoleAnalyticsPanel(roleView: 'lab', silentOnError: true),
      ],
    );
  }
}

// ── The three real-count stat tiles (Available count reddened if a STAT waits) ─
class _LabStatTiles extends StatelessWidget {
  const _LabStatTiles({required this.inbox});

  final LabInbox inbox;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    // Available count turns red (labCritical) when any STAT waits (composition ①).
    final availableColor = inbox.hasStatWaiting
        ? colors.labCritical
        : colors.primary;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _LabStatTile(
              label: l10n.labInboxLaneAvailable,
              value: '${inbox.availableCount}',
              valueColor: availableColor,
            ),
          ),
          SizedBox(width: dimens.sm),
          Expanded(
            child: _LabStatTile(
              label: l10n.labInboxLaneInProgress,
              value: '${inbox.inProgressCount}',
              valueColor: colors.primary,
            ),
          ),
          SizedBox(width: dimens.sm),
          Expanded(
            child: _LabStatTile(
              label: l10n.labInboxLaneOnHold,
              value: '${inbox.onHoldCount}',
              valueColor: colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _LabStatTile extends StatelessWidget {
  const _LabStatTile({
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
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: valueColor,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: dimens.xs),
            // NOT truncated. The label is what gives the number above it its
            // meaning, and the tile is only ~88dp wide, so "In progress"
            // ellipsised to "In progr…" somewhere around 1.3× system text
            // scale. `_LabStatTiles` wraps the row in `IntrinsicHeight`, so a
            // second line simply makes all three tiles equally taller.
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

// ── Pinned "Needs attention · N STAT" strip (STAT/urgent Available + Accept) ───
class _NeedsAttention extends StatelessWidget {
  const _NeedsAttention({
    required this.inbox,
    required this.onAccept,
    required this.freshIds,
    required this.reduceMotion,
  });

  final LabInbox inbox;
  final Future<void> Function(LabOrderRow) onAccept;
  final Set<String> freshIds;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final rows = inbox.attentionOrders;

    // The framed critical-tinted container, the header line and the dividers
    // all live in the shared `NeedsAttentionStrip` now (it was duplicated
    // verbatim in the pharmacy inbox, including its own copy of the dark-mode
    // 0.14-wash branch). What stays here is the only per-feature part: WHICH
    // rows, and what their trailing action is.
    return NeedsAttentionStrip(
      title: l10n.labInboxNeedsAttention(rows.length),
      rows: [
        for (final row in rows)
          _InboxRow(
            row: row,
            trailing: AcceptButton(
              label: l10n.labInboxAccept,
              onAccept: () => onAccept(row),
            ),
            isFresh: freshIds.contains(row.id),
          ),
      ],
    );
  }
}

// Lane: now the shared `InboxLane` (core/widgets/inbox_kit.dart) — the private
// `_Lane` was body-identical to the pharmacy inbox's, differing only in the row
// model, which is why the shared one is generic.

// ── A dense inbox row — App-ID · priority chip · test · time · trailing ────────
// NO patient name (D5-31): the avatar is the honest labs glyph, the meta is
// App-ID + placed time only.
class _InboxRow extends StatelessWidget {
  const _InboxRow({
    required this.row,
    required this.trailing,
    required this.isFresh,
    this.card = false,
  });

  final LabOrderRow row;
  final Widget trailing;
  final bool isFresh;

  /// Whether to wrap in a bordered [Card] (lanes) or render flat (the attention
  /// strip, which already sits inside a framed container).
  final bool card;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final meta = l10n.labInboxRowMeta(
      row.appIdLabel,
      _time(context, row.authoredOn),
    );

    final content = Padding(
      padding: EdgeInsetsDirectional.all(dimens.sm + dimens.xs),
      child: Row(
        // Start-aligned so the avatar sits level with the FIRST line of a test
        // name that now wraps to several.
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(dimens.radiusSm),
            ),
            child: Icon(Symbols.labs, size: 18, color: colors.primary),
          ),
          SizedBox(width: dimens.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // The test name WRAPS — no `maxLines`, no ellipsis. On a masked
                // row (D5-31) it is the only clinical content there is, and it
                // used to share the title line with the priority chip: measured
                // at ~97dp on a 360dp handset, i.e. ~12 characters, so every
                // seeded LOINC display ("Comprehensive metabolic 2000 panel -
                // Serum or Plasma") rendered as an ellipsis. `maxLines: 1` never
                // raises an overflow, so no widget test could see it.
                Text(
                  row.testLabel,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: dimens.xs / 2),
                // The priority chip moves down here beside the meta — it is a
                // tag, and the founder-approved row shape
                // (appointment_action_row.dart) puts tags below the content
                // rather than beside it. A Wrap, not a Row: the chip is a
                // non-flex sibling, so in a Row it takes its natural width and
                // overflows a narrow column (measured overflowing by 134px at
                // 2.0 text scale). In a Wrap the App-ID + time simply flows to
                // its own run.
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
          // NOTE — the trailing is still a NON-FLEX sibling of the content
          // column, so at a raised system text scale the labelled `FilledButton`
          // is served its (grown) intrinsic width first and the clinical column
          // shrinks. Moving it onto its own line — the "Arrived, waiting" /
          // `AppointmentActionRow` treatment — is the right fix and was
          // measured working, but it makes the row ~42dp taller, which pushes
          // the Accept button of the second Available row out of the 800x600
          // viewport that `test/features/lab/lab_inbox_test.dart` taps in. That
          // test also pins the trailing to `FilledButton`, so an icon-only
          // Accept is equally blocked. Both are outside this batch's file set;
          // the row anatomy and those two tests have to change together.
          trailing,
        ],
      ),
    );

    // Tapping the row body opens the order detail (Composition ②) — the minimal
    // name-free row (D5-31) rides as `extra` for an instant pre-claim render. The
    // inline Accept button (in `trailing`) handles its own taps, so it does not
    // trigger this navigation.
    final tappable = InkWell(
      onTap: () =>
          context.push(RouteNames.labOrderDetailPath(row.id), extra: row),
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
        : Material(type: MaterialType.transparency, child: tappable);

    // The fresh-arrival marker (D5-30), through the ONE shared treatment.
    // It used to be a full-bleed accent wash composited over the row INCLUDING
    // its StatusPill, which measured sub-AA on 8 of 24 pill pairings at rest
    // and all 24 at the animation peak. See FreshRowMarker for the numbers.
    return FreshRowMarker(
      isFresh: isFresh,
      reduceMotion: shellReduceMotion(context),
      child: row0,
    );
  }
}

// Accept button, "N new orders" pill and the "Reconnecting…" banner: now the
// shared `AcceptButton` / `NewItemsPill` / `ReconnectingBanner`
// (core/widgets/inbox_kit.dart, core/widgets/reconnecting_banner.dart). All
// three were body-identical to the pharmacy inbox's copies — and the pill had a
// THIRD twin on the provider schedule named `_ChangesPill`, which no name-based
// sweep could ever have paired with this one.

// Priority chip: now the shared `PriorityChip` (core/widgets/priority_chip.dart)
// — D7-34 / DF-90 consolidation of the seven identical copies.

// ── Empty / error / skeleton states (cloned from the worklist kit) ─────────────
class _LabInboxEmpty extends StatelessWidget {
  const _LabInboxEmpty();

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
            l10n.labInboxEmptyTitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.labInboxEmptyBody,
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

class _LabInboxError extends StatelessWidget {
  const _LabInboxError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      // Same RefreshIndicator as the data branch, same requirement: this list
      // always fits the viewport, so without AlwaysScrollable the pull is inert
      // exactly when the technician most wants to retry (M-029).
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.all(dimens.xl),
      children: [
        SizedBox(height: dimens.xl),
        Icon(Symbols.cloud_off, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Text(
          l10n.labInboxErrorTitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          l10n.labInboxErrorBody,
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
            label: Text(l10n.labInboxRetry),
          ),
        ),
      ],
    );
  }
}

class _LabInboxSkeleton extends StatelessWidget {
  const _LabInboxSkeleton();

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
