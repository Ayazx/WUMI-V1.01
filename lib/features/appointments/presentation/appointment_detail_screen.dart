import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/routing/route_names.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../../../core/widgets/priority_chip.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../data/appointment_repository.dart';
import '../domain/appointment.dart';
import '../domain/appointment_status.dart';
import '../domain/appointment_time_format.dart';
import '../providers/appointment_today_provider.dart';
import '../providers/manage_availability_provider.dart';
import '../providers/patient_appointments_provider.dart';
import '../providers/provider_schedule_provider.dart';
import 'widgets/appointment_cancel_action.dart';
import 'widgets/appointment_confirm_sheet.dart';
import 'widgets/lifecycle_actions.dart';
import 'widgets/overbook_reason_sheet.dart';

/// The appointment detail — UI-SPEC surface 8 (D7-16 / D7-18 / D7-20).
///
/// **ONE screen, a ROLE-RESOLVED action rail.** The patient route
/// (`/patient/appointments/:id`) and the clinician route
/// (`/clinician/appointment/:id`, added in 07-13/07-14) mount this same widget;
/// only [rail] differs. That is the `07-RESEARCH.md` recommended structure and
/// the reason the hero, the link rows, the zone note and every state below are
/// written once rather than twice.
///
/// 07-11 wired the PATIENT rail; **07-13 wired the STAFF rail** onto the same
/// widget, exactly as this seam was designed for.
enum AppointmentDetailRail {
  /// Reschedule (outlined) + Cancel appointment (text, `errorRed`).
  patient,

  /// Mark arrived → Start encounter · Mark no-show (the SHARED
  /// [LifecycleActions] widget, not a copy) + Cancel.
  ///
  /// **Reschedule is deliberately absent from this rail.** The patient path
  /// hands off to the patient booking flow to pick the new time; the staff
  /// equivalent is the staff booking flow, which **07-14** owns. Offering a
  /// button that would drop a receptionist into the patient's own booking
  /// journey would be worse than not offering it yet (registered as DF-116).
  staff,
}

class AppointmentDetailScreen extends ConsumerStatefulWidget {
  const AppointmentDetailScreen({
    super.key,
    required this.appointmentId,
    this.rail = AppointmentDetailRail.patient,
  });

  final String appointmentId;
  final AppointmentDetailRail rail;

  @override
  ConsumerState<AppointmentDetailScreen> createState() =>
      _AppointmentDetailScreenState();
}

class _AppointmentDetailScreenState
    extends ConsumerState<AppointmentDetailScreen> {
  /// True while a cancel RPC is in flight — the rail goes busy rather than
  /// leaving the buttons live for a second tap.
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(appointmentDetailProvider(widget.appointmentId));
    final appointment = async.value;
    // hasError before isLoading — Riverpod 3 parks a failure in
    // `AsyncLoading(error: …, retrying)`, so the other order makes this
    // screen's error state unreachable. See [asyncReadFailed].
    final failed = asyncReadFailed(async);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          appointment?.startTime == null
              ? l10n.appointmentDetailTitleFallback
              : AppointmentTimeFormat.weekdayDate(
                  appointment!.startTime!,
                  appointment.timezone,
                ),
        ),
      ),
      body: SafeArea(
        child: appointment == null
            ? (failed
                  ? _DetailError(
                      onRetry: () => ref.invalidate(
                        appointmentDetailProvider(widget.appointmentId),
                      ),
                    )
                  : const _DetailSkeleton())
            : _DetailBody(
                appointment: appointment,
                rail: widget.rail,
                busy: _busy,
                onCancel: () => _confirmCancel(appointment),
                onReschedule: () => _confirmReschedule(appointment),
                onLifecycleChanged: () => _reloadAfterLifecycle(appointment.id),
              ),
      ),
    );
  }

  /// Re-read after a lifecycle write (arrive / start encounter / no-show).
  ///
  /// The audited detail RPC is what tells this screen the appointment's NEW
  /// status, and the provider surfaces reconcile so the row the staff member
  /// just acted on is not left stale behind them — the Phase-6 lesson that a
  /// keepAlive provider which mutates must reload its own derived state.
  Future<void> _reloadAfterLifecycle(String appointmentId) async {
    ref.invalidate(appointmentDetailProvider(appointmentId));
    await ref.read(appointmentTodayProvider.notifier).refresh();
  }

  /// The D7-18 cancel — this screen's THIN half.
  ///
  /// The behaviour (confirm sheet → RPC → outcome copy → device-reminder sweep)
  /// moved to [confirmAndCancelAppointment] so the schedule row's expanded
  /// action panel could offer the same action instead of growing a second copy
  /// of it (**M-006**). What stays here is the only part that is genuinely this
  /// screen's: WHICH providers must re-read afterwards.
  ///
  /// The M-032 and M-012 orderings that used to be documented here are now
  /// enforced inside the shared action — the sheet pops itself before anything
  /// else runs, and every keepAlive dependency is resolved before the first
  /// await. (The comment this replaced claimed the notification service was
  /// "read before any await"; it was in fact read after the RPC. The shared
  /// action actually does what that sentence promised.)
  Future<void> _confirmCancel(Appointment appointment) async {
    try {
      // The confirm sheet, the RPC, the outcome copy and the D7-39b device
      // reminder sweep all live in ONE place now, shared with the schedule
      // row's expanded action panel (M-006 — this method used to BE that
      // implementation, and it was the only one, which is exactly why no other
      // surface could cancel).
      final outcome = await confirmAndCancelAppointment(
        context: context,
        ref: ref,
        appointment: appointment,
        // Raised only AFTER the user confirms. `busy` renders an indeterminate
        // spinner in this rail's buttons; raising it around the confirm sheet
        // would spin the rail before the user agreed to anything and would keep
        // the tree from ever settling.
        onBusy: (busy) {
          if (mounted) setState(() => _busy = busy);
        },
      );
      if (!mounted) return;

      // Re-read on `cancelled` AND on `refused`. A refusal means the row moved
      // on under us — this screen is showing a status the server has already
      // left — so it is precisely the case that must not be treated as "nothing
      // happened". A dismissal falls through and touches nothing.
      if (!outcome.shouldReload) return;

      // This screen re-reads through the audited RPC, and the patient tab's
      // rails move the row from Upcoming to Cancelled.
      //
      // ONLY those two. This method is now reached exclusively from the PATIENT
      // rail — the staff rail's Cancel lives inside `LifecycleActions` and
      // reloads through `onLifecycleChanged`, exactly like arrive and no-show
      // already did. The `rail == staff` branch that used to sit here refreshed
      // the provider surfaces; it became unreachable the moment the staff
      // button moved, and a dead branch that LOOKS like it still guards
      // something is the "ship it wired or don't ship it" defect (§11).
      ref.invalidate(appointmentDetailProvider(appointment.id));
      ref.invalidate(patientAppointmentsProvider);
      // F2 — a cancel takes the row OUT of the `('booked','arrived')` set the
      // availability editor counts (`…0124:225`), so the number its
      // close-with-bookings advisory states just changed. Full rationale — and
      // why an autoDispose provider survives a screen at all — sits on
      // `ManageAvailabilityScreen.didChangeDependencies`. This rail is the patient's; the
      // staff rail cancels through `LifecycleActions`, which invalidates it in
      // the same breath, so BOTH cancel paths carry the fix rather than the one
      // the device happened to walk (ENGINEERING.md §2 principle 8 / M-006).
      ref.invalidate(availabilityEditorProvider);
    } finally {
      // The shared action's own `finally` already lowered it via [onBusy]; this
      // only covers a throw from the invalidations above.
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  /// The D7-16 reschedule: confirm with the reassurance framing, then hand off
  /// to the booking flow carrying this appointment's id.
  ///
  /// **The move itself is ONE server call** (`api_reschedule_appointment`), not
  /// a client-side cancel-then-book: the RPC holds the cancel and the insert in
  /// one subtransaction so a lost race unwinds both and leaves the original
  /// still `booked` (LBF-10). Emulating it here is precisely how a patient ends
  /// up with no appointment at all.
  ///
  /// The new time is picked in the booking flow, which is why this hands off
  /// rather than opening its own picker — a second date-strip/free-times
  /// implementation is exactly the duplication D7-34/DF-90 exists to stop. The
  /// handoff contract is [RouteNames.patientAppointmentReschedulePath]; 07-12's
  /// confirm step reads `rescheduleOf` and calls
  /// [AppointmentRepository.reschedule] instead of the booking RPC.
  Future<void> _confirmReschedule(Appointment appointment) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await _confirmSheet(
      title: l10n.appointmentRescheduleConfirmTitle,
      body: l10n.appointmentRescheduleConfirmBody,
      confirmLabel: l10n.appointmentRescheduleConfirmConfirm,
      dismissLabel: l10n.appointmentRescheduleConfirmDismiss,
      // Deliberately NOT styled destructive: nothing is lost, and the copy says
      // so. `errorRed` here would make the safest action on the screen look
      // like the dangerous one.
      destructive: false,
    );
    if (confirmed != true || !mounted) return;
    context.push(RouteNames.patientAppointmentReschedulePath(appointment.id));
  }

  /// The confirm sheet — Treatment **A · Calm Clinical**, `radiusLg`.
  ///
  /// The implementation moved to `widgets/appointment_confirm_sheet.dart` in
  /// 07-13, because the no-show confirmation needs the identical sheet and a
  /// second copy of it is what ENGINEERING.md §2 principle 8 / **M-006** forbid.
  /// Cancel, reschedule and no-show now share ONE implementation.
  Future<bool?> _confirmSheet({
    required String title,
    required String body,
    required String confirmLabel,
    required String dismissLabel,
    required bool destructive,
  }) => showAppointmentConfirmSheet(
    context: context,
    title: title,
    body: body,
    confirmLabel: confirmLabel,
    dismissLabel: dismissLabel,
    destructive: destructive,
  );
}

/// The loaded detail: hero → link rows → cross-zone note → action rail.
class _DetailBody extends ConsumerWidget {
  const _DetailBody({
    required this.appointment,
    required this.rail,
    required this.busy,
    required this.onCancel,
    required this.onReschedule,
    required this.onLifecycleChanged,
  });

  final Appointment appointment;
  final AppointmentDetailRail rail;
  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onReschedule;

  /// Re-reads this screen (and the provider surfaces) after a lifecycle write.
  final Future<void> Function() onLifecycleChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final start = appointment.startTime;

    // The successor's id lives on the REPLACEMENT row, so it can only be
    // resolved by looking across the patient's list. When the list is not
    // loaded (a cold deep-link, e.g. from the debug menu) the row still renders
    // — as a NON-tappable generic marker, which is a true statement rather than
    // a link that goes nowhere.
    final movedToId = ref
        .watch(patientAppointmentsProvider)
        .value
        ?.where((a) => a.previousAppointmentId == appointment.id)
        .map((a) => a.id)
        .firstOrNull;

    final crossZone =
        start != null &&
        AppointmentTimeFormat.deviceRendersDifferently(
          start,
          appointment.timezone,
        );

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
                AppointmentStatusChip(
                  status: appointment.status,
                  // The overbook MARKER shows on BOTH rails; the recorded
                  // overbook REASON is staff-only and is rendered further down
                  // this column under `rail == staff` (T-07-33). The RPC hands
                  // `overbook_reason` to the patient too — one projection,
                  // `…0123` — so that gate is the whole mitigation, not a
                  // second line of defence.
                  marker: appointment.isOverbook
                      ? AppointmentMarker.overbooked
                      : null,
                ),
                SizedBox(height: dimens.md),
                // DF-111, closed by `…0122`: WHO and WHERE. Read separately from
                // the appointment itself, so a failed or absent label degrades to
                // the row 07-11 shipped (time · status · purpose) rather than
                // failing the whole screen — the honest fallback, not a blank
                // field and not a fabricated name.
                // DF-114, closed by `…0123`: on the STAFF rail the load-bearing
                // question is WHOSE appointment this is, so the patient's name
                // leads. Deliberately absent from the patient's own rail — the
                // RPC has no patient limb, so asking there would return nothing
                // and write nothing.
                if (rail == AppointmentDetailRail.staff)
                  _PatientLine(appointmentId: appointment.id),
                _ProviderLine(appointmentId: appointment.id),
                Text(
                  start == null
                      ? l10n.appointmentsWaitlistNoTime
                      : AppointmentTimeFormat.rangeWithZone(
                          l10n,
                          start,
                          appointment.endTime,
                          appointment.timezone,
                        ),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (start == null && appointment.desiredDate != null) ...[
                  SizedBox(height: dimens.xs),
                  Text(
                    l10n.appointmentsWaitlistFor(
                      AppointmentTimeFormat.calendarDate(
                        appointment.desiredDate!,
                      ),
                    ),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
                if (appointment.description != null) ...[
                  SizedBox(height: dimens.md),
                  Text(
                    l10n.appointmentPurposeLabel,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  SizedBox(height: dimens.xs / 2),
                  Text(
                    appointment.description!,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
                // D7-05 / UI-SPEC surface 8: an overbooked appointment shows
                // the marker PLUS its recorded reason — to staff, never to the
                // patient. The `rail` gate is the T-07-33 mitigation (the RPC
                // projects the column to both rails), and `tryParse` returning
                // null covers the ordinary case of a row overbooked before the
                // coded picker shipped with nothing recorded at all.
                if (rail == AppointmentDetailRail.staff)
                  ...switch (RecordedOverbookReason.tryParse(
                    appointment.overbookReason,
                  )) {
                    null => const <Widget>[],
                    final recorded => <Widget>[
                      SizedBox(height: dimens.md),
                      Text(
                        l10n.appointmentOverbookReasonLabel,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      SizedBox(height: dimens.xs / 2),
                      Text(
                        recorded.note == null
                            ? recordedOverbookReasonLabel(
                                l10n,
                                recorded.reason,
                              )
                            : '${recordedOverbookReasonLabel(l10n, recorded.reason)} · ${recorded.note}',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ],
                  },
                // Booking provenance. ONE line, resolved per rail — see
                // [_provenanceLabel] for why the two rails cannot share a
                // predicate. Renders nothing when the answer is unknown.
                if (_provenanceLabel(ref, l10n) case final provenance?) ...[
                  SizedBox(height: dimens.md),
                  Text(
                    // Deliberately unnamed: no shipped read path discloses a
                    // staff member's name to a patient (DF-111). "Booked by
                    // {Nurse Sana}" would be a fabrication.
                    provenance,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (appointment.previousAppointmentId != null) ...[
          SizedBox(height: dimens.md),
          _LinkRow(
            rail: rail,
            marker: AppointmentMarker.movedFrom,
            targetId: appointment.previousAppointmentId,
          ),
        ],
        if (appointment.wasCancelledByReschedule) ...[
          SizedBox(height: dimens.md),
          _LinkRow(
            rail: rail,
            marker: AppointmentMarker.movedTo,
            targetId: movedToId,
          ),
        ],
        if (crossZone) ...[
          SizedBox(height: dimens.md),
          Text(
            l10n.appointmentCrossZoneNote(
              AppointmentTimeFormat.zoneAbbreviation(
                start,
                appointment.timezone,
              ),
            ),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
        ],
        SizedBox(height: dimens.xl),
        ..._rail(context, l10n, dimens),
      ],
    );
  }

  /// True when someone other than the signed-in user created the row.
  ///
  /// Reads the uid from [authStateProvider] rather than the Supabase singleton
  /// so the line is overridable in a test.
  ///
  /// **DF-135 — this is a PATIENT-rail predicate, and the caller enforces that.**
  /// "Someone other than me" answers "did clinic staff book this?" only while
  /// *me* is the patient. On the staff rail the signed-in user is the clinician,
  /// so the same comparison inverts: an appointment the PATIENT booked reads as
  /// `bookedBy != me` and rendered "Booked by clinic staff" to the doctor, while
  /// one the doctor had just booked themself rendered NOTHING. Measured on-device
  /// against the DB, both directions wrong, on a clinical provenance line.
  ///
  /// It stays scoped because the client cannot ask the right question here: the
  /// row carries `booked_by_uid` (an auth uid) and `patient_id` (a `patients`
  /// row id), and nothing in the payload maps one to the other. The STAFF rail's
  /// answer therefore comes from the server instead — see [_provenanceLabel].
  bool _bookedByStaff(WidgetRef ref) {
    final bookedBy = appointment.bookedByUid;
    if (bookedBy == null) return false;
    final me = ref.watch(authStateProvider).value?.id;
    if (me == null) return false;
    return bookedBy != me;
  }

  /// The one booking-provenance line, resolved for whichever rail is mounted —
  /// or null when the honest answer is "we don't know".
  ///
  /// **DF-136.** The two rails ask the same question of different subjects, so
  /// they cannot share a predicate:
  ///
  /// * PATIENT rail — the signed-in user IS the subject, so [_bookedByStaff]'s
  ///   "not me" is exactly right, and it needs no server support. A proxy
  ///   viewing a dependent's appointment is handled by the same comparison: the
  ///   parent who booked it sees nothing, and a staff-booked one still says so.
  /// * STAFF rail — the signed-in user is the clinician, so "not me" answers a
  ///   question nobody asked. `…0126` compares `booked_by_uid` against the
  ///   PATIENT's own `user_id` inside the audited RPC and returns only the
  ///   boolean, so the patient's uid never reaches this device.
  ///
  /// Null is a real third state and is rendered as nothing at all: an
  /// appointment with no recorded booker (seed/legacy rows) or a patient record
  /// with no linked account is *unknown*, and saying "Booked by clinic staff"
  /// about it would be the DF-135 mistake in a new place.
  String? _provenanceLabel(WidgetRef ref, AppLocalizations l10n) =>
      switch (rail) {
        AppointmentDetailRail.patient =>
          _bookedByStaff(ref) ? l10n.appointmentsBookedByStaff : null,
        AppointmentDetailRail.staff => switch (appointment.bookedBySelf) {
          true => l10n.appointmentsBookedByPatient,
          false => l10n.appointmentsBookedByStaff,
          null => null,
        },
      };

  /// The action rail, resolved by role and by what the SERVER will actually
  /// accept.
  ///
  /// The eligibility mirrors `…0119`'s own preconditions, so the UI never
  /// offers an action the RPC would refuse. It is cosmetic — the DEFINER RPC is
  /// the authority — but offering a button that always fails is its own defect.
  List<Widget> _rail(
    BuildContext context,
    AppLocalizations l10n,
    WumiDimens dimens,
  ) {
    final colors = context.wumiColors;

    if (rail == AppointmentDetailRail.staff) {
      // The SHARED lifecycle widget, identical here and on a schedule row and
      // on a worklist row (principle 8 / M-006) — never a rail-shaped copy.
      // It renders nothing at all on a terminal appointment, which is the
      // honest state: there is nothing left to act on.
      return [
        LifecycleActions(
          appointment: appointment,
          onChanged: onLifecycleChanged,
          // DF-116 closed by 07-14: the staff rail ENDS in Reschedule + Cancel,
          // as the UI-SPEC specifies. 07-13 omitted Reschedule because the
          // staff booking route did not exist and the only alternative was
          // dropping a receptionist into the PATIENT's own booking journey.
          showReschedule: true,
          // Cancel used to be a SEPARATE button appended right here, which is
          // why no other surface rendering this same rail could offer it. It is
          // now inside the shared widget, in the same last position and with
          // the same destructive styling, so the schedule row's expanded panel
          // gets it for free and the two can never diverge (M-006).
          showCancel: true,
        ),
      ];
    }

    final canCancel = appointment.isCancellable;
    final canReschedule = appointment.isReschedulable;

    // A finished, cancelled or missed appointment reduces to "Book again" —
    // the one thing that is still useful to the patient here.
    if (!canCancel && !canReschedule) {
      return [
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: () => context.push(RouteNames.patientAppointmentBook),
            icon: const Icon(Symbols.calendar_add_on),
            label: Text(l10n.appointmentsBookAgain),
          ),
        ),
      ];
    }

    return [
      if (canReschedule)
        SizedBox(
          height: 52,
          child: OutlinedButton.icon(
            onPressed: busy ? null : onReschedule,
            icon: const Icon(Symbols.event_repeat),
            label: Text(l10n.appointmentDetailReschedule),
          ),
        ),
      if (canReschedule && canCancel) SizedBox(height: dimens.sm),
      if (canCancel)
        SizedBox(
          height: 48,
          child: TextButton(
            onPressed: busy ? null : onCancel,
            style: TextButton.styleFrom(foregroundColor: colors.labCritical),
            child: busy
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.appointmentDetailCancel),
          ),
        ),
    ];
  }
}

/// A "Moved from / Moved to" row.
///
/// Tappable ONLY when the linked appointment's id is known. With no id it is a
/// plain marker: the fact ("this was moved") is true and worth stating even
/// when the destination cannot be resolved, but a tap that goes nowhere is not.
/// `Ayesha Khan` over `Pediatrics · Wumi Dev Clinic` — the DF-111 hero line.
///
/// Renders NOTHING at all while the label read is in flight or when it came back
/// without a name: a header made of separators, or a "Loading…" placeholder in a
/// hero, is worse than the honest absence 07-11 already shipped. The label is a
/// separate read from the appointment for exactly that reason.
class _ProviderLine extends ConsumerWidget {
  const _ProviderLine({required this.appointmentId});

  final String appointmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final label = ref.watch(appointmentLabelProvider(appointmentId)).value;

    if (label == null || label.isEmpty) return const SizedBox.shrink();

    final detail = <String>[
      if (label.practitionerSpecialty != null) label.practitionerSpecialty!,
      if (label.facilityLabel != null) label.facilityLabel!,
    ];

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label.practitionerLabel != null)
            Text(label.practitionerLabel!, style: theme.textTheme.titleMedium),
          if (detail.isNotEmpty)
            Text(
              detail.join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

/// `Patient` over the patient's display name — the DF-114 staff line.
///
/// Renders NOTHING while the audited label read is in flight or when it came
/// back without a name, for the same reason [_ProviderLine] does: a caption over
/// an empty value, or a "Loading…" placeholder, is worse than the honest absence
/// 07-13 already shipped. The read is a separate provider precisely so a failed
/// label cannot take the detail screen down with it.
class _PatientLine extends ConsumerWidget {
  const _PatientLine({required this.appointmentId});

  final String appointmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final theme = Theme.of(context);
    final names =
        ref
            .watch(
              schedulePatientLabelsProvider(
                scheduleLabelKey(<String>[appointmentId]),
              ),
            )
            .value ??
        const <String, String>{};
    final name = names[appointmentId];

    if (name == null) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: dimens.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.appointmentPatientLabel,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          SizedBox(height: dimens.xs / 2),
          Text(name, style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.rail,
    required this.marker,
    required this.targetId,
  });

  /// DF-133 — the link has to land on the rail the ACTOR is standing on.
  ///
  /// This row used to push `patientAppointmentDetailPath` unconditionally. On
  /// the patient rail that is right; on the STAFF rail it pushes a route the
  /// clinician is not authorized for, so the router redirects mid-push
  /// (`/patient/appointments/<id>` -> `/doctor/home`) and Navigator asserts
  /// `!keyReservation.contains(key)` — a full-screen red ErrorWidget, not a
  /// silent no-op. Both link rows (movedFrom AND movedTo) rendered through
  /// this one widget, so both crashed on both of the staff surfaces that host
  /// this screen; passing the rail fixes every one of them at once (M-006).
  final AppointmentDetailRail rail;

  final AppointmentMarker marker;
  final String? targetId;

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;
    final id = targetId;

    final content = Padding(
      padding: EdgeInsetsDirectional.all(dimens.md),
      child: Row(
        children: [
          Expanded(child: AppointmentMarkerChip(marker: marker)),
          if (id != null)
            Icon(Symbols.chevron_right, size: 20, color: colors.textSecondary),
        ],
      ),
    );

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dimens.radiusMd),
        side: BorderSide(color: colors.border),
      ),
      child: id == null
          ? content
          : InkWell(
              borderRadius: BorderRadius.circular(dimens.radiusMd),
              onTap: () => context.push(
                switch (rail) {
                  AppointmentDetailRail.patient =>
                    RouteNames.patientAppointmentDetailPath(id),
                  AppointmentDetailRail.staff =>
                    RouteNames.clinicianAppointmentDetailPath(id),
                },
              ),
              child: content,
            ),
    );
  }
}

/// "Couldn't open this appointment" — the absent-row and the unauthorized-row
/// case share this state, because the RPC deliberately raises the SAME
/// `not_authorized` for both (no existence oracle, `…0116:423`).
class _DetailError extends StatelessWidget {
  const _DetailError({required this.onRetry});

  final VoidCallback onRetry;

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
          l10n.appointmentDetailErrorTitle,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SizedBox(height: dimens.sm),
        Text(
          l10n.appointmentDetailErrorBody,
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
            label: Text(l10n.appointmentsRetry),
          ),
        ),
      ],
    );
  }
}

/// The hero + meta skeleton, in the real layout's shape (UX-PATTERNS P2).
class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.wumiColors;
    final dimens = context.wumiDimens;

    Widget bar(double height, {double widthFactor = 1}) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: Container(
          height: height,
          margin: EdgeInsetsDirectional.only(bottom: dimens.sm),
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: BorderRadius.circular(dimens.radiusSm),
          ),
        ),
      ),
    );

    return ListView(
      padding: EdgeInsetsDirectional.all(dimens.md),
      children: [
        bar(140),
        SizedBox(height: dimens.md),
        bar(56),
        SizedBox(height: dimens.xl),
        bar(52),
        bar(48, widthFactor: 0.6),
      ],
    );
  }
}
