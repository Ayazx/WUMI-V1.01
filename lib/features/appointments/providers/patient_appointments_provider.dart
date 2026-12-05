import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/notifications/notification_service.dart';
import '../../../l10n/app_localizations.dart';
import '../data/appointment_repository.dart';
import '../domain/appointment.dart';
import '../domain/provider_search.dart';

part 'patient_appointments_provider.g.dart';

/// The patient's own appointment list (surface 1).
///
/// ## Deliberately a plain request-response provider
///
/// D7-33 scopes realtime to the PROVIDER today-view (07-13). The patient tab is
/// a list the patient opens and reads; giving it a socket would add the
/// reconnecting banner, the buffered-changes pill and the M-047 generation-token
/// machinery to a surface with no live-arrival story — a fake-live view is worse
/// than an honest static one (UI-SPEC § Realtime). It reloads on open and on
/// [refresh].
///
/// ## Where the writes are, and why they are not here
///
/// There is no `cancel` / `reschedule` method on this notifier **on purpose**.
/// Both are fired from a transient confirm sheet that is popped before the RPC
/// settles; calling an autoDispose notifier's async method from a widget that is
/// already gone is the disposed-`Ref` foot-gun (ledger **M-012** / DF-56 /
/// DF-63) — the call silently never runs, or its success is discarded. The
/// screens call the **keepAlive** [appointmentRepositoryProvider] directly and
/// then invalidate this provider, which is the shape the pharmacy inline-Accept
/// already uses (T-06-24).
///
/// autoDispose (not keepAlive) is correct here for the opposite reason: the list
/// is PHI, so it must not outlive the screen that shows it and leak across a
/// sign-out into another account's session.
/// ## Where the device reminders are re-synced, and why it is HERE
///
/// UI-SPEC 16 requires a re-sync "on every appointment-list load AND after every
/// book / reschedule / cancel". Those are not two hooks — **every write path in
/// this feature already invalidates this provider**, verified rather than
/// assumed (`grep -rn "patientAppointmentsProvider" lib/`):
///
/// | Write | Invalidation site |
/// |---|---|
/// | book | `book_appointment_screen.dart:1303` |
/// | reschedule | the same `_finish`, via the booking flow |
/// | cancel | `appointment_detail_screen.dart:180` |
///
/// So hooking [build] and [refresh] covers both halves of the rule with ONE
/// trigger. Wiring the repository's write methods as well would fire the sweep
/// twice per write for no gain — and a second, differently-timed producer of the
/// same alarms is exactly how a "deterministic id" stops being the thing that
/// prevents duplicates.
///
/// The one thing an invalidation cannot do is act before the app is killed, so
/// cancel ALSO calls `NotificationService.cancelForAppointment` directly at the
/// call site: a reminder saying "you have an appointment tomorrow" about a visit
/// the patient has already cancelled must die immediately, not at the next open.
@riverpod
class PatientAppointments extends _$PatientAppointments {
  @override
  Future<List<Appointment>> build() async {
    final service = ref.watch(notificationServiceProvider);
    final active = service.accountGuard();
    final rows = await ref.watch(appointmentRepositoryProvider).listMine();
    if (ref.mounted && active()) _scheduleResync(rows, service, active);
    return rows;
  }

  /// Fire-and-forget the device re-sync (D7-39b).
  ///
  /// Deliberately NOT awaited: the list is what the patient is waiting for, and
  /// a platform-channel round trip must never sit between the read and the
  /// render. Deliberately silent on failure: UI-SPEC 16 § States → Error says a
  /// failed device re-sync is invisible and retries on the next list load. The
  /// PERMISSION states are the loud part, and they live on surface 9.
  ///
  /// The repository and the service are both read **synchronously, before any
  /// await**, and both are keepAlive — so nothing here touches a `Ref` that
  /// could already be disposed (M-012).
  void _scheduleResync(List<Appointment> rows, NotificationService service, bool Function() active) {
    final repository = ref.read(appointmentRepositoryProvider);
    unawaited(() async {
      try {
        final l10n = reminderL10nForDevice();
        final leads = await repository.reminderLeadMinutes();
        await service.resyncFromAppointments(
          accountStillActive: active,
          appointments: rows,
          leadMinutes: leads,
          l10n: l10n,
        );
      } catch (_) {
        // Silent by contract — see the doc above.
      }
    }());
  }

  /// Re-reads the list in place — pull-to-refresh, and after a cancel or a
  /// reschedule so the rails reflect the new truth. Returns whether it worked,
  /// so the caller can say so rather than failing silently.
  ///
  /// Deliberately emits NO `AsyncLoading`: the current list stays on screen
  /// until the new one resolves, so a refresh never blanks the tab to a
  /// skeleton (the `RefreshIndicator` is the progress affordance). A COLD retry
  /// after a failed FIRST load is a different gesture and uses `ref.invalidate`
  /// instead, which re-runs [build] and does show the skeleton.
  ///
  /// On failure the last-good list is KEPT when there is one — blanking a list
  /// the patient can still read, because a background re-read failed, would be
  /// a worse answer than the stale one. The screen states what happened
  /// (UI-SPEC: "Showing the last-loaded list.").
  Future<bool> refresh() async {
    final previous = state.value;
    final service = ref.read(notificationServiceProvider);
    final active = service.accountGuard();
    try {
      final rows = await ref.read(appointmentRepositoryProvider).listMine();
      if (!ref.mounted || !active()) return true;
      state = AsyncData(rows);
      _scheduleResync(rows, service, active);
      return true;
    } catch (error, stack) {
      if (!ref.mounted) return false;
      state = previous == null
          ? AsyncError<List<Appointment>>(error, stack)
          : AsyncData(previous);
      return false;
    }
  }
}

/// Whether [value] should be shown as a FAILED read.
///
/// **Riverpod 3 does not park a failed provider in `AsyncError`.** It parks it
/// in `AsyncLoading(error: …, retrying)` while its automatic backoff retries, so
/// a plain `AsyncValue.when(loading: skeleton, error: …)` renders the SKELETON
/// FOREVER and the error branch never runs. Measured, not assumed: the state
/// printed as an `AsyncLoading` carrying `error: AppointmentException` and the
/// marker `retrying`. Asking `hasError` first is what makes the failure
/// visible, and the background retry keeps running underneath so a recovery
/// still lands on its own.
bool asyncReadFailed(AsyncValue<Object?> value) => value.hasError;

/// One appointment, freshly read through the AUDITED detail RPC.
///
/// Family-keyed by appointment id. Invalidate it after a cancel so the detail
/// re-reads rather than re-rendering a status the server has already moved on
/// from.
@riverpod
Future<Appointment> appointmentDetail(Ref ref, String appointmentId) =>
    ref.watch(appointmentRepositoryProvider).detail(appointmentId);

/// WHO and WHERE for every row currently in the patient's list — **DF-111**.
///
/// ## Why it is a SEPARATE provider rather than fields on [Appointment]
///
/// The labels come from a different read (`api_get_appointment_labels`, `…0122`)
/// with a different failure mode. Folding them into the DTO would make a failed
/// LABEL read blank the whole list, when the honest answer is the list 07-11
/// already ships — time, status, purpose, markers — with no name. So the screens
/// treat a missing or failed label as "render the row without a name", which is
/// the same thing they did before this provider existed.
///
/// It `watch`es the list provider, so it re-reads whenever the list does and can
/// never describe a row the list no longer holds.
@riverpod
Future<Map<String, AppointmentLabel>> patientAppointmentLabels(Ref ref) async {
  final rows = await ref.watch(patientAppointmentsProvider.future);
  if (rows.isEmpty) return const {};
  return ref
      .watch(appointmentRepositoryProvider)
      .labels(rows.map((a) => a.id).toList(growable: false));
}

/// The patient's reminder lead times (D7-23) — surface 9's state.
///
/// autoDispose, like the list: it is read by one settings screen and there is no
/// reason for it to outlive it. The WRITE goes through the keepAlive repository
/// and the notifier only adopts the server's normalised answer, so nothing here
/// is a second source of truth about what the account holds.
/// Deliberately takes NO argument. An `errorMessage` parameter would make this a
/// FAMILY, and every other reader (the detail screen's cancel sweep) would then
/// have to invent the same key to reach the same state — a family whose argument
/// is only ever one value is a footgun, not a feature. The screen renders its own
/// failure copy from [asyncReadFailed], which is where that copy belongs.
@riverpod
class ReminderPreferences extends _$ReminderPreferences {
  @override
  Future<List<int>> build() =>
      ref.watch(appointmentRepositoryProvider).reminderLeadMinutes();

  /// Persists [leads] and re-syncs the device.
  ///
  /// Returns the typed outcome so the screen can distinguish the three cases
  /// UI-SPEC surface 9 gives distinct copy to: saved · refused
  /// (`invalid_lead_minutes`, nothing written) · transport failure. A single
  /// "couldn't save" for all three would be the ambiguity T-07-35 forbids on the
  /// sibling write paths.
  ///
  /// **The state adopts the SERVER's normalised array, not the requested one.**
  /// `api_set_reminder_preferences` deduplicates and sorts before storing, so
  /// echoing the request back would let the chips drift from what the reminder
  /// tick actually fans out over.
  Future<ReminderPreferencesResult> save(
    List<int> leads, {
    required AppLocalizations l10n,
  }) async {
    final repository = ref.read(appointmentRepositoryProvider);
    final service = ref.read(notificationServiceProvider);
    final active = service.accountGuard();
    final previous = state.value;

    // Optimistic: the chips are already showing the new selection, so the state
    // must agree or the screen fights the finger. Reverted below if the server
    // refuses — a refusal means NOTHING was written.
    state = AsyncData(List<int>.unmodifiable(leads));

    final result = await repository.setReminderLeadMinutes(
      leads,
      errorMessage: l10n.reminderPrefsSaveFailed,
    );
    if (!ref.mounted || !active()) return result;

    if (!result.saved) {
      if (previous != null) state = AsyncData(previous);
      return result;
    }
    state = AsyncData(List<int>.unmodifiable(result.leadMinutes));

    // Re-sync against the SAVED leads. The device half is what actually fires,
    // so a preference the phone never acted on is a preference the patient did
    // not really get.
    final rows = await ref.read(patientAppointmentsProvider.future).catchError(
          (Object _) => const <Appointment>[],
        );
    await service.resyncFromAppointments(
      accountStillActive: active,
      appointments: rows,
      leadMinutes: result.leadMinutes,
      l10n: l10n,
    );
    return result;
  }
}

/// Which rung of the D7-39 permission ladder this device is on.
///
/// A provider rather than widget state because it is re-read after every prompt
/// AND after the app returns from system settings — the exact-alarm "prompt" is
/// a settings SCREEN, so the answer changes while this app is in the background
/// and cannot be inferred from the call that opened it.
@riverpod
Future<ReminderPermission> reminderPermission(Ref ref) =>
    ref.watch(notificationServiceProvider).readPermission(
          reminderL10nForDevice(),
        );

/// WHO and WHERE for ONE appointment — the detail screen's half of DF-111.
///
/// Returns null when the server returned no entry for this id, which is a normal
/// outcome (`…0122` omits an id the caller may not see rather than answering with
/// nulls — no existence oracle).
@riverpod
Future<AppointmentLabel?> appointmentLabel(Ref ref, String appointmentId) async {
  final map = await ref
      .watch(appointmentRepositoryProvider)
      .labels(<String>[appointmentId]);
  return map[appointmentId];
}
