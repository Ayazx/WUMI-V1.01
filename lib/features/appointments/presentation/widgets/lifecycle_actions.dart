import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../core/routing/route_names.dart';
import '../../../../core/theme/app_theme_extension.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/appointment_repository.dart';
import '../../domain/appointment.dart';
import '../../domain/appointment_status.dart';
import '../../domain/appointment_time_format.dart';
import '../../providers/manage_availability_provider.dart';
import 'appointment_cancel_action.dart';
import 'appointment_confirm_sheet.dart';

/// **THE** staff lifecycle actions (UI-SPEC surface 14 — D7-17 / D7-19 / D7-20).
///
/// ## One widget, three places — by rule, not by preference
///
/// These actions appear on the appointment detail's staff rail (surface 8), on
/// the provider schedule's rows (surface 10) and on the worklist Home
/// "Today's appointments" section (surface 11). The UI-SPEC is explicit that
/// this is **one shared action widget, not three copies** (ENGINEERING.md §2
/// principle 8 / ledger **M-006** / memory `reusable-widgets-shared`) — the
/// `_StatusChip`-duplicated-eight-times lesson (DF-71) is exactly what happens
/// otherwise: a copy drifts, and a correctness fix becomes a cross-file hunt.
///
/// ## There is ONE layout now, and deleting the other one was the fix
///
/// This used to take a `layout:` of `rail` or `inline`, defaulting to **inline**
/// — a `Row(mainAxisSize: .min)` holding a full-text button plus an icon button.
/// That variant WAS the width-starvation defect: as a non-flex sibling of a
/// caller's `Expanded` content column it is measured first and takes its
/// intrinsic width, leaving the clinical content the remainder. It truncated the
/// provider schedule (`Dev Pati…` / `Arriv…` / `Over…`) and the worklist
/// (`Overb…`), and its own `ConstrainedBox(minHeight: 48)` carried a comment
/// claiming "a bounded width so the button never fights the row's title" while
/// bounding only the HEIGHT.
///
/// Once the founder's expandable row replaced both call sites, `inline` had ZERO
/// callers — but it was still the DEFAULT, so `LifecycleActions(appointment: a)`
/// would silently re-create the defect that had just been fixed twice. Keeping a
/// defective unused variant as the default is the "ship it wired, or don't ship
/// it" defect (ENGINEERING.md §11), so the variant and the `layout` parameter were
/// deleted outright. Every surface renders the rail, inside whatever chrome the
/// surface owns.
///
/// ## Why "Mark arrived" and "Start encounter" are the SAME server call
///
/// `api_arrive_appointment` (`…0119:787`) does three things atomically: it
/// flips the appointment to `arrived`, opens **or resumes** the caller's
/// treatment encounter through the `…0069` bootstrap, and stamps
/// `encounters.appointment_id` under a transaction-local DEFINER marker that
/// names exactly this appointment. Splitting it client-side (flip the status,
/// then call the bootstrap separately) would produce an **unlinked** encounter,
/// and the finalize→`fulfilled` trigger would then never close the appointment.
///
/// So both actions call it; they differ only in the follow-through:
///   * **Mark arrived** (a `booked` row) — stays put. The chip flips, the next
///     action appears. The encounter the server opened is a normal in-progress
///     draft and shows up in the actor's own "Needs attention" resume-drafts
///     strip, exactly like any other opened-but-undocumented visit.
///   * **Start encounter** (an `arrived` row) — calls it again (`arrived` is an
///     eligible input status, so it is idempotent) and NAVIGATES into the
///     record with the encounter + correlation + identity projection the call
///     returned, so the record screen needs no second audited read. That is the
///     same handoff the worklist's own "Start encounter" performs.
///
/// When an encounter was already open the server reports `resumed: true` —
/// **measured before the bootstrap runs, not inferred** — and the UI says
/// "Resuming {Patient}'s open visit." rather than silently landing somewhere
/// unexpected (DF-57: two arrives yield ONE in-progress encounter).
///
/// ## Where the writes go (M-012 / M-032)
///
/// Every RPC is fired through the **keepAlive** [appointmentRepositoryProvider],
/// never through an autoDispose notifier method: these buttons live inside
/// transient rows and inside a confirm sheet that is popped before the call
/// settles, and an autoDispose `Ref` there is the disposed-`Ref` foot-gun where
/// the call silently never runs. The no-show sheet is popped BEFORE anything
/// else runs, and [onChanged] (which invalidates providers) is awaited after
/// the RPC — never while a sheet is still up.
///
/// UI gating here is **cosmetic**. The DEFINER RPCs enforce staff authority
/// server-side (T-07-42); a row that should not offer an action simply does not
/// render one, and the server refuses it anyway.
class LifecycleActions extends ConsumerStatefulWidget {
  const LifecycleActions({
    super.key,
    required this.appointment,
    this.onChanged,
    this.showReschedule = false,
    this.showCancel = false,
  });

  final Appointment appointment;

  /// Whether [appointment] has ANY lifecycle action available.
  ///
  /// The ONE source of truth for "should an action affordance appear at all".
  /// Callers that REVEAL this widget — the schedule row's expand caret, for
  /// instance — must ask this rather than re-deriving the status predicate, so
  /// the rule can never be true in the widget and false in the control that
  /// opens it. `_build` gates on the same method, so the two cannot drift.
  ///
  /// Union of the three per-action getters below, which is exactly `booked` or
  /// `arrived`: `…0119` accepts only those for arrive and no-show, and start-
  /// encounter is the `arrived` half of the same pair. A `fulfilled`,
  /// `cancelled`, `noshow` or `waitlist` row has nothing left to act on.
  static bool hasActionsFor(Appointment appointment) =>
      appointment.status == AppointmentStatus.booked ||
      appointment.status == AppointmentStatus.arrived;

  /// Renders the staff **Reschedule** action (DF-116, closed by 07-14).
  ///
  /// It is off by default and turned on only by the appointment detail's staff
  /// RAIL: a compact schedule or worklist row has no space for a fourth action,
  /// and the UI-SPEC lists Reschedule on the rail specifically. 07-13 omitted it
  /// entirely because `RouteNames.clinicianAppointmentBook` did not exist yet —
  /// dropping a receptionist into the PATIENT's own booking journey would have
  /// been worse than not offering it.
  final bool showReschedule;

  /// Renders the **Cancel** action (D7-18), last in the rail.
  ///
  /// Off by default, and turned on only by surfaces that have room for a
  /// full-width destructive row: the appointment detail's staff rail and the
  /// schedule row's expanded action panel. A destructive action one mis-tap
  /// from "Mark arrived" is how a clinician cancels a visit they meant to
  /// check in — which is also why the compact `inline` layout this widget used
  /// to offer is gone (see the class doc).
  ///
  /// **Why cancel moved INTO this widget.** It used to live only in
  /// `appointment_detail_screen.dart`, so the schedule and worklist surfaces —
  /// which render this same rail — simply had no way to cancel. Rebuilding it
  /// per surface is the duplication ENGINEERING.md §2 principle 8 / **M-006** forbid,
  /// so the confirm+RPC+reminder-sweep behaviour lives once in
  /// [confirmAndCancelAppointment] and every surface calls that.
  ///
  /// **A known, deliberate gap:** [hasActionsFor] — which decides whether this
  /// widget renders at all — is `booked || arrived`, while the server accepts a
  /// cancel (and a reschedule) on `pending` too. A `pending` row therefore
  /// offers neither. That is currently UNREACHABLE rather than broken:
  /// `pending` is schema-reserved with **no producer in Phase 7** (DF-99 /
  /// DF-100), so no such row can exist. It is recorded rather than silently
  /// widened, because widening the reveal predicate would make an empty panel
  /// openable on `waitlist` rows, and the correct fix belongs with whichever
  /// phase actually ships a `pending` producer.
  final bool showCancel;

  /// Called after any SUCCESSFUL mutation so the caller re-reads its own
  /// derived state.
  ///
  /// This is not optional politeness: a keepAlive provider that mutates and
  /// does not reload leaves a stale row on screen until restart — the exact
  /// Phase-6 defect where a dispense showed "Dispensed 0×" until the app was
  /// killed (`b72e693`).
  final Future<void> Function()? onChanged;

  @override
  ConsumerState<LifecycleActions> createState() => _LifecycleActionsState();
}

class _LifecycleActionsState extends ConsumerState<LifecycleActions> {
  bool _busy = false;

  Appointment get _appointment => widget.appointment;

  /// The server's own eligibility, mirrored so the UI never offers an action
  /// the RPC would refuse (`…0119`: both arrive and no-show accept exactly
  /// `booked` and `arrived`).
  bool get _canArrive => _appointment.status == AppointmentStatus.booked;
  bool get _canStartEncounter =>
      _appointment.status == AppointmentStatus.arrived;
  bool get _canNoShow =>
      _appointment.status == AppointmentStatus.booked ||
      _appointment.status == AppointmentStatus.arrived;

  /// Reschedule eligibility, READ off `api_reschedule_appointment` rather than
  /// assumed to match the arrive/no-show pair — it does not.
  ///
  /// `…0119:554-556` is `status IN ('booked','pending')` OR `status = 'arrived'`
  /// AND the caller is staff. Two consequences the sibling getters above do NOT
  /// have: `pending` IS reschedulable, and `arrived` is reschedulable only for
  /// staff. This rail renders exclusively on the STAFF route, so all three
  /// statuses qualify here; a patient-side Reschedule (07-11's own affordance)
  /// answers a narrower question and is not this widget's.
  bool get _canReschedule =>
      _appointment.status == AppointmentStatus.booked ||
      _appointment.status == AppointmentStatus.pending ||
      _appointment.status == AppointmentStatus.arrived;

  /// Cancel eligibility — delegated to the domain getter that already mirrors
  /// `…0119:397` (`booked` / `arrived` / `pending`), rather than restated here.
  /// A second copy of a server precondition is how two layers come to describe
  /// different appointments (**M-004**).
  bool get _canCancel => _appointment.isCancellable;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    if (!LifecycleActions.hasActionsFor(_appointment)) {
      // A fulfilled / cancelled / no-showed row has nothing left to act on.
      // Rendering nothing is the honest state — a disabled button would
      // advertise a capability that does not exist here.
      //
      // Gated on the SHARED predicate, not on the three getters inline, so the
      // control that reveals this widget cannot disagree with the widget about
      // whether there is anything to reveal.
      return const SizedBox.shrink();
    }

    final canReschedule = widget.showReschedule && _canReschedule;

    final primaryLabel = _canStartEncounter
        ? l10n.appointmentActionStartEncounter
        : l10n.appointmentActionMarkArrived;
    final primaryIcon = _canStartEncounter
        ? Symbols.stethoscope
        : Symbols.how_to_reg;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_canArrive || _canStartEncounter)
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _busy ? null : _arrive,
              icon: _busy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(primaryIcon),
              label: Text(primaryLabel),
            ),
          ),
        // Reschedule (DF-116). NOT styled destructive: the D7-16 framing is
        // explicit that moving an appointment must not feel like losing it,
        // and the confirmation says the old one stays in the history linked
        // to the new one.
        if (canReschedule) ...[
          SizedBox(height: dimens.sm),
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _confirmReschedule,
              icon: const Icon(Symbols.edit_calendar, size: 18),
              label: Text(l10n.appointmentDetailReschedule),
            ),
          ),
        ],
        if (_canNoShow) ...[
          SizedBox(height: dimens.sm),
          SizedBox(
            height: 48,
            child: TextButton.icon(
              onPressed: _busy ? null : _confirmNoShow,
              style: TextButton.styleFrom(foregroundColor: colors.labCritical),
              icon: const Icon(Symbols.person_off, size: 18),
              label: Text(l10n.appointmentActionMarkNoShow),
            ),
          ),
        ],
        // Cancel LAST — the same position the detail's staff rail already
        // put it in when it owned this button, so lifting it in here does
        // not reorder an approved rail. It carries an icon like every other
        // button in this rail; the detail's stray icon-less copy was the
        // odd one out.
        if (widget.showCancel && _canCancel) ...[
          SizedBox(height: dimens.sm),
          SizedBox(
            height: 48,
            child: TextButton.icon(
              onPressed: _busy ? null : _cancel,
              style: TextButton.styleFrom(foregroundColor: colors.labCritical),
              icon: const Icon(Symbols.event_busy, size: 18),
              label: Text(l10n.appointmentDetailCancel),
            ),
          ),
        ],
      ],
    );
  }

  /// F2 — drop the cached availability-editor snapshot after a write that
  /// changes WHICH appointments are still standing.
  ///
  /// One method rather than the statement typed twice, because the thing that
  /// would drift is the RULE, not the call: the editor counts
  /// `status IN ('booked','arrived')` over 90 facility-local days
  /// (`…0124:214-230`), so the question every writer here has to answer is
  /// "does my write move a row ACROSS that boundary".
  ///
  ///  * **cancel** → `cancelled`, and **no-show** → `noshow` (`…0119:408/972`)
  ///    both leave the set. They call this.
  ///  * **arrive** (`…0119:846`) takes `booked`|`arrived` → `arrived` — INSIDE
  ///    the set both before and after, so the count cannot move and it
  ///    deliberately does NOT call this. That is a measured exclusion, not an
  ///    oversight: an invalidation there would spend an RPC per arrival on
  ///    every schedule row for a number that is provably unchanged.
  ///
  /// Family-wide, because this widget knows the appointment but not the
  /// `AvailabilityEditorTarget` the editor keyed its cache entry on.
  void _invalidateAvailabilityEditor() =>
      ref.invalidate(availabilityEditorProvider);

  /// Mark arrived (a `booked` row) or Start/resume the encounter (an `arrived`
  /// row). One RPC — see the class doc for why.
  Future<void> _arrive() async {
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final openRecord = _canStartEncounter;

    setState(() => _busy = true);
    try {
      final result = await ref
          .read(appointmentRepositoryProvider)
          .arrive(
            _appointment.id,
            errorMessage: l10n.appointmentLifecycleFailed,
          );
      if (!mounted) return;

      if (!result.arrived) {
        // A typed refusal is a RESULT, not an exception: the row moved on
        // (someone cancelled it, or the visit already finished). Say which —
        // never a silent no-op (T-07-35).
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l10n.appointmentArriveNotArrivable)),
          );
        await widget.onChanged?.call();
        return;
      }

      final name = result.patientName;
      final message = openRecord
          ? (result.resumed
                ? (name == null
                      ? l10n.appointmentEncounterResumingGeneric
                      : l10n.appointmentEncounterResuming(name))
                : (name == null
                      ? l10n.appointmentEncounterStartedGeneric
                      : l10n.appointmentEncounterStarted(name)))
          : (name == null
                ? l10n.appointmentArriveSuccessGeneric
                : l10n.appointmentArriveSuccess(name));

      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));

      await widget.onChanged?.call();
      if (!mounted) return;

      if (openRecord && result.encounterId != null) {
        // The same handoff the worklist performs: the record screen renders
        // from the projection this call already read under the fresh grant,
        // so opening it costs no second audited read.
        router.push(
          RouteNames.clinicianPatientRecordPath(_appointment.patientId),
          extra: <String, dynamic>{
            'encounter_id': result.encounterId,
            'correlation_id': result.correlationId,
            'record': result.record,
          },
        );
      }
    } on AppointmentException catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Reschedule (D7-16) — the STAFF entry, DF-116's second half.
  ///
  /// It confirms first, with the D7-16 framing copy the patient rail already
  /// uses ("We'll hold your current time until the new one is confirmed…"), and
  /// the confirm is `primary` rather than `errorRed` — the UI-SPEC's destructive
  /// table names this row as deliberately NOT styled destructive.
  ///
  /// The route it opens is the STAFF booking flow in reschedule mode, never the
  /// patient's own journey: same server call, correct rail. That screen resolves
  /// the original appointment's practitioner and facility itself, because
  /// `api_reschedule_appointment` re-inserts against the ORIGINAL row's pair
  /// (`…0119:209`) and offering a different choice would be a control whose
  /// answer the RPC ignores.
  Future<void> _confirmReschedule() async {
    final l10n = AppLocalizations.of(context)!;
    final router = GoRouter.of(context);

    final confirmed = await showAppointmentConfirmSheet(
      context: context,
      title: l10n.appointmentRescheduleConfirmTitle,
      body: l10n.appointmentRescheduleConfirmBody,
      confirmLabel: l10n.appointmentRescheduleConfirmConfirm,
      dismissLabel: l10n.appointmentRescheduleConfirmDismiss,
      destructive: false,
    );
    // M-032: the sheet closes itself before the push, so nothing navigates out
    // from under a live modal.
    if (confirmed != true || !mounted) return;
    router.push(RouteNames.clinicianAppointmentReschedulePath(_appointment.id));
  }

  /// Cancel (D7-18) — delegated whole to [confirmAndCancelAppointment].
  ///
  /// There is deliberately no confirm/RPC/snackbar logic here: this method owns
  /// only the busy flag and the caller's reload, so the appointment detail, the
  /// schedule panel and the worklist cannot come to cancel *differently*. The
  /// shared action already reports the outcome, including a typed refusal, so
  /// nothing is said twice.
  Future<void> _cancel() async {
    try {
      final outcome = await confirmAndCancelAppointment(
        context: context,
        ref: ref,
        appointment: _appointment,
        // The busy flag is raised by the shared action AFTER the user confirms
        // — never around the sheet itself. `_busy` swaps the primary button's
        // icon for an indeterminate spinner, and a spinner that animates while
        // a modal is open means the tree never settles.
        onBusy: (busy) {
          if (mounted) setState(() => _busy = busy);
        },
      );
      // Reload on `cancelled` AND on `refused` — a refusal means the row moved
      // on under us, so this surface is stale in exactly the case where it
      // looks like nothing happened. A dismissal changed nothing and must not
      // churn the realtime day.
      if (outcome.shouldReload) {
        // F2 — the availability editor's close-with-bookings count. It lives
        // OUTSIDE `onChanged`, deliberately: `onChanged` is the HOST's
        // knowledge of its own surface (a schedule day, a worklist), and this
        // widget has three hosts, so putting it there would fix the editor from
        // whichever host was reported and leave the other two (M-006). Full
        // rationale on `ManageAvailabilityScreen.didChangeDependencies`.
        _invalidateAvailabilityEditor();
        await widget.onChanged?.call();
      }
    } finally {
      // The shared action's own `finally` has already lowered it via [onBusy];
      // this guards the reload above, which runs after that and can itself
      // throw.
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  /// Mark no-show (D7-19) — staff, MANUAL, confirmed.
  ///
  /// ## The freed-window claim, reconciled against the real predicate
  ///
  /// The UI-SPEC left this open ("reconcile this copy against the final
  /// constraint predicate at execute time and say what is true"). Measured
  /// against the shipped SQL rather than the decision doc:
  ///
  ///  * `…0114`'s partial EXCLUDE covers `status IN ('booked','arrived',
  ///    'fulfilled')` — `noshow` is **outside** it, so the constraint no longer
  ///    holds the window.
  ///  * `…0115`'s `taken` anti-join uses the **same** three statuses, so
  ///    `api_get_available_slots` reports the window FREE again.
  ///  * `authz.is_bookable_window` has no past-time gate, so the window is
  ///    genuinely re-bookable whenever it is still on the published grid.
  ///  * There is **no sweep** — nothing is offered to anyone automatically
  ///    (D7-19: a no-show is a judgement, not a clock fact).
  ///
  /// So the confirmation says exactly that, as a footnote: the time stops being
  /// held, it can be booked again if it has not passed, and nobody is notified.
  /// The spec's own body copy claimed nothing either way; leaving it silent
  /// would have been the "paper over" the spec explicitly forbids.
  Future<void> _confirmNoShow() async {
    final l10n = AppLocalizations.of(context)!;
    final start = _appointment.startTime;
    final when = start == null
        ? l10n.appointmentDetailTitleFallback
        : AppointmentTimeFormat.whenLine(l10n, start, _appointment.timezone);

    final confirmed = await showAppointmentConfirmSheet(
      context: context,
      title: l10n.appointmentNoShowConfirmTitle,
      body: l10n.appointmentNoShowConfirmBody(when),
      footnote: l10n.appointmentNoShowFreedWindowNote,
      confirmLabel: l10n.appointmentNoShowConfirmConfirm,
      dismissLabel: l10n.appointmentNoShowConfirmDismiss,
      destructive: true,
    );
    // M-032: the sheet is closed by its own buttons BEFORE anything below
    // runs, so nothing invalidates a provider that rebuilds the route under it.
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(appointmentRepositoryProvider)
          .markNoShow(
            _appointment.id,
            errorMessage: l10n.appointmentLifecycleFailed,
          );
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              result.marked
                  ? l10n.appointmentNoShowSuccess
                  : l10n.appointmentNoShowNotNoshowable,
            ),
          ),
        );
      // F2 — `noshow` is OUTSIDE the `('booked','arrived')` set the editor
      // counts (`…0124:225`), so this write lowers the number the
      // close-with-bookings advisory states. Unconditional, exactly like the
      // `onChanged` beneath it: a refusal means the row moved on under us,
      // which is the case where the count is stale and nothing looks wrong.
      _invalidateAvailabilityEditor();
      await widget.onChanged?.call();
    } on AppointmentException catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
