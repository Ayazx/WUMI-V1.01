import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/notifications/notification_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/appointment_repository.dart';
import '../../domain/appointment.dart';
import '../../domain/appointment_time_format.dart';
import '../../providers/patient_appointments_provider.dart';
import 'appointment_confirm_sheet.dart';

/// What [confirmAndCancelAppointment] actually did.
///
/// A bare `bool` was not enough, and the distinction is load-bearing rather
/// than tidy: a **refusal** and a **dismissal** are both "not cancelled", but
/// they demand opposite reactions. `not_cancellable` means the row MOVED ON
/// under the user — somebody else cancelled it, or the visit completed — so
/// every surface showing that appointment is now stale and must re-read.
/// A dismissal changed nothing, and re-reading after one would churn a realtime
/// day for no reason. Collapsing the two is how a screen ends up displaying a
/// `booked` row the server has already finished with.
enum AppointmentCancelOutcome {
  /// The user backed out of the confirmation. Nothing was sent.
  dismissed,

  /// The server flipped the row to `cancelled`.
  cancelled,

  /// The server refused with `not_cancellable` — the row is no longer in an
  /// eligible status. Already reported to the user.
  refused,

  /// The call threw (offline, or a Postgrest failure). Already reported.
  failed;

  /// Whether the caller's view of this appointment is now out of date.
  ///
  /// True for both [cancelled] and [refused]: the row changed either way, and
  /// in the refusal case it changed in a way this client has not seen yet.
  bool get shouldReload =>
      this == AppointmentCancelOutcome.cancelled ||
      this == AppointmentCancelOutcome.refused;
}

/// **THE** cancel action (D7-18) — confirm → RPC → say what happened → kill the
/// device reminders. One implementation, every surface.
///
/// ## Why this is a function and not a fourth copy
///
/// Cancel is offered in four places: the patient detail rail, the staff detail
/// rail, the provider schedule row's expanded action panel, and (from the same
/// panel) the worklist. Before this existed the confirm+RPC+sweep sequence lived
/// inline in `appointment_detail_screen.dart` and the other surfaces simply had
/// no cancel at all. Adding it by copying that method into each caller is the
/// exact `_StatusChip`-duplicated-eight-times failure DF-71 recorded and the
/// founder's "a widget used in more than one place MUST be ONE shared thing"
/// rule (ENGINEERING.md §2 principle 8 / ledger **M-006**) forbids — a copy drifts,
/// and then the reminder sweep below exists on one screen and not the others.
///
/// It is a FUNCTION rather than a widget because the four callers render
/// genuinely different chrome (a full-width destructive `TextButton` on a rail,
/// a row in an action panel) around identical BEHAVIOUR. Sharing the behaviour
/// and letting each surface own its chrome is the split that actually holds;
/// forcing one widget would have produced a `layout` enum with four arms.
///
/// ## The ordering rules this encodes (M-012 / M-032)
///
///  * Every keepAlive dependency — the repository, the notification service —
///    is read BEFORE any `await`. These callers include a transient schedule-row
///    panel, and an autoDispose `Ref` resolved after an await is the foot-gun
///    where the RPC silently never runs or its success is discarded.
///  * The reminder LEADS are read up front for the same reason:
///    `reminderPreferencesProvider` is `@riverpod` (autoDispose), so touching it
///    after the await would be exactly that hazard. Reading it early costs one
///    cheap provider init and removes the hazard for every caller at once —
///    nobody can forget it, because there is no parameter to forget.
///  * The confirm sheet pops ITSELF (it returns a bool through
///    `Navigator.pop`), so nothing below runs while a modal is still up and no
///    provider is invalidated under a live sheet.
///
/// ## What it deliberately does NOT do
///
/// It does not invalidate or refresh any provider. Which surfaces must re-read
/// after a cancel is the CALLER's knowledge — the detail screen re-reads its own
/// audited RPC plus the patient rails, a schedule row reconciles its realtime
/// day. Returning a bool and letting the caller reload is what keeps this usable
/// from all four places; a hard-coded invalidation list here would be wrong on
/// three of them.
///
/// Returns which of the four things happened, because callers need to tell them
/// apart — see [AppointmentCancelOutcome]. A silent no-op is T-07-35 and is
/// never acceptable here: every outcome except [AppointmentCancelOutcome.dismissed]
/// has already told the user what occurred before this returns.
Future<AppointmentCancelOutcome> confirmAndCancelAppointment({
  required BuildContext context,
  required WidgetRef ref,
  required Appointment appointment,
  ValueChanged<bool>? onBusy,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);

  // Resolved BEFORE the first await — see the ordering rules above.
  //
  // ALL THREE, including the reminder leads. An earlier revision read the leads
  // after the confirm sheet "so a staff device does not fire a patient-scoped
  // read just for opening a sheet" — a real but trivial saving, bought with a
  // correctness hole a code review found: the sheet is navigator-owned, so a
  // realtime reconcile can dispose the schedule-row panel while the sheet is
  // still up. `reminderPreferencesProvider` is `@riverpod` (autoDispose), so
  // reading it on the far side of that await throws — and it threw OUTSIDE the
  // `try` below, which meant the sheet closed, the RPC never ran, and NOTHING
  // was reported to the user. A silent cancel failure is the worst possible
  // outcome for this action.
  //
  // The comment that used to sit here already claimed this ordering. It was
  // wrong about the code one line beneath it, which is the whole reason the
  // rule is "verify the property or delete the claim".
  final repository = ref.read(appointmentRepositoryProvider);
  final notifications = ref.read(notificationServiceProvider);
  final leads = ref.read(reminderPreferencesProvider).value ?? const <int>[];

  final when = appointment.startTime == null
      ? l10n.appointmentDetailTitleFallback
      : AppointmentTimeFormat.whenLine(
          l10n,
          appointment.startTime!,
          appointment.timezone,
        );

  final confirmed = await showAppointmentConfirmSheet(
    context: context,
    title: l10n.appointmentCancelConfirmTitle,
    body: l10n.appointmentCancelConfirmBody(when),
    confirmLabel: l10n.appointmentCancelConfirmConfirm,
    // "Keep it" — an EXPLICIT safe dismissal. Never "Cancel"/"OK": on a screen
    // whose destructive action is itself called Cancel, "Cancel" means both
    // things at once (UI-SPEC destructive-confirmation table).
    dismissLabel: l10n.appointmentCancelConfirmDismiss,
    destructive: true,
  );
  if (confirmed != true) return AppointmentCancelOutcome.dismissed;

  // Busy starts HERE — after the user commits, not while the sheet is open.
  //
  // This is load-bearing, not cosmetic. `busy` drives a
  // `CircularProgressIndicator` on every caller's rail, and an indeterminate
  // spinner animates forever: raising it around the CONFIRM step leaves the
  // whole rail spinning behind the sheet before the user has agreed to
  // anything, and it means the widget tree can never quiesce — `pumpAndSettle`
  // times out, which is exactly how this was caught.
  onBusy?.call(true);

  try {
    final result = await repository.cancel(
      appointment.id,
      errorMessage: l10n.appointmentCancelFailed,
    );

    // A refusal is a RESULT, not an exception: the server returns
    // {cancelled:false, reason:'not_cancellable'} when the row moved on. Say
    // which one happened — never a silent no-op (T-07-35).
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            result.cancelled
                ? l10n.appointmentCancelSuccess
                : l10n.appointmentCancelNotCancellable,
          ),
        ),
      );

    // Kill this appointment's DEVICE reminders immediately (D7-39b).
    //
    // A caller's list reload would eventually sweep them, but only once the
    // list actually rebuilds. If the app is killed in between, a reminder
    // saying "You have an appointment tomorrow" would still ring for a visit
    // that is not happening. That is the one failure this direct call exists to
    // prevent, and it costs one cheap platform call. A failure is swallowed
    // inside the service, because there is nothing useful a user can do about a
    // background alarm reconcile.
    if (result.cancelled) {
      // AWAITED, not fire-and-forget.
      //
      // The justification above is crash safety: kill the alarms NOW so a
      // cancelled visit cannot ring. `unawaited` defeated exactly that —
      // `cancelForAppointment` itself awaits initialization, a pending-id
      // query and one platform cancel per lead, so backgrounding or killing
      // the app right after the success SnackBar could interrupt the very
      // cleanup this call exists to guarantee. Awaiting costs the user a few
      // milliseconds on a screen they are already leaving, and the service
      // swallows its own failures internally (returns 0), so awaiting cannot
      // surface a platform error to the patient.
      await notifications.cancelForAppointment(
        appointment.id,
        l10n,
        currentLeads: leads,
      );
      return AppointmentCancelOutcome.cancelled;
    }
    return AppointmentCancelOutcome.refused;
  } on AppointmentException catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.message)));
    return AppointmentCancelOutcome.failed;
  } finally {
    // Always lowered, on every exit from the committed path — a spinner left
    // raised by a thrown RPC is a rail the user can never use again without
    // leaving the screen.
    onBusy?.call(false);
  }
}
