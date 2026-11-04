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
import '../data/pharmacy_prescription_repository.dart';
import '../domain/pharmacy_inbox.dart' show PharmacyScriptRow;
import '../domain/pharmacy_prescription_detail.dart';
import '../providers/pharmacy_inbox_provider.dart' show pharmacyInboxProvider;
import '../providers/pharmacy_prescription_provider.dart';

/// The pharmacy **prescription detail** — claim → audited reveal → act (RX-03;
/// UI-SPEC §2, Treatment **B · Warm Depth**; the decline / on-hold sheets are
/// Treatment **A** flat). Built to the gate-approved composition
/// `phase6-02-prescription-detail.html`.
///
/// **Pre-claim** (a New/claimable script): the masked minimum only — App-ID · coarse
/// class · priority · time — a big **Accept** CTA, and "Details unlock after you
/// accept" (D6-28; the drug + structured dosage + instructions + demographics stay
/// hidden). Rendered from the inbox `extra` when present, OR — on a cold-start /
/// deep-link / debug-jump with no `extra` — from the RPC's MASKED pre-claim branch
/// (…0101 branch (i)), never a not_authorized dead-end (T-06-45).
///
/// On **Accept** the atomic idempotent claim RPC runs; a LOSING claim ("Another
/// pharmacy just accepted this prescription") reconciles the inbox and pops back; a
/// winning claim fires the AUDITED read that reveals the full drug + PLAIN structured
/// dosage + decrypted instructions 🔓 + age/sex (D6-29) and transitions to…
///
/// **Post-claim** (accepted by my pharmacy): an "Accepted by you" chip, an
/// `accentSoft` hero (full drug + dosage + decrypted instructions 🔓 + age/sex), meta
/// rows (App-ID · placed · refills), a primary **Dispense…** (→ the dispense route,
/// a placeholder until 06-11), and the secondary **Put on hold** / **Decline…**
/// Treatment-A sheets.
///
/// All actions route through the **keepAlive** [pharmacyPrescriptionRepositoryProvider]
/// directly — never an autoDispose notifier method from a button/sheet (the
/// DF-56/DF-63 disposed-`Ref` foot-gun, T-06-24) — capturing navigator/messenger
/// BEFORE any await and popping a sheet BEFORE reconciling the inbox (M-032). Tokens
/// only (`context.wumiColors.*` / `context.wumiDimens.*` / Material Symbols); light +
/// dark WCAG-AA; the reveal cross-fade honours `disableAnimations`.
class PharmacistPrescriptionDetailScreen extends ConsumerStatefulWidget {
  const PharmacistPrescriptionDetailScreen({
    super.key,
    required this.prescriptionId,
    this.initial,
  });

  /// The `medication_requests` id (the route `:id`).
  final String prescriptionId;

  /// The minimal, name-free, drug-free inbox row (D6-28) passed as GoRouter `extra`
  /// when the screen is reached from the inbox — lets the pre-claim view render
  /// instantly without a server round-trip. Null on a debug jump / deep-link; then
  /// the masked fields come from the RPC's masked pre-claim branch (…0101).
  final PharmacyScriptRow? initial;

  @override
  ConsumerState<PharmacistPrescriptionDetailScreen> createState() =>
      _PharmacistPrescriptionDetailScreenState();
}

enum _Phase { loading, preClaim, accepted, error }

class _PharmacistPrescriptionDetailScreenState
    extends ConsumerState<PharmacistPrescriptionDetailScreen> {
  _Phase _phase = _Phase.loading;
  PharmacyScriptRow? _minimal; // pre-claim masked fields
  PharmacyPrescriptionDetail? _detail; // post-claim revealed fields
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
  /// view immediately (no server round-trip). Otherwise (accepted-by-me, or a
  /// cold-start/deep-link/debug entry with no row) the RPC decides: `accepted:true`
  /// ⇒ the full reveal; `claimable:true` ⇒ the masked pre-claim card + Accept;
  /// `not_authorized` (branch (iii)) ⇒ the P2 error state.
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
    final repo = ref.read(pharmacyPrescriptionRepositoryProvider);
    try {
      final detail = await repo.openDetail(
        widget.prescriptionId,
        errorMessage: l10n.pharmacyRxOpenError,
      );
      if (!mounted) return;
      setState(() {
        if (detail.accepted) {
          _detail = detail;
          _phase = _Phase.accepted;
        } else {
          // …0101 branch (i): the masked pre-claim payload — render the Accept CTA.
          _minimal = _maskedRow(detail);
          _phase = _Phase.preClaim;
        }
      });
    } on PharmacyPrescriptionException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _phase = _Phase.error;
      });
    }
  }

  /// Represents the RPC's masked pre-claim payload as a [PharmacyScriptRow] so the
  /// same pre-claim view renders whether the source is the inbox `extra` or the
  /// cold-start masked read (both carry the identical D6-28 masked field set).
  PharmacyScriptRow _maskedRow(PharmacyPrescriptionDetail d) => PharmacyScriptRow(
        id: d.id,
        patientAppId: d.patientAppId,
        pharmacyDisplayCategory: d.pharmacyDisplayCategory,
        priority: d.priority,
        status: d.status,
        authoredOn: d.authoredOn,
        accepted: d.accepted,
      );

  /// The pre-claim **Accept** — the atomic claim then the audited reveal. Handles are
  /// captured BEFORE the awaits; the keepAlive inbox notifier reconciles the row out
  /// of the New lane. A losing claim is NOT an error (pops back to the inbox, or —
  /// with no back stack, e.g. a debug jump — shows the losing notice inline).
  Future<void> _accept() async {
    if (_accepting) return;
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repo = ref.read(pharmacyPrescriptionRepositoryProvider);
    final inboxNotifier = ref.read(pharmacyInboxProvider.notifier); // keepAlive
    setState(() => _accepting = true);
    try {
      final result = await repo.accept(
        widget.prescriptionId,
        errorMessage: l10n.pharmacyInboxAcceptError,
      );
      if (!result.claimed) {
        // Losing claim — reconcile the inbox and leave (the inbox is still beneath).
        inboxNotifier.refresh();
        if (!mounted) return;
        setState(() => _accepting = false);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l10n.pharmacyInboxAcceptLost)),
          );
        if (navigator.canPop()) {
          navigator.pop();
        } else {
          setState(() {
            _errorMessage = l10n.pharmacyInboxAcceptLost;
            _phase = _Phase.error;
          });
        }
        return;
      }
      // Winner → the AUDITED reveal (decrypt instructions + reveal drug + age/sex).
      final detail = await repo.openDetail(
        widget.prescriptionId,
        errorMessage: l10n.pharmacyRxOpenError,
      );
      inboxNotifier.refresh(); // drop the row from the New lane
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _accepting = false;
        _phase = _Phase.accepted;
      });
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.pharmacyInboxAcceptSuccess)));
    } on PharmacyPrescriptionException catch (e) {
      if (!mounted) return;
      setState(() => _accepting = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// **Dispense…** — routes to the dispense screen. THIS plan registers the route
  /// with a placeholder builder (06-11 swaps in the real dispense screen at the same
  /// route), so the CTA is never a dead tap.
  void _dispense() =>
      context.push(RouteNames.pharmacistDispensePath(widget.prescriptionId));

  /// **Decline…** — a Treatment-A sheet with a REQUIRED reason (client-gated ≥ 10 to
  /// mirror the RPC). The sheet pops itself with the reason BEFORE we reconcile the
  /// inbox / pop the screen (M-032). Decline → 'cancelled' + prescriber notified.
  Future<void> _decline() async {
    final l10n = AppLocalizations.of(context)!;
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _DeclineSheet(),
    );
    if (reason == null || !mounted) return; // cancelled — sheet already popped
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repo = ref.read(pharmacyPrescriptionRepositoryProvider);
    final inboxNotifier = ref.read(pharmacyInboxProvider.notifier);
    try {
      await repo.decline(
        widget.prescriptionId,
        reason,
        errorMessage: l10n.pharmacyRxActionError,
      );
      inboxNotifier.refresh();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.pharmacyRxDeclinedToast)));
      if (navigator.canPop()) navigator.pop();
    } on PharmacyPrescriptionException catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// **Put on hold** — a Treatment-A confirm sheet. Hold → 'on-hold' + prescriber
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
    final repo = ref.read(pharmacyPrescriptionRepositoryProvider);
    final inboxNotifier = ref.read(pharmacyInboxProvider.notifier);
    try {
      await repo.hold(
        widget.prescriptionId,
        errorMessage: l10n.pharmacyRxActionError,
      );
      inboxNotifier.refresh();
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.pharmacyRxHeldToast)));
      if (navigator.canPop()) navigator.pop();
    } on PharmacyPrescriptionException catch (e) {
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
      _Phase.loading => const _PrescriptionLoading(),
      _Phase.error => _PrescriptionError(
          message: _errorMessage ?? l10n.pharmacyRxOpenError,
          onRetry: _load,
        ),
      _Phase.preClaim => _PreClaimView(
          row: _minimal!,
          accepting: _accepting,
          onAccept: _accept,
        ),
      _Phase.accepted => _AcceptedView(
          detail: _detail!,
          onDispense: _dispense,
          onHold: _hold,
          onDecline: _decline,
        ),
    };

    return Scaffold(
      appBar: AppBar(title: Text(l10n.pharmacyRxDetailTitle)),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
          child: KeyedSubtree(key: ValueKey(_phase), child: body),
        ),
      ),
    );
  }
}

// ── Pre-claim: masked minimum (App-ID · coarse class · priority · time) + Accept ──
class _PreClaimView extends StatelessWidget {
  const _PreClaimView({
    required this.row,
    required this.accepting,
    required this.onAccept,
  });

  final PharmacyScriptRow row;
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
                // The opaque App-ID is the ONLY patient reference pre-claim (D6-28).
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.appIdLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                      ),
                    ),
                    SizedBox(width: dimens.sm),
                    PriorityChip(priority: row.priority),
                  ],
                ),
                SizedBox(height: dimens.sm),
                // The COARSE, non-revealing class — never a drug name (D6-28).
                Text(
                  row.categoryLabel,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                SizedBox(height: dimens.xs),
                Text(
                  _placed(context, row.authoredOn),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: dimens.lg),
        // "Details unlock after you accept" (the drug + instructions + demographics
        // stay hidden until the audited post-claim reveal, D6-28/D6-29).
        Row(
          children: [
            Icon(Symbols.lock, size: 16, color: colors.textSecondary),
            SizedBox(width: dimens.xs),
            Expanded(
              child: Text(
                l10n.pharmacyRxPreClaimHint,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textSecondary),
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
            label: Text(l10n.pharmacyRxAcceptCta),
          ),
        ),
      ],
    );
  }
}

// ── Post-claim: "Accepted by you" + accentSoft hero (drug + dosage + 🔓 + age/sex) ──
class _AcceptedView extends StatelessWidget {
  const _AcceptedView({
    required this.detail,
    required this.onDispense,
    required this.onHold,
    required this.onDecline,
  });

  final PharmacyPrescriptionDetail detail;
  final VoidCallback onDispense;
  final Future<void> Function() onHold;
  final Future<void> Function() onDecline;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dimens = context.wumiDimens;
    final colors = context.wumiColors;
    final dosage = _dosageLine(l10n, detail);
    final ageSex = _ageSexLine(l10n, detail);

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        // "Accepted by you" chip (labNormal — color + icon + text).
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: StatusPill(
            label: l10n.pharmacyRxAcceptedChip,
            fg: colors.labNormal,
            lightTint: colors.labNormalBg,
            icon: Symbols.check,
          ),
        ),
        SizedBox(height: dimens.md),
        // accentSoft hero: drug + priority + structured dosage + decrypted 🔓 instr.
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
                      detail.drugLabel,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  SizedBox(width: dimens.sm),
                  PriorityChip(priority: detail.priority),
                ],
              ),
              if (dosage != null) ...[
                SizedBox(height: dimens.sm),
                Text(
                  dosage,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
              SizedBox(height: dimens.md),
              // Decrypted dosage-instructions narrative (🔓, D6-29) — or the honest
              // "none provided" line.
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
                          l10n.pharmacyRxInstructionsLabel,
                          // Theme default (`onSurface`), NOT `textSecondary`:
                          // this label sits inside the `accentSoft` hero, and
                          // that pair is 4.34 / 4.40 / 4.25 in the three light
                          // themes — under the 4.5 floor. `onSurface` on the
                          // same fill is 11.58 at worst. It labels DISPENSING
                          // INSTRUCTIONS, so legibility is not cosmetic here.
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        SizedBox(height: dimens.xs),
                        Text(
                          detail.instructionsOrNull ??
                              l10n.pharmacyRxInstructionsEmpty,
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
        // Meta rows. The audited read returns no prescriber name (medication_requests
        // carry no requester column, D6-19), so "Prescribed by" is omitted — not
        // faked (ENGINEERING.md §2). Refills shows refills_allowed (the read carries no
        // dispensed count — that arrives with the dispense record, 06-11).
        _MetaRow(
          icon: Symbols.badge,
          label: l10n.pharmacyRxMetaAppId,
          value: detail.appIdLabel,
        ),
        SizedBox(height: dimens.sm),
        _MetaRow(
          icon: Symbols.schedule,
          label: l10n.pharmacyRxMetaPlaced,
          value: _placed(context, detail.authoredOn),
        ),
        if (detail.refillsAllowed != null) ...[
          SizedBox(height: dimens.sm),
          _MetaRow(
            icon: Symbols.refresh,
            label: l10n.pharmacyRxMetaRefills,
            value: l10n.pharmacyRxRefillsValue(detail.refillsAllowed!),
          ),
        ],
        SizedBox(height: dimens.lg),
        // Primary CTA — Dispense… (→ the dispense screen; placeholder until 06-11).
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: onDispense,
            icon: const Icon(Symbols.medication),
            label: Text(l10n.pharmacyRxDispenseCta),
          ),
        ),
        SizedBox(height: dimens.sm),
        // Secondary — Put on hold / Decline… (Treatment-A sheets). Decline uses the
        // destructive `consentRevoked` semantic (mode-adaptive, AA-verified), NOT the
        // clinical `labCritical` chip — destructive ≠ clinical severity (UI-SPEC).
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onHold,
                icon: const Icon(Symbols.pause_circle, size: 18),
                label: Text(l10n.pharmacyRxHoldCta),
              ),
            ),
            SizedBox(width: dimens.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onDecline,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.consentRevoked,
                  side: BorderSide(
                    color: colors.consentRevoked.withValues(alpha: 0.5),
                  ),
                ),
                icon: const Icon(Symbols.cancel, size: 18),
                label: Text(l10n.pharmacyRxDeclineCta),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The "Decline this prescription?" Treatment-A sheet — a required reason (≥ 10
/// chars, mirroring the RPC guard), destructive confirm, "Go back" as the safe
/// default.
class _DeclineSheet extends StatefulWidget {
  const _DeclineSheet();

  @override
  State<_DeclineSheet> createState() => _DeclineSheetState();
}

class _DeclineSheetState extends State<_DeclineSheet> {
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
            l10n.pharmacyRxDeclineTitle,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.pharmacyRxDeclineBody,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: colors.textSecondary),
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
              hintText: l10n.pharmacyRxDeclineHint,
              helperText: l10n.pharmacyRxDeclineMinHint,
            ),
          ),
          SizedBox(height: dimens.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.pharmacyRxDeclineCancel),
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
                  child: Text(l10n.pharmacyRxDeclineConfirm),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The "Put this prescription on hold?" Treatment-A confirm sheet — "Not yet" is the
/// safe default.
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
            l10n.pharmacyRxHoldTitle,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: dimens.sm),
          Text(
            l10n.pharmacyRxHoldBody,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: colors.textSecondary),
          ),
          SizedBox(height: dimens.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(l10n.pharmacyRxHoldCancel),
                ),
              ),
              SizedBox(width: dimens.sm),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(l10n.pharmacyRxHoldConfirm),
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
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: colors.textSecondary),
        ),
        SizedBox(width: dimens.sm),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

// ── Loading / error states (mirror the inbox/order-detail kit) ─────────────────
class _PrescriptionLoading extends StatelessWidget {
  const _PrescriptionLoading();

  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

class _PrescriptionError extends StatelessWidget {
  const _PrescriptionError({required this.message, required this.onRetry});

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
            label: Text(l10n.pharmacyInboxRetry),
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

/// The revealed structured-dosage line ("500 mg · oral · TDS · 7 days"), omitting
/// whichever parts the prescription left blank; null when nothing is set (the hero
/// then hides the dosage line). Structured dosage is PLAIN (…0062), revealed at claim.
String? _dosageLine(AppLocalizations l10n, PharmacyPrescriptionDetail d) {
  final parts = <String>[];
  final qty = d.doseQuantity;
  final unit = d.doseUnit?.trim();
  if (qty != null) {
    parts.add(
      unit != null && unit.isNotEmpty ? '${_num(qty)} $unit' : _num(qty),
    );
  }
  final route = d.route?.trim();
  if (route != null && route.isNotEmpty) parts.add(route);
  final freq = d.frequency?.trim();
  if (freq != null && freq.isNotEmpty) parts.add(freq);
  final days = d.durationDays;
  if (days != null) parts.add(l10n.pharmacyRxDurationDays(days));
  return parts.isEmpty ? null : parts.join(' · ');
}

/// Formats a dosage quantity without a spurious trailing ".0" (clinical precision —
/// dispensed quantities are NOT locale-grouped, UI-SPEC Typography).
String _num(num v) {
  final d = v.toDouble();
  return d == d.truncateToDouble() ? d.toInt().toString() : v.toString();
}

/// The "34 yrs · Female" age/sex line (D6-29), omitting whichever part is unknown;
/// null when neither is known (the hero then hides the row).
String? _ageSexLine(AppLocalizations l10n, PharmacyPrescriptionDetail d) {
  final parts = <String>[];
  if (d.patientAge != null) parts.add(l10n.pharmacyRxAgeYears(d.patientAge!));
  final sex = d.patientSex?.trim();
  if (sex != null && sex.isNotEmpty) parts.add(_titleCase(sex));
  return parts.isEmpty ? null : parts.join(' · ');
}

String _titleCase(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
