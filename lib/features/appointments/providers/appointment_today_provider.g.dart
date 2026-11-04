// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'appointment_today_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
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

@ProviderFor(scheduleContext)
final scheduleContextProvider = ScheduleContextProvider._();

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

final class ScheduleContextProvider
    extends
        $FunctionalProvider<
          AsyncValue<ScheduleContext>,
          ScheduleContext,
          FutureOr<ScheduleContext>
        >
    with $FutureModifier<ScheduleContext>, $FutureProvider<ScheduleContext> {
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
  ScheduleContextProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'scheduleContextProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$scheduleContextHash();

  @$internal
  @override
  $FutureProviderElement<ScheduleContext> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ScheduleContext> create(Ref ref) {
    return scheduleContext(ref);
  }
}

String _$scheduleContextHash() => r'061671cdf0b6e55a2f750d9095660b3363bed89b';

/// The practitioner whose schedule is on screen, when the acting user picked
/// one (the nurse / receptionist path). Null means "use my own".

@ProviderFor(ScheduleSubject)
final scheduleSubjectProvider = ScheduleSubjectProvider._();

/// The practitioner whose schedule is on screen, when the acting user picked
/// one (the nurse / receptionist path). Null means "use my own".
final class ScheduleSubjectProvider
    extends $NotifierProvider<ScheduleSubject, String?> {
  /// The practitioner whose schedule is on screen, when the acting user picked
  /// one (the nurse / receptionist path). Null means "use my own".
  ScheduleSubjectProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'scheduleSubjectProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$scheduleSubjectHash();

  @$internal
  @override
  ScheduleSubject create() => ScheduleSubject();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$scheduleSubjectHash() => r'277ca6b22de8cbbe1929329c41c0ee282211a52c';

/// The practitioner whose schedule is on screen, when the acting user picked
/// one (the nurse / receptionist path). Null means "use my own".

abstract class _$ScheduleSubject extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}

/// The `(practitioner, facility)` pair every provider read needs, or **null**
/// when it cannot be resolved — which is a real state, not a failure: a nurse
/// who has not picked a doctor yet, or a user with no facility membership.

@ProviderFor(scheduleTarget)
final scheduleTargetProvider = ScheduleTargetProvider._();

/// The `(practitioner, facility)` pair every provider read needs, or **null**
/// when it cannot be resolved — which is a real state, not a failure: a nurse
/// who has not picked a doctor yet, or a user with no facility membership.

final class ScheduleTargetProvider
    extends
        $FunctionalProvider<
          AsyncValue<ScheduleTarget?>,
          ScheduleTarget?,
          FutureOr<ScheduleTarget?>
        >
    with $FutureModifier<ScheduleTarget?>, $FutureProvider<ScheduleTarget?> {
  /// The `(practitioner, facility)` pair every provider read needs, or **null**
  /// when it cannot be resolved — which is a real state, not a failure: a nurse
  /// who has not picked a doctor yet, or a user with no facility membership.
  ScheduleTargetProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'scheduleTargetProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$scheduleTargetHash();

  @$internal
  @override
  $FutureProviderElement<ScheduleTarget?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ScheduleTarget?> create(Ref ref) {
    return scheduleTarget(ref);
  }
}

String _$scheduleTargetHash() => r'f307e409420855a48d046836be45da7e3d44f58e';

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

@ProviderFor(AppointmentToday)
final appointmentTodayProvider = AppointmentTodayProvider._();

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
final class AppointmentTodayProvider
    extends $AsyncNotifierProvider<AppointmentToday, ProviderScheduleDay?> {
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
  AppointmentTodayProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appointmentTodayProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appointmentTodayHash();

  @$internal
  @override
  AppointmentToday create() => AppointmentToday();
}

String _$appointmentTodayHash() => r'9bb9984c5798a32b51105186304da6e8cb935939';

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

abstract class _$AppointmentToday extends $AsyncNotifier<ProviderScheduleDay?> {
  FutureOr<ProviderScheduleDay?> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref =
        this.ref
            as $Ref<AsyncValue<ProviderScheduleDay?>, ProviderScheduleDay?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                AsyncValue<ProviderScheduleDay?>,
                ProviderScheduleDay?
              >,
              AsyncValue<ProviderScheduleDay?>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
