import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
// Hide gotrue's AuthState (an auth-event class) — this file extends the app's
// own AuthState notifier, so the name must resolve to it.
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;
import 'package:wumi_health/core/auth/supabase_provider.dart';
import 'package:wumi_health/features/appointments/data/appointment_repository.dart';
import 'package:wumi_health/features/appointments/data/availability_repository.dart';
import 'package:wumi_health/features/appointments/domain/appointment.dart';
import 'package:wumi_health/features/appointments/domain/appointment_status.dart';
import 'package:wumi_health/features/appointments/domain/appointment_time_format.dart';
import 'package:wumi_health/features/appointments/domain/free_slot.dart';
import 'package:wumi_health/features/appointments/domain/provider_schedule.dart';
import 'package:wumi_health/features/appointments/providers/appointment_today_provider.dart';
import 'package:wumi_health/features/auth/domain/app_user.dart';
import 'package:wumi_health/features/auth/providers/auth_state_provider.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Plan 07-13 — THE DF-91 / M-047 POST-REBUILD-CALLBACK REGRESSION, plus the
// widget-free rules of ProviderScheduleDay and the facility-zone day boundary.
// ═══════════════════════════════════════════════════════════════════════════
//
// ── THE BUG THIS FILE EXISTS TO PREVENT (it already shipped TWICE) ─────────
// Ledger M-047 (2026-07-22): in a Riverpod keepAlive notifier, a STICKY BOOLEAN
// dispose guard (`_disposed = true` set in onDispose and never reset) mutes
// EVERY callback of every LATER build cycle, because Riverpod REUSES the
// notifier instance across rebuilds. One sign-out/sign-in — or any auth-listener
// `invalidateSelf` — and the fresh channel's `subscribed` and event callbacks
// were silently swallowed forever: no live push, no channelError polling, a view
// that staled with NO visible failure. It shipped in the Phase-5 lab inbox and
// again in the Phase-6 pharmacy inbox cloned from it.
//
// The fix is a PER-CYCLE GENERATION TOKEN. Group 3 below asserts BOTH
// directions, because either one alone is satisfiable by a wrong
// implementation:
//   • a rebuilt cycle's callbacks ARE honoured  — FAILS against a sticky bool;
//   • a RETIRED cycle's callbacks are IGNORED   — FAILS against no guard at all.
//   • the 60s heartbeat is armed on the FAILURE path too, not only on success.
//
// ── WHAT IS DELIBERATELY *NOT* ASSERTED HERE (M-029) ──────────────────────
// Live-push TIMING. `flutter_test`'s pump clock is not real socket I/O. The
// boundary is asserted SERVER-SIDE in `supabase/tests/appointment_booking_test.sql`
// (07-08 rows 7-9, 38-43), and the live push is a MANUAL-ONLY on-device leg in
// the phase-close checklist — DF-91 proved that manual leg is the only path that
// catches the mute.
// ═══════════════════════════════════════════════════════════════════════════

class _MockAppointments extends Mock implements AppointmentRepository {}

class _MockAvailability extends Mock implements AvailabilityRepository {}

class _FakeSession extends Fake implements Session {}

class _FakeUser extends Fake implements User {
  _FakeUser(this._id);
  final String _id;
  @override
  String get id => _id;
}

class _FakeAppUser extends Fake implements AppUser {
  _FakeAppUser(this._id);
  final String _id;
  @override
  String get id => _id;
}

class _FakeGoTrue extends Fake implements GoTrueClient {
  Session? session;
  User? user;
  @override
  Session? get currentSession => session;
  @override
  User? get currentUser => user;
}

class _FakeChannel extends Fake implements RealtimeChannel {
  void Function(PostgresChangePayload)? changeCallback;
  void Function(RealtimeSubscribeStatus, Object?)? statusCallback;

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    required void Function(PostgresChangePayload payload) callback,
  }) {
    changeCallback = callback;
    return this;
  }

  @override
  RealtimeChannel subscribe([
    void Function(RealtimeSubscribeStatus status, Object? error)? callback,
    Duration? timeout,
  ]) {
    statusCallback = callback;
    return this;
  }
}

class _FakeSupabase extends Fake implements SupabaseClient {
  _FakeSupabase(this.goTrue, this._channel);
  final _FakeGoTrue goTrue;
  final _FakeChannel _channel;
  final List<RealtimeChannel> removed = <RealtimeChannel>[];
  int channelCalls = 0;

  @override
  GoTrueClient get auth => goTrue;

  @override
  RealtimeChannel channel(
    String name, {
    RealtimeChannelConfig opts = const RealtimeChannelConfig(),
  }) {
    channelCalls++;
    return _channel;
  }

  @override
  Future<String> removeChannel(RealtimeChannel channel) async {
    removed.add(channel);
    return 'ok';
  }
}

/// A controllable [authStateProvider] stub so the sign-out teardown can be
/// simulated.
class _StubAuthState extends AuthState {
  _StubAuthState(this._initial);
  final AppUser? _initial;
  @override
  Future<AppUser?> build() async => _initial;
  void emit(AppUser? user) => state = AsyncData(user);
}

PostgresChangePayload _payload(PostgresChangeEvent type) =>
    PostgresChangePayload(
      schema: 'public',
      table: 'appointments',
      commitTimestamp: DateTime.utc(2026, 1, 1),
      eventType: type,
      newRecord: const {},
      oldRecord: const {},
      errors: null,
    );

const String kZone = 'Asia/Karachi';
const String kPractitioner = 'prac-1';
const String kOrg = 'org-1';

/// The facility-local day these fixtures live on.
final DateTime kDay = DateTime.utc(2026, 7, 27);

/// An INSTANT at [hour]:[minute] KARACHI wall time on [kDay].
///
/// Built through the tz database, never by adding a hard-coded "+5" to a UTC
/// instant: Pakistan is UTC+5 today but observed DST in 2002 and 2008-09, so an
/// offset is not a zone (Time contract § 3 rule 2).
DateTime _at(int hour, int minute) => AppointmentTimeFormat.dayStartInstant(
      kDay,
      kZone,
    ).add(Duration(hours: hour, minutes: minute));

Appointment _appointment({
  required String id,
  required AppointmentStatus status,
  required int hour,
  int minute = 0,
  int minutes = 30,
  bool overbook = false,
}) =>
    Appointment(
      id: id,
      patientId: 'pat-$id',
      organizationId: kOrg,
      practitionerId: kPractitioner,
      status: status,
      startTime: _at(hour, minute),
      endTime: _at(hour, minute).add(Duration(minutes: minutes)),
      timezone: kZone,
      isOverbook: overbook,
    );

FreeSlot _slot(int hour, int minute, {bool taken = false, String? source}) =>
    FreeSlot(
      start: _at(hour, minute),
      end: _at(hour, minute).add(const Duration(minutes: 30)),
      timezone: kZone,
      slotMinutes: 30,
      taken: taken,
      source: source ?? 'template',
    );

ProviderScheduleDay _day({
  List<Appointment> appointments = const [],
  List<FreeSlot> slots = const [],
  bool slotsLoaded = true,
  DateTime? fetchedAt,
}) =>
    ProviderScheduleDay(
      day: kDay,
      timezone: kZone,
      appointments: appointments,
      slots: slots,
      slotsLoaded: slotsLoaded,
      fetchedAt: fetchedAt ?? DateTime.utc(2026, 7, 27, 4),
    );

void main() {
  setUpAll(() {
    AppointmentTimeFormat.ensureInitialized();
    registerFallbackValue(DateTime.utc(2026, 1, 1));
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 1 · The facility-zone day boundary — the `…0072` footgun, client side.
  // ═════════════════════════════════════════════════════════════════════════
  group('AppointmentTimeFormat.dayStartInstant / shiftDay', () {
    test(
        'a day BEGINS at a different instant in two zones nine hours apart, so '
        'no machine can satisfy both by accident', () {
      // Karachi is UTC+5 → 27 Jul 00:00 PKT is 26 Jul 19:00 UTC.
      expect(
        AppointmentTimeFormat.dayStartInstant(DateTime.utc(2026, 7, 27), kZone),
        DateTime.utc(2026, 7, 26, 19),
      );
      // New York is EDT (UTC-4) in July → 27 Jul 00:00 EDT is 27 Jul 04:00 UTC.
      expect(
        AppointmentTimeFormat.dayStartInstant(
          DateTime.utc(2026, 7, 27),
          'America/New_York',
        ),
        DateTime.utc(2026, 7, 27, 4),
      );
    });

    test('the day start round-trips back to the same day key', () {
      final start =
          AppointmentTimeFormat.dayStartInstant(DateTime.utc(2026, 7, 27), kZone);
      expect(AppointmentTimeFormat.dayKey(start, kZone), DateTime.utc(2026, 7, 27));
    });

    test('shiftDay is CALENDAR arithmetic — it crosses a month boundary', () {
      expect(
        AppointmentTimeFormat.shiftDay(DateTime.utc(2026, 7, 31), 1),
        DateTime.utc(2026, 8, 1),
      );
      expect(
        AppointmentTimeFormat.shiftDay(DateTime.utc(2026, 1, 1), -1),
        DateTime.utc(2025, 12, 31),
      );
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 2 · ProviderScheduleDay — the widget-free rules.
  // ═════════════════════════════════════════════════════════════════════════
  group('ProviderScheduleDay — timeline, free windows, counts, empties', () {
    test('cancelled rows leave the timeline; noshow rows stay on it', () {
      final day = _day(appointments: [
        _appointment(id: 'a', status: AppointmentStatus.booked, hour: 9),
        _appointment(id: 'b', status: AppointmentStatus.cancelled, hour: 10),
        _appointment(id: 'c', status: AppointmentStatus.noshow, hour: 11),
      ]);
      expect(day.timelineAppointments.map((a) => a.id), ['a', 'c']);
    });

    test('contiguous free slots collapse to ONE run; a gap starts a new one',
        () {
      final day = _day(slots: [
        _slot(9, 0),
        _slot(9, 30),
        _slot(10, 0),
        // 10:30 missing → the run must break here.
        _slot(11, 0),
      ]);
      final windows = day.freeWindows;
      expect(windows.length, 2);
      expect(windows.first.start, _at(9, 0));
      expect(windows.first.end, _at(10, 30));
      expect(windows.first.slotCount, 3);
      expect(windows.last.slotCount, 1);
      expect(day.freeSlotCount, 4);
    });

    test(
        'a free slot overlapping a TIMELINE row is not free — the overbook case '
        'the server-side anti-join deliberately ignores', () {
      // `…0115`'s `taken` anti-join carries `AND NOT a.is_overbook`, so an
      // overbooked 12:00 comes back FREE. Without the client-side filter the
      // same slot would render as a row AND as a free window: two
      // contradictory statements about one slot on one screen.
      final day = _day(
        appointments: [
          _appointment(
            id: 'over',
            status: AppointmentStatus.booked,
            hour: 12,
            overbook: true,
          ),
        ],
        slots: [_slot(11, 30), _slot(12, 0)],
      );
      expect(day.freeWindows.length, 1);
      expect(day.freeWindows.single.start, _at(11, 30));
      expect(day.freeSlotCount, 1);
    });

    test('a slot the SERVER marked taken never counts as free', () {
      final day = _day(slots: [_slot(9, 0, taken: true), _slot(9, 30)]);
      expect(day.freeSlotCount, 1);
    });

    test('counts: booked / arrived, and the arrived strip', () {
      final day = _day(appointments: [
        _appointment(id: 'a', status: AppointmentStatus.booked, hour: 9),
        _appointment(id: 'b', status: AppointmentStatus.booked, hour: 10),
        _appointment(id: 'c', status: AppointmentStatus.arrived, hour: 11),
        _appointment(id: 'd', status: AppointmentStatus.fulfilled, hour: 8),
      ]);
      expect(day.bookedCount, 2);
      expect(day.arrivedCount, 1);
      expect(day.arrivedWaiting.single.id, 'c');
    });

    test('entries interleave rows and free runs by start instant', () {
      final day = _day(
        appointments: [
          _appointment(id: 'a', status: AppointmentStatus.booked, hour: 10),
        ],
        slots: [_slot(9, 0), _slot(9, 30), _slot(10, 30)],
      );
      final entries = day.entries;
      expect(entries.length, 3);
      expect(entries[0], isA<ScheduleFreeEntry>());
      expect(entries[1], isA<ScheduleAppointmentEntry>());
      expect(entries[2], isA<ScheduleFreeEntry>());
    });

    test('the FOUR distinct empties are distinguishable (M-007)', () {
      // 1 — hours published, nobody booked.
      expect(_day(slots: [_slot(9, 0)]).emptyState(),
          ScheduleDayEmpty.noAppointments);
      // 2 — no hours published at all, and nothing closed the day.
      expect(_day().emptyState(), ScheduleDayEmpty.noHours);
      // 3 — an override CLOSED this date. Same payload as case 2 — a closed day
      //     resolves to zero windows exactly like a weekend — so the ONLY thing
      //     that separates them is the flag fed from the availability-editor
      //     read. That is precisely why it is a parameter and not derived here.
      expect(
        _day().emptyState(closedByOverride: true),
        ScheduleDayEmpty.closedByOverride,
      );
      // 4 — no hours published YET rows exist (a day closed after bookings).
      final closedWithRows = _day(appointments: [
        _appointment(id: 'a', status: AppointmentStatus.booked, hour: 9),
      ]);
      expect(closedWithRows.emptyState(), isNull);
      expect(closedWithRows.hasRowsOutsidePublishedHours, isTrue);
      // …and it stays null even when the day IS known closed: rows outrank
      // every empty, so the notice renders rather than the closed empty.
      expect(closedWithRows.emptyState(closedByOverride: true), isNull);
    });

    test('a CLOSED day and a CHANGED day are different questions', () {
      // hasOverride asks "did a window I received come from an override" — a
      // CHANGED day, which still has windows. A CLOSED day has ZERO windows, so
      // it reports hasOverride == false by construction. Wiring the "Hours
      // changed" chip to closure would put it on days whose hours were removed
      // rather than changed.
      final closed = _day();
      expect(closed.hasOverride, isFalse);
      expect(closed.emptyState(closedByOverride: true),
          ScheduleDayEmpty.closedByOverride);
    });

    test('a FAILED free-times read is not an empty day', () {
      final day = _day(slotsLoaded: false);
      // No confident "no hours" claim, no confident "0 free" claim.
      expect(day.emptyState(), isNull);
      expect(day.freeWindows, isEmpty);
      expect(day.hasRowsOutsidePublishedHours, isFalse);
      // An unknown grid cannot support ANY empty claim — including a confident
      // closure claim. The !slotsLoaded guard must stay ahead of the closure
      // branch, or a read failure starts rendering as "closed".
      expect(day.emptyState(closedByOverride: true), isNull);
    });

    test('hasOverride is TRUE only when a window came from an override', () {
      expect(_day(slots: [_slot(9, 0)]).hasOverride, isFalse);
      expect(
        _day(slots: [_slot(9, 0), _slot(9, 30, source: 'override')]).hasOverride,
        isTrue,
      );
    });

    test('isStale flips only past 2x the heartbeat', () {
      final day = _day(fetchedAt: DateTime.utc(2026, 7, 27, 4));
      expect(day.isStale(DateTime.utc(2026, 7, 27, 4, 1)), isFalse);
      expect(day.isStale(DateTime.utc(2026, 7, 27, 4, 3)), isTrue);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 3 · The realtime lifecycle — THE DF-91 / M-047 REGRESSION.
  // ═════════════════════════════════════════════════════════════════════════
  group('AppointmentTodayNotifier — realtime lifecycle', () {
    late _MockAppointments appointments;
    late _MockAvailability availability;
    late _FakeGoTrue goTrue;
    late _FakeChannel channel;
    late _FakeSupabase supabase;

    void stubSchedule() {
      when(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          )).thenAnswer(
        (_) async => ProviderScheduleRange(
          timezone: kZone,
          from: AppointmentTimeFormat.dayStartInstant(kDay, kZone),
          to: AppointmentTimeFormat.dayStartInstant(
            AppointmentTimeFormat.shiftDay(kDay, 1),
            kZone,
          ),
          appointments: [
            _appointment(id: 'a', status: AppointmentStatus.booked, hour: 9),
            _appointment(id: 'b', status: AppointmentStatus.arrived, hour: 10),
          ],
        ),
      );
    }

    setUp(() {
      appointments = _MockAppointments();
      availability = _MockAvailability();
      goTrue = _FakeGoTrue()
        ..session = _FakeSession()
        ..user = _FakeUser('u1');
      channel = _FakeChannel();
      supabase = _FakeSupabase(goTrue, channel);
      stubSchedule();
      when(() => availability.slotsForDay(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            date: any(named: 'date'),
            errorMessage: any(named: 'errorMessage'),
          )).thenAnswer((_) async => [_slot(11, 0), _slot(11, 30)]);
    });

    ProviderContainer makeContainer({
      AppUser? user,
      ScheduleTarget? target = const ScheduleTarget(
        practitionerId: kPractitioner,
        organizationId: kOrg,
        facilityName: 'Wumi Dev Clinic',
      ),
    }) {
      final c = ProviderContainer(overrides: [
        supabaseClientProvider.overrideWithValue(supabase),
        appointmentRepositoryProvider.overrideWithValue(appointments),
        availabilityRepositoryProvider.overrideWithValue(availability),
        authStateProvider.overrideWith(() => _StubAuthState(user)),
        scheduleTargetProvider.overrideWith((ref) async => target),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('build() loads the day via both reads, then mounts the channel',
        () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      final day = await c.read(appointmentTodayProvider.future);

      expect(day, isNotNull);
      expect(day!.bookedCount, 1);
      expect(day.arrivedCount, 1);
      expect(day.freeSlotCount, 2);
      expect(day.timezone, kZone);
      expect(supabase.channelCalls, 1);
      expect(channel.changeCallback, isNotNull);
      expect(channel.statusCallback, isNotNull);
    });

    test('signed out → no day, no socket', () async {
      goTrue
        ..session = null
        ..user = null;
      final c = makeContainer();
      expect(await c.read(appointmentTodayProvider.future), isNull);
      expect(supabase.channelCalls, 0);
    });

    test('no resolved target (a nurse who has not picked a doctor) → no day, '
        'and no read is attempted', () async {
      final c = makeContainer(user: _FakeAppUser('u1'), target: null);
      expect(await c.read(appointmentTodayProvider.future), isNull);
      verifyNever(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          ));
    });

    test(
        'a FAILED initial load still subscribes AND still arms the 60s '
        'heartbeat (DF-91 correction 2+3 — a silent socket death must not stale '
        'the day forever)', () async {
      when(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          )).thenThrow(const AppointmentException('offline'));

      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(appointmentTodayProvider, (_, __) {}, fireImmediately: true);
      // NOT `await …future`: Riverpod 3 parks a failed provider in
      // `AsyncLoading(error: …, retrying)` and retries with backoff, so the
      // future never completes with the error and the await would simply hang
      // for the whole 30s test timeout. Measured here, and the same finding
      // 07-11 recorded for `asyncReadFailed`. Read the STATE instead.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(c.read(appointmentTodayProvider).hasError, isTrue);
      expect(
        supabase.channelCalls,
        greaterThanOrEqualTo(1),
        reason: 'subscribed despite the throw',
      );
      expect(
        c.read(appointmentTodayProvider.notifier).heartbeatArmed,
        isTrue,
        reason: 'the heartbeat must arm on the FAILURE path too',
      );
    });

    test('channelError flips to reconnecting and starts the 12s poll',
        () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(appointmentTodayProvider, (_, __) {}, fireImmediately: true);
      await c.read(appointmentTodayProvider.future);

      channel.statusCallback!(RealtimeSubscribeStatus.channelError, null);
      await Future<void>.delayed(Duration.zero);

      expect(
        c.read(appointmentTodayProvider).value?.connection,
        AppointmentTodayConnection.reconnecting,
      );
      expect(c.read(appointmentTodayProvider.notifier).pollingArmed, isTrue);
    });

    test(
        'DF-91 REGRESSION (a): realtime callbacks stay LIVE after a sign-out → '
        "sign-in rebuild — a rebuilt cycle's subscribed/event callbacks MUST "
        'fire (this FAILS against a sticky `_disposed` boolean)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(appointmentTodayProvider, (_, __) {}, fireImmediately: true);
      await c.read(appointmentTodayProvider.future);
      expect(supabase.channelCalls, 1);

      // Sign OUT → the auth listener invalidates; onDispose retires cycle 1.
      goTrue
        ..session = null
        ..user = null;
      (c.read(authStateProvider.notifier) as _StubAuthState).emit(null);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.read(appointmentTodayProvider).value, isNull);

      // Sign back IN → the rebuild re-subscribes a FRESH cycle.
      goTrue
        ..session = _FakeSession()
        ..user = _FakeUser('u1');
      (c.read(authStateProvider.notifier) as _StubAuthState)
          .emit(_FakeAppUser('u1'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(supabase.channelCalls, 2);
      clearInteractions(appointments);

      // The new cycle's `subscribed` status MUST reconcile. Pre-fix this was
      // swallowed by the never-reset boolean: no reconcile, no polling, every
      // later event dead — the silent-stale view.
      channel.statusCallback!(RealtimeSubscribeStatus.subscribed, null);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      verify(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          )).called(1);

      // And a live change still applies after the rebuild.
      clearInteractions(appointments);
      channel.changeCallback!(_payload(PostgresChangeEvent.insert));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      verify(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          )).called(1);
    });

    test(
        'DF-91 REGRESSION (b): a RETIRED cycle\'s callback is IGNORED — the '
        'other direction, which a token that never goes stale would fail',
        () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(appointmentTodayProvider, (_, __) {}, fireImmediately: true);
      await c.read(appointmentTodayProvider.future);

      // Capture cycle 1's closures BEFORE the rebuild overwrites them.
      final staleStatus = channel.statusCallback!;
      final staleChange = channel.changeCallback!;

      (c.read(authStateProvider.notifier) as _StubAuthState)
          .emit(_FakeAppUser('u2'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(supabase.channelCalls, 2, reason: 'a uid swap re-mounts');
      clearInteractions(appointments);

      // Cycle 1's socket is retired. Its late events must touch nothing.
      staleStatus(RealtimeSubscribeStatus.subscribed, null);
      staleChange(_payload(PostgresChangeEvent.update));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      verifyNever(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          ));
    });

    test('a token refresh (SAME uid) does NOT churn the socket', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(appointmentTodayProvider, (_, __) {}, fireImmediately: true);
      await c.read(appointmentTodayProvider.future);

      (c.read(authStateProvider.notifier) as _StubAuthState)
          .emit(_FakeAppUser('u1'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(supabase.channelCalls, 1);
    });

    test(
        'a change arriving while SCROLLED buffers behind the pill instead of '
        'moving a row under a finger about to tap Mark arrived', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(appointmentTodayProvider, (_, __) {}, fireImmediately: true);
      await c.read(appointmentTodayProvider.future);
      final notifier = c.read(appointmentTodayProvider.notifier);

      notifier.setIdleAtTop(false);
      clearInteractions(appointments);
      notifier.applyRealtimeSignal();
      await Future<void>.delayed(Duration.zero);

      expect(c.read(appointmentTodayProvider).value?.changeCount, 1);
      verifyNever(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          ));

      // Flushing the pill re-reads the authoritative day and clears the buffer.
      await notifier.flushChanges();
      expect(c.read(appointmentTodayProvider).value?.changeCount, 0);
      verify(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          )).called(1);
    });

    test('idle at the top → a change applies LIVE (no buffering)', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(appointmentTodayProvider, (_, __) {}, fireImmediately: true);
      await c.read(appointmentTodayProvider.future);
      final notifier = c.read(appointmentTodayProvider.notifier);

      clearInteractions(appointments);
      notifier.applyRealtimeSignal();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(c.read(appointmentTodayProvider).value?.changeCount, 0);
      verify(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          )).called(1);
    });

    test(
        'a failed RECONCILE keeps the last-good day and flags reconnecting — '
        'and does NOT touch fetchedAt, so the honest "Last updated" line keeps '
        'telling the truth', () async {
      final c = makeContainer(user: _FakeAppUser('u1'));
      c.listen(appointmentTodayProvider, (_, __) {}, fireImmediately: true);
      final first = await c.read(appointmentTodayProvider.future);
      final stamp = first!.fetchedAt;

      when(() => appointments.providerSchedule(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            errorMessage: any(named: 'errorMessage'),
          )).thenThrow(const AppointmentException('offline'));

      await c.read(appointmentTodayProvider.notifier).refresh();
      final after = c.read(appointmentTodayProvider).value;

      expect(after, isNotNull);
      expect(after!.bookedCount, 1, reason: 'the last-good day is kept');
      expect(after.connection, AppointmentTodayConnection.reconnecting);
      expect(after.fetchedAt, stamp);
    });

    test('a FAILED free-times read degrades to slotsLoaded:false rather than '
        'blanking the appointments', () async {
      when(() => availability.slotsForDay(
            practitionerId: any(named: 'practitionerId'),
            organizationId: any(named: 'organizationId'),
            date: any(named: 'date'),
            errorMessage: any(named: 'errorMessage'),
          )).thenThrow(const AvailabilityException('offline'));

      final c = makeContainer(user: _FakeAppUser('u1'));
      final day = await c.read(appointmentTodayProvider.future);

      expect(day, isNotNull);
      expect(day!.slotsLoaded, isFalse);
      expect(day.bookedCount, 1, reason: 'the schedule half still rendered');
    });
  });
}
