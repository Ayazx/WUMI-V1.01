import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/l10n/app_date_format.dart';
import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/priority_chip.dart';
import '../../../core/widgets/status_pill.dart';
import '../../../l10n/app_localizations.dart';
import '../../shell/widgets/shell_widgets.dart' show shellReduceMotion;
import '../data/lab_inbox_repository.dart' show LabInboxException;
import '../data/lab_order_repository.dart';
import '../domain/lab_inbox.dart' show LabOrderRow;
import '../domain/lab_order_detail.dart';
import '../providers/lab_inbox_provider.dart'
    show labInboxProvider, labInboxRepositoryProvider;
import '../providers/lab_order_provider.dart';
import 'widgets/lab_tat_sla_badge.dart';

/// The lab **order detail** — claim → audited reveal → act (LAB-02; UI-SPEC Locked
/// Composition ②, Treatment **B · Warm Depth**; the reject / on-hold sheets are
/// Treatment **A** flat).
///
/// **Pre-claim** (an Available order): minimal fields only — App-ID · test · priority
/// · placed time — a big **Accept** CTA, and "Details unlock after you accept"
/// (D5-31; the reason stays encrypted, the demographics hidden). On **Accept** the
/// atomic idempotent claim RPC runs; a LOSING claim ("Another lab just accepted this
/// order") pops back to the inbox; a winning claim fires the AUDITED read that
/// decrypts the clinical reason + reveals age/sex (D5-02/32/33) and transitions to…
///
/// **Post-claim** (accepted by my lab): an "Accepted by you" chip, an `accentSoft`
/// hero (test · priority · **decrypted reason 🔓** · age/sex), meta rows, a primary
/// **Enter results** (→ the result-entry route, a placeholder until 05-09), and the
/// secondary **Put on hold** / **Reject…** Treatment-A sheets.
///
/// All actions route through the **keepAlive** [labOrderRepositoryProvider] directly
/// — never an autoDispose notifier method from a button/sheet (the DF-56/DF-63
/// disposed-`Ref` foot-gun) — capturing navigator/messenger BEFORE any await and
/// popping a sheet BEFORE reconciling the inbox (§1e). Tokens only
/// (`context.wumiColors.*` / `context.wumiDimens.*` / Material Symbols); light + dark
/// WCAG-AA; the reveal cross-fade + sheet motion honour `disableAnimations`.
class LabOrderDetailScreen extends ConsumerStatefulWidget {
  const LabOrderDetailScreen({super.key, required this.orderId, this.initial});

  /// The `service_requests` id (the route `:id`).
  final String orderId;

  /// The minimal, name-free inbox row (D5-31) passed as GoRouter `extra` when the
  /// screen is reached from the inbox — lets the pre-claim view render instantly
  /// without a speculative (and correctly-403'ing) audited read. Null on a debug
  /// jump; then the minimal fields are reconciled from the lab inbox.
  final LabOrderRow? initial;

  @override
  ConsumerState<LabOrderDetailScreen> createState() =>
      _LabOrderDetailScreenState();
}

enum _Phase { loading, preClaim, accepted, error }

class _LabOrderDetailScreenState extends ConsumerState<LabOrderDetailScreen> {
  _Phase _phase = _Phase.loading;
  LabOrderRow? _minimal; // pre-claim minimal fields
  LabOrderDetail? _detail; // post-claim revealed fields
  bool _accepting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    // Localizations.of registers an inherited dependency — defer past the first
    // frame so it is read after initState completes.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// Resolve the initial phase. A known-unaccepted inbox row renders the pre-claim
  /// view immediately (no speculative 403). Otherwise (accepted-by-me, or a debug
  /// jump with no row) the audited open decides: success ⇒ reveal; `not_authorized`
  /// ⇒ this is a pre-claim order whose minimal fields are fetched from the inbox.
  Future<void> _load() async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    final initial = widget.initial;
    if (initial != null && !initial.accepted) {
      setState(() {
        _minimal = initial;
        _phase = _Phase.preClaim;
      });
      return;
    }

    setState(() {
      _phase = _Phase.loading;
      _errorMessage = null;
    });
    final repo = ref.read(labOrderRepositoryProvider);
    try {
      final detail = await repo.openDetail(
        widget.orderId,
        errorMessage: l10n.labOrderOpenError,
      );
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _phase = _Phase.accepted;
      });
    } on LabOrderException catch (e) {
      if (!mounted) return;
      if (e.kind == LabOrderErrorKind.notAuthorized) {
        await _loadMinimalFromInbox();
      } else {
        setState(() {
          _errorMessage = e.message;
          _phase = _Phase.error;
        });
      }
    }
  }

  /// Fallback for a pre-claim order reached WITHOUT an inbox row (debug jump): find
  /// its minimal projection in the lab inbox (the same name-free fields, D5-31).
  Future<void> _loadMinimalFromInbox() async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      final inbox = await ref
          .read(labInboxRepositoryProvider)
          .load(errorMessage: l10n.labOrderOpenError);
      if (!mounted) return;
      LabOrderRow? row;
      for (final o in inbox.orders) {
        if (o.id == widget.orderId) {
          row = o;
          break;
        }
      }
      setState(() {
        if (row != null) {
          _minimal = row;
          _phase = _Phase.preClaim;
        } else {
          _errorMessage = l10n.labOrderOpenError;
          _phase = _Phase.error;
        }
      });
    } on LabInboxException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _phase = _Phase.error;
      });
    }
  }

  /// The pre-claim **Accept** — the atomic claim then the audited reveal. Handles are
  /// captured BEFORE the awaits; the keepAlive inbox notifier reconciles the row out
  /// of the Available lane. A losing claim is NOT an error (pops back to the inbox,
  /// or — with no back stack, e.g. a debug jump — shows the losing notice inline).
  Future<void> _accept() async {
    if (_accepting) return;
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repo = ref.read(labOrderRepositoryProvider);
    final inboxNotifier = ref.read(
      labInboxProvider.notifier,
    ); // keepAlive — safe
    setState(() => _accepting = true);
    try {
      final result = await repo.accept(
        widget.orderId,
        errorMessage: l10n.labInboxAcceptError,
      );
      if (!result.claimed) {
        // Losing claim — reconcile the inbox and leave (the inbox is still
        // beneath). GUARDED, exactly as the pharmacist twin guards the identical
        // call: `/lab/order/:id` is a TOP-LEVEL route and the debug jump menu
        // enters it with `context.go`, so the stack can be ONE page deep and a
        // bare pop removes the last page — the black screen already recorded
        // on-device at `timeline_detail_sheet.dart`. With nothing to pop, the
        // losing notice becomes the screen's own error state instead.
        inboxNotifier.refresh();
        if (!mounted) return;
        setState(() => _accepting = false);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.labInboxAcceptLost)));
        if (navigator.canPop()) {
          navigator.pop();
        } else {
          setState(() {
            _errorMessage = l10n.labInboxAcceptLost;
            _phase = _Phase.error;
          });
        }
        return;
      }
      // Winner → the AUDITED reveal (decrypt reason + age/sex).
      final detail = await repo.openDetail(
        widget.orderId,
        errorMessage: l10n.labOrderOpenError,
      );
      inboxNotifier.refresh(); // drop the row from the Available lane
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _accepting = false;
        _phase = _Phase.accepted;
      });
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.labInboxAcceptSuccess)));
    } on LabOrderException catch (e) {
      if (!mounted) return;
      setState(() => _accepting = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Enter structured results — the route THIS plan registers with a placeholder
  /// builder (05-09 swaps in the real result-entry grid at the same route).
  void _enterResults() =>
      context.push(RouteNames.labResultEntryPath(widget.orderId));

  /// **Reject…** — a Treatment-A sheet with a REQUIRED reason (client-gated ≥ 10 to
  /// mirror the RPC). The sheet pops itself with the reason BEFORE we reconcile the
  /// inbox / pop the screen (§1e). Reject → 'revoked' + provider notified.
  Future<void> _reject() async {
    final l10n = AppLocalizations.of(context)!;
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _RejectSheet(),
    );
    if (reason == null || !mounted) return; // cancelled — sheet already popped
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repo = ref.read(labOrderRepositoryProvider);
    final inboxNotifier = ref.read(labInboxProvider.notifier);
    try {
      await repo.reject(
        widget.orderId,
        reason,
        errorMessage: l10n.labOrderActionError,
      );
      inboxNotifier.refresh();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.labOrderRejectedToast)));
      // Back to the inbox — GUARDED. The comment that stood here said "never the
      // last route", which asserted a safety property this code never enforced:
      // `/lab/order/:id` is TOP-LEVEL and the debug jump menu enters it with
      // `context.go`, leaving a one-page stack a bare pop would empty (the
      // on-device black screen recorded at `timeline_detail_sheet.dart`). With
      // nothing to pop, GO to the inbox rather than strand the lab on the stale
      // detail of an order they just rejected.
      if (navigator.canPop()) {
        navigator.pop();
      } else {
        context.go(RouteNames.labHome);
      }
    } on LabOrderException catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// **Put on hold** — a Treatment-A confirm sheet. Hold → 'on-hold' + provider
  /// notified; pops back to the inbox on success.
  Future<void> _hold() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _HoldSheet(),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repo = ref.read(labOrderRepositoryProvider);
    final inboxNotifier = ref.read(labInboxProvider.notifier);
    try {
      await repo.hold(widget.orderId, errorMessage: l10n.labOrderActionError);
      inboxNotifier.refresh();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.labOrderHeldToast)));
      // Same guard as [_reject]: a one-page stack (debug jump `context.go`) has
      // nothing to pop, so GO to the inbox instead of emptying the navigator.
      if (navigator.canPop()) {
        navigator.pop();
      } else {
        context.go(RouteNames.labHome);
      }
    } on LabOrderException catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final reduceMotion = shellReduceMotion(context);

    final body = switch (_phase) {
      _Phase.loading => const _LabOrderLoading(),
      _Phase.error => _LabOrderError(
        message: _errorMessage ?? l10n.labOrderOpenError,
        onRetry: _load,
      ),
      _Phase.preClaim => _PreClaimView(
        row: _minimal!,
        accepting: _accepting,
        onAccept: _accept,
      ),
      _Phase.accepted => _AcceptedView(
        detail: _detail!,
        onEnterResults: _enterResults,
        onHold: _hold,
        onReject: _reject,
      ),
    };

    return Scaffold(
      appBar: AppBar(title: Text(l10n.labOrderDetailTitle)),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 200),
          child: KeyedSubtree(key: ValueKey(_phase), child: body),
        ),
      ),
    );
  }
}

// ── Pre-claim: minimal (App-ID · test · priority · time) + big Accept (D5-31) ──
class _PreClaimView extends StatelessWidget {
  const _PreClaimView({
    required this.row,
    required this.accepting,
    required this.onAccept,
  });

  final LabOrderRow row;
  final bool accepting;
  final Future<void> Function() onAccept;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        Card(
          margin: EdgeInsetsDirectional.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(dimens.radiusMd),
            side: BorderSide(color: colors.border),
          ),
          child: Padding(
            padding: EdgeInsetsDirectional.all(dimens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.testLabel,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    SizedBox(width: dimens.sm),
                    PriorityChip(priority: row.priority),
                  ],
                ),
                SizedBox(height: dimens.md),
                _MetaRow(
                  icon: Symbols.badge,
                  label: l10n.labOrderMetaAppId,
                  value: row.appIdLabel,
                ),
                SizedBox(height: dimens.sm),
                _MetaRow(
                  icon: Symbols.schedule,
                  label: l10n.labOrderMetaPlaced,
                  value: _placed(context, row.authoredOn),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: dimens.lg),
        // "Details unlock after you accept" (the reason + demographics stay hidden).
        Row(
          children: [
            Icon(Symbols.lock, size: 16, color: colors.textSecondary),
            SizedBox(width: dimens.xs),
            Expanded(
              child: Text(
                l10n.labOrderPreClaimHint,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
        SizedBox(height: dimens.md),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: accepting ? null : onAccept,
            icon: accepting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Symbols.check_circle),
            label: Text(l10n.labOrderAcceptCta),
          ),
        ),
      ],
    );
  }
}

// ── Post-claim: "Accepted by you" + accentSoft hero (reason 🔓 + age/sex) + acts ──
class _AcceptedView extends StatelessWidget {
  const _AcceptedView({
    required this.detail,
    required this.onEnterResults,
    required this.onHold,
    required this.onReject,
  });

  final LabOrderDetail detail;
  final VoidCallback onEnterResults;
  final Future<void> Function() onHold;
  final Future<void> Function() onReject;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final ageSex = _ageSexLine(l10n, detail);

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        // "Accepted by you" chip (labNormal — color + icon + text).
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: StatusPill(
            label: l10n.labOrderAcceptedChip,
            fg: colors.labNormal,
            lightTint: colors.labNormalBg,
            icon: Symbols.check,
          ),
        ),
        SizedBox(height: dimens.md),
        // accentSoft hero: test + priority + decrypted reason 🔓 + age/sex.
        Container(
          padding: EdgeInsetsDirectional.all(dimens.lg),
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: BorderRadius.circular(dimens.radiusMd),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      detail.testLabel,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(width: dimens.sm),
                  PriorityChip(priority: detail.priority),
                ],
              ),
              if (detail.authoredOn != null &&
                  (detail.priority.name == 'stat' ||
                      detail.priority.name == 'urgent')) ...[
                SizedBox(height: dimens.sm),
                LabTatSlaBadge(
                  priority: detail.priority.name,
                  orderedAt: detail.authoredOn!,
                ),
              ],
              SizedBox(height: dimens.md),
              // Decrypted clinical reason (🔓) — or the honest "none provided" line.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Symbols.lock_open, size: 18, color: colors.primary),
                  SizedBox(width: dimens.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.labOrderReasonLabel,
                          // Theme default (`onSurface`), NOT `textSecondary`:
                          // this label sits inside the `accentSoft` hero, and
                          // that pair is 4.34 / 4.40 / 4.25 in the three light
                          // themes — under the 4.5 floor. `onSurface` on the
                          // same fill is 11.58 at worst.
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        SizedBox(height: dimens.xs),
                        Text(
                          detail.reasonOrNull ?? l10n.labOrderReasonEmpty,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (ageSex != null) ...[
                SizedBox(height: dimens.md),
                Row(
                  children: [
                    Icon(Symbols.person, size: 18, color: colors.primary),
                    SizedBox(width: dimens.sm),
                    Text(
                      ageSex,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: dimens.md),
        // Meta rows (App-ID · placed). Specimen + ordered-by are captured at
        // result-entry / not returned by the audited read — omitted, not faked.
        _MetaRow(
          icon: Symbols.badge,
          label: l10n.labOrderMetaAppId,
          value: detail.appIdLabel,
        ),
        SizedBox(height: dimens.sm),
        _MetaRow(
          icon: Symbols.schedule,
          label: l10n.labOrderMetaPlaced,
          value: _placed(context, detail.authoredOn),
        ),
        SizedBox(height: dimens.lg),
        // Primary CTA — Enter results.
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: onEnterResults,
            icon: const Icon(Symbols.stethoscope),
            label: Text(l10n.labOrderEnterResults),
          ),
        ),
        SizedBox(height: dimens.sm),
        // Secondary — Put on hold / Reject… (Treatment-A sheets).
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onHold,
                icon: const Icon(Symbols.pause_circle, size: 18),
                label: Text(l10n.labOrderHoldCta),
              ),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onReject,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.consentRevoked,
                  side: BorderSide(
                    color: colors.consentRevoked.withValues(alpha: 0.5),
                  ),
                ),
                icon: const Icon(Symbols.cancel, size: 18),
                label: Text(l10n.labOrderRejectCta),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The "Reject this order?" Treatment-A sheet — a required reason (≥ 10 chars,
/// mirroring the RPC guard), destructive confirm, "Go back" as the safe default.
class _RejectSheet extends StatefulWidget {
  const _RejectSheet();

  @override
  State<_RejectSheet> createState() => _RejectSheetState();
}

class _RejectSheetState extends State<_RejectSheet> {
  static const int _minLen = 10;
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _valid => _controller.text.trim().length >= _minLen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Padding(
      // Lift above the keyboard so the field + buttons stay visible.
      padding: EdgeInsetsDirectional.only(
        start: dimens.md,
        end: dimens.md,
        top: dimens.sm,
        bottom: dimens.md + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.labOrderRejectTitle,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.labOrderRejectBody,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.md),
          TextField(
            controller: _controller,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            textInputAction: TextInputAction.newline,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: l10n.labOrderRejectHint,
              helperText: l10n.labOrderRejectMinHint,
            ),
          ),
          SizedBox(height: dimens.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.labOrderRejectCancel),
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: FilledButton(
                  onPressed: _valid
                      ? () => Navigator.of(context).pop(_controller.text.trim())
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.consentRevoked,
                  ),
                  child: Text(l10n.labOrderRejectConfirm),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The "Put this order on hold?" Treatment-A confirm sheet — "Not yet" is the safe
/// default.
class _HoldSheet extends StatelessWidget {
  const _HoldSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: dimens.md,
        end: dimens.md,
        top: dimens.sm,
        bottom: dimens.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.labOrderHoldTitle,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.labOrderHoldBody,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(l10n.labOrderHoldCancel),
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(l10n.labOrderHoldConfirm),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── A meta row: leading icon · label · value ──────────────────────────────────
class _MetaRow extends StatelessWidget {
  const _MetaRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    return Row(
      children: [
        Icon(icon, size: 18, color: colors.textSecondary),
        SizedBox(width: dimens.sm),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
        ),
        SizedBox(width: dimens.sm),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

// ── Loading / error states (mirror the worklist/inbox kit) ─────────────────────
class _LabOrderLoading extends StatelessWidget {
  const _LabOrderLoading();

  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

class _LabOrderError extends StatelessWidget {
  const _LabOrderError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.xl),
      children: [
        SizedBox(height: dimens.xl),
        Icon(Symbols.cloud_off, size: 48, color: colors.textSecondary),
        SizedBox(height: dimens.md),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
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

// Priority chip: now the shared `PriorityChip` (core/widgets/priority_chip.dart)
// — D7-34 / DF-90 consolidation of the seven identical copies.

// ── Formatting helpers ─────────────────────────────────────────────────────────
/// "14 Jun 2026 · 9:20 AM" for a nullable placed timestamp (UI-SPEC — d MMM yyyy +
/// 12-hour), else a dash.
String _placed(BuildContext context, DateTime? t) =>
    t == null ? '—' : AppDateFormat.of('d MMM yyyy · h:mm a').format(t.toLocal());

/// The "45 yrs · Female" age/sex line (D5-33), omitting whichever part is unknown;
/// null when neither is known (the hero then hides the row).
String? _ageSexLine(AppLocalizations l10n, LabOrderDetail d) {
  final parts = <String>[];
  if (d.patientAge != null) parts.add(l10n.labOrderAgeYears(d.patientAge!));
  final sex = d.patientSex?.trim();
  if (sex != null && sex.isNotEmpty) parts.add(_titleCase(sex));
  return parts.isEmpty ? null : parts.join(' · ');
}

String _titleCase(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
