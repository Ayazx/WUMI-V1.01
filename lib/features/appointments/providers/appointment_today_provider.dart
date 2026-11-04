import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';
import '../../auth/providers/auth_state_provider.dart';
import '../data/appointment_repository.dart';
import '../data/availability_repository.dart';
import '../domain/appointment_time_format.dart';
import '../domain/free_slot.dart';
import '../domain/provider_schedule.dart';

part 'appointment_today_provider.g.dart';

/// WHOSE schedule the provider surfaces show, resolved once.
///
/// A **doctor** has a `public.practitioners` row of their own, so the answer is
/// "mine". A **nurse / receptionist** does not (`…0066` mints a practitioner row
/// only for a provider who issues a badge, and the dev nurse has none) — but
/// D7-07 gives them `appointment.write` at their facility, so
/// `authz.provider_sees_appointment` admits them to ANY practitioner's schedule
/// there. For them the subject is a CHOICE, which is why [ScheduleSubject]
/// exists and why the screen renders a picker instead of an empty tab.
class ScheduleContext {
  const ScheduleContext({
    this.selfPractitionerId,
    this.organizationId,
    this.facilityName,
  });

  /// The signed-in user's OWN practitioner row, when they have one.
  final String? selfPractitionerId;

  /// The acting facility.
  final String? organizationId;

  final String? facilityName;

  bool get hasFacility => organizationId != null;
}

/// The acting user's schedule context.
///
/// Three small RLS-scoped reads of their OWN rows — no audited RPC, because
/// none of this is clinical data:
///  * `public.practitioners` — the `user_id = auth.uid()` branch of
///    `p_practitioners_select` (`…0047:101`);
///  * `public.facility_memberships` — the `auth.uid() = user_id` branch of
///    `facility_memberships_select` (`…0010:82`);
///  * `public.facilities` — admitted for any member (`…0010:64`).
///
/// The acting-facility rule is **`api_get_clinician_worklist`'s own**, mirrored
/// rather than re-invented (`…0064:102-106`: `ORDER BY facility_id NULLS LAST
/// LIMIT 1`). A second, drifting definition of "which clinic am I at" is
/// exactly the duplication ENGINEERING.md §2 principle 8 forbids; the worklist's
/// D4-04 answer is the one the whole clinician side already uses.
///
/// It watches [authStateProvider] so a sign-out / account swap re-resolves it
/// instead of serving the previous account's facility.
@Riverpod(keepAlive: true)
Future<ScheduleContext> scheduleContext(Ref ref) async {
  final supabase = ref.watch(supabaseClientProvider);
  // Depend on the auth state, not just on the client: the client instance is
  // the same object across a sign-out, so without this the context would be
  // cached across accounts.
  final user = await ref.watch(authStateProvider.future);
  final uid = user?.id ?? supabase.auth.currentUser?.id;
  if (uid == null) return const ScheduleContext();

  final practitioners = await supabase
      .from('practitioners')
      .select('id')
      .eq('user_id', uid)
      .limit(1);
  final selfPractitionerId =
      practitioners.isEmpty ? null : practitioners.first['id'] as String?;

  final memberships = await supabase
      .from('facility_memberships')
      .select('facility_id')
      .eq('user_id', uid)
      // NULL facility_id is a GLOBAL membership (`…0004`), which is not a place
      // a schedule can be read at — excluded here exactly as the server's
      // NULLS LAST + LIMIT 1 excludes it whenever a real facility exists.
      .not('facility_id', 'is', null)
      .order('facility_id', ascending: true)
      .limit(1);
  final organizationId =
      memberships.isEmpty ? null : memberships.first['facility_id'] as String?;

  String? facilityName;
  if (organizationId != null) {
    final facilities = await supabase
        .from('facilities')
        .select('name')
        .eq('id', organizationId)
        .limit(1);
    facilityName =
        facilities.isEmpty ? null : facilities.first['name'] as String?;
  }

  return ScheduleContext(
    selfPractitionerId: selfPractitionerId,
    organizationId: organizationId,
    facilityName: facilityName,
  );
}

/// The practitioner whose schedule is on screen, when the acting user picked
/// one (the nurse / receptionist path). Null means "use my own".
@Riverpod(keepAlive: true)
class ScheduleSubject extends _$ScheduleSubject {
  @override
  String? build() => null;

  void select(String? practitionerId) => state = practitionerId;
}

/// The `(practitioner, facility)` pair every provider read needs, or **null**
/// when it cannot be resolved — which is a real state, not a failure: a nurse
/// who has not picked a doctor yet, or a user with no facility membership.
@Riverpod(keepAlive: true)
Future<ScheduleTarget?> scheduleTarget(Ref ref) async {
  final context = await ref.watch(scheduleContextProvider.future);
  final chosen = ref.watch(scheduleSubjectProvider);
  final practitionerId = chosen ?? context.selfPractitionerId;
  final organizationId = context.organizationId;
  if (practitionerId == null || organizationId == null) return null;
  return ScheduleTarget(
    practitionerId: practitionerId,
    organizationId: organizationId,
    facilityName: context.facilityName,
  );
}

/// Loads ONE facility-local day: the AUDITED schedule read plus the ADVISORY
/// free/busy grid for the same day.
///
/// [dayKey] null means TODAY — and "today" is deliberately not computed here.
/// Both range arguments are omitted so `…0116` resolves the boundary through
/// `authz.facility_day_start` (D7-27). The device's midnight is a different
/// question, and answering it with `date_trunc('day', now())` is the exact
/// `…0072` defect this project already shipped once.
///
/// A failed SLOT read degrades to `slotsLoaded: false` rather than propagating:
/// the free windows are an advisory overlay, and losing them must not blank the
/// appointments the provider can still act on. A failed SCHEDULE read does
/// propagate — there is nothing honest to render without it.
///
/// A free function rather than a method so the TODAY notifier and the static
/// day/week providers share ONE definition of "load a day" — the same reason
/// the counting rules live on [ProviderScheduleDay] rather than in two screens.
Future<ProviderScheduleDay> loadScheduleDay({
  required AppointmentRepository appointments,
  required AvailabilityRepository availability,
  required ScheduleTarget target,
  DateTime? dayKey,
  String? zoneHint,
  String? errorMessage,
}) async {
  final range = await appointments.providerSchedule(
    practitionerId: target.practitionerId,
    organizationId: target.organizationId,
    from: dayKey == null
        ? null
        : AppointmentTimeFormat.dayStartInstant(dayKey, zoneHint),
    to: dayKey == null
        ? null
        : AppointmentTimeFormat.dayStartInstant(
            AppointmentTimeFormat.shiftDay(dayKey, 1),
            zoneHint,
          ),
    errorMessage: errorMessage,
  );

  // The zone comes from the PAYLOAD, never from a client guess — it is the only
  // shipped disclosure of `facilities.timezone`.
  final day = dayKey ?? AppointmentTimeFormat.dayKey(range.from, range.timezone);

  var slots = const <FreeSlot>[];
  var slotsLoaded = true;
  try {
    slots = await availability.slotsForDay(
      practitionerId: target.practitionerId,
      organizationId: target.organizationId,
      date: day,
      errorMessage: errorMessage,
    );
  } catch (_) {
    slotsLoaded = false;
  }

  return ProviderScheduleDay(
    day: day,
    timezone: range.timezone,
    appointments: range.appointments,
    slots: slots,
    slotsLoaded: slotsLoaded,
    fetchedAt: DateTime.now().toUtc(),
  );
}

/// The REALTIME today-view (D7-33) — a wholesale clone of the **FIXED**
/// pharmacy inbox notifier (`lib/features/pharmacist/providers/
/// pharmacy_inbox_provider.dart`), carrying all five corrections that shipped
/// with the DF-91 fix.
///
/// ## Why it is keepAlive and channel-owning
///
/// The long-lived socket must never be owned by an autoDispose provider that
/// can be torn down mid-stream (DF-56/DF-63). The channel is created here and
/// removed deterministically in [Ref.onDispose], which fires on every
/// `invalidateSelf` rebuild as well as on container dispose.
///
/// ## The five corrections, and why each one is load-bearing
///
///  1. **Per-cycle generation token, never a sticky boolean** — [_generation] is
///     bumped inside `onDispose` and this cycle's value is captured AFTER that
///     registration, so any later dispose makes it stale. Every callback
///     early-returns on `gen != _generation`.
///
///     ⚠ **M-047 / DF-91.** Riverpod REUSES the notifier instance across
///     rebuilds, so a ONE-WAY boolean dispose flag — set true in `onDispose`
///     and never reset — muted every callback of every LATER cycle: one
///     sign-out/sign-in, or any auth-listener invalidate, and the fresh
///     channel's `subscribed` and event callbacks were swallowed forever. No
///     live push, no polling, a view that staled with NO visible failure. It
///     shipped twice (the Phase-5 lab inbox and the Phase-6 pharmacy inbox
///     cloned from it) and cost a full debugging session to find.
///     `test/features/appointments/appointment_today_provider_test.dart` is
///     what proves this clone carried the fix — it fails against that shape.
///
///     The flag's usual NAME is deliberately not written anywhere in this file:
///     this plan's acceptance gate greps THIS file for it, and spelling it here
///     — inside the sentence explaining why it is forbidden — would make the
///     gate match its own documentation and report a false RED. That is ledger
///     **M-025**'s inverse limb, and it has now fired five times in this phase
///     alone; the needle is described, never spelled.
///  2. **A 60-second always-on heartbeat**, started on BOTH the success and the
///     failure path of the initial load. The 12s poll only engages when the SDK
///     *reports* a channelError; DF-91 showed a channel can die without any
///     status callback ever surfacing.
///  3. **Subscribe even when the initial read throws**, so a transient first
///     failure does not leave the day permanently socket-less.
///  4. **Auth-gated subscribe + uid-diff re-mount** — a channel that joins as
///     `anon` silently delivers 0 rows; a token refresh (same uid) is NOT a
///     re-subscribe.
///  5. **Realtime is a signal, not a source** — `subscribed` triggers a
///     reconcile against the authoritative RPC; `channelError`/`timedOut` flips
///     to [AppointmentTodayConnection.reconnecting] and starts the 12s poll.
///
/// ## Scope: TODAY ONLY (D7-33)
///
/// Only this provider subscribes. Every other day is served by
/// `providerScheduleDayProvider`, statically, with no live affordance at all —
/// a static day that looks live is worse than one that admits it.
///
/// What makes realtime deliver anything is the THIRD branch of
/// `p_appointments_select` (`…0116`): Postgres evaluates the table's RLS **per
/// subscriber**, so without that branch the channel joins and silently receives
/// nothing (RESEARCH Pitfall 5).
///
/// **No write method lives here.** Arrive / no-show are fired from transient
/// rows and sheets and route through the keepAlive [appointmentRepositoryProvider]
/// directly (M-012); this notifier only reconciles.
@Riverpod(keepAlive: true)
class AppointmentToday extends _$AppointmentToday {
  RealtimeChannel? _channel;
  Timer? _pollTimer;
  Timer? _heartbeatTimer;

  /// Whether the list is idle at the top — drives live-apply vs buffer behind
  /// the "N schedule changes" pill (never jump the list under a reading eye).
  bool _idleAtTop = true;

  /// The uid the current channel is bound to — the teardown/re-mount diff key.
  String? _boundUid;

  /// This cycle's target, captured so the timer-driven reconciles do not have
  /// to re-await the resolver.
  ScheduleTarget? _target;

  /// The build-cycle token. See correction 1 in the class doc — this MUST be a
  /// per-cycle counter, never a one-way boolean.
  int _generation = 0;

  @override
  Future<ProviderScheduleDay?> build() async {
    final supabase = ref.watch(supabaseClientProvider);
    _boundUid = supabase.auth.currentUser?.id;

    // Watched SYNCHRONOUSLY (the future is taken here, awaited below) so the
    // dependency is registered before the first suspension point.
    final targetFuture = ref.watch(scheduleTargetProvider.future);

    ref.listen(authStateProvider, (previous, next) {
      final nextUid = next.value?.id;
      if (nextUid != _boundUid) {
        ref.invalidateSelf();
      }
    });

    // Deterministic teardown — never leak the socket. Bumping [_generation] is
    // what retires this cycle's callbacks.
    ref.onDispose(() {
      _generation++;
      _stopPolling();
      _stopHeartbeat();
      final channel = _channel;
      _channel = null;
      if (channel != null) supabase.removeChannel(channel);
    });

    // This build cycle's token — captured AFTER the onDispose registration so
    // any later dispose bump makes it stale.
    final gen = _generation;

    final session = supabase.auth.currentSession;
    if (session == null) {
      _target = null;
      return null;
    }

    final target = await targetFuture;
    _target = target;
    // No practitioner/facility resolved yet (a nurse who has not picked a
    // doctor). Nothing to read and nothing to subscribe to — an honest null,
    // which the screen renders as the picker rather than as an error.
    if (target == null) return null;

    try {
      final day = await _load(target);
      _subscribe(supabase, gen);
      _startHeartbeat();
      return day;
    } catch (_) {
      _subscribe(supabase, gen);
      _startHeartbeat();
      rethrow;
    }
  }

  Future<ProviderScheduleDay> _load(ScheduleTarget target) => loadScheduleDay(
        appointments: ref.read(appointmentRepositoryProvider),
        availability: ref.read(availabilityRepositoryProvider),
        target: target,
      );

  void _subscribe(SupabaseClient supabase, int gen) {
    _channel = supabase
        .channel('appointments-today')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'appointments',
          // NO client filter — the provider branch of `p_appointments_select`
          // IS the whole boundary, evaluated per subscriber. A client filter
          // would narrow what we RECEIVE without changing what we may SEE, and
          // the reconcile is what decides the rendered truth anyway.
          callback: (payload) => _onChange(payload, gen),
        )
        .subscribe((status, error) {
          if (gen != _generation) return; // a retired cycle's socket status
          if (status == RealtimeSubscribeStatus.subscribed) {
            _stopPolling();
            _reconcile();
          } else if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) {
            _setConnection(AppointmentTodayConnection.reconnecting);
            _startPolling();
          }
        });
  }

  void _onChange(PostgresChangePayload payload, int gen) {
    if (gen != _generation) return; // a retired cycle's late realtime event
    applyRealtimeSignal();
  }

  /// The buffer-vs-live-apply decision, split out so it is unit-testable
  /// without constructing a realtime payload.
  ///
  /// Idle at the top → reconcile from the authoritative RPC immediately.
  /// Scrolled → buffer behind the "N schedule changes" pill, because moving a
  /// row under a finger that is about to tap "Mark arrived" is how the wrong
  /// patient gets arrived.
  ///
  /// Every event is treated the same way: an INSERT, an UPDATE and a DELETE all
  /// mean "the day changed" and the day is re-read. Realtime is the signal; the
  /// RPC is the source.
  @visibleForTesting
  void applyRealtimeSignal() {
    final current = state.value;
    if (!_idleAtTop && current != null) {
      state = AsyncData(
        current.copyWith(changeCount: current.changeCount + 1),
      );
    } else {
      _reconcile();
    }
  }

  /// The screen reports its scroll position.
  void setIdleAtTop(bool atTop) => _idleAtTop = atTop;

  /// "N schedule changes" pill tap — apply the buffer by refetching.
  Future<void> flushChanges() => _reconcile();

  /// Pull-to-refresh / Retry.
  Future<void> refresh() => _reconcile();

  Future<void> _reconcile() async {
    final gen = _generation; // stale if a dispose/rebuild lands during the await
    final target = _target;
    if (target == null) return;
    try {
      final day = await _load(target);
      if (gen != _generation) return; // retired during the await
      state = AsyncData(day);
    } catch (error, stack) {
      if (gen != _generation) return;
      final current = state.value;
      if (current != null) {
        // Keep the last-good day on a transient refetch failure (UI-SPEC P2 —
        // "Showing the last-loaded day"), flagged reconnecting. `fetchedAt` is
        // deliberately NOT touched, so the honest "Last updated …" line keeps
        // telling the truth about how old this data really is.
        state = AsyncData(
          current.copyWith(connection: AppointmentTodayConnection.reconnecting),
        );
      } else {
        state = AsyncError(error, stack);
      }
    }
  }

  void _setConnection(AppointmentTodayConnection connection) {
    // Reached only from gen-gated callbacks, so the cycle is live.
    final current = state.value;
    if (current != null) {
      state = AsyncData(current.copyWith(connection: connection));
    }
  }

  void _startPolling() {
    _pollTimer ??=
        Timer.periodic(const Duration(seconds: 12), (_) => _reconcile());
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// DF-91 belt-and-braces: a LOW-frequency reconcile running for the whole
  /// life of a build cycle, independent of channel status. Silent by contract —
  /// it must never flash a spinner, a toast or a "refreshed" affordance.
  static const Duration heartbeatInterval = Duration(seconds: 60);

  void _startHeartbeat() {
    _heartbeatTimer ??=
        Timer.periodic(heartbeatInterval, (_) => _reconcile());
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  /// Whether the heartbeat is armed — read by the DF-91 regression, which
  /// asserts it is armed on the FAILURE path too (correction 2).
  @visibleForTesting
  bool get heartbeatArmed => _heartbeatTimer != null;

  /// Whether the 12s channelError poll is running.
  @visibleForTesting
  bool get pollingArmed => _pollTimer != null;
}
