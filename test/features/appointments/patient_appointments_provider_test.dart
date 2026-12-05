import 'package:wumi_health/core/notifications/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/appointments/data/appointment_repository.dart';
import 'package:wumi_health/features/appointments/domain/appointment.dart';
import 'package:wumi_health/features/appointments/domain/appointment_status.dart';
import 'package:wumi_health/features/appointments/domain/appointment_time_format.dart';
import 'package:wumi_health/features/appointments/presentation/patient_appointments_screen.dart';
import 'package:wumi_health/features/appointments/providers/patient_appointments_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 07-11 — the patient Appointments tab (D7-29, UI-SPEC surface 1) at the
// logic + tap layer. The repository is mocked with mocktail; there is no live
// Supabase.
//
// The FIRST group is the one that matters most. Scheduling is this phase's
// signature footgun and the codebase's own convention (`.toLocal()`) is WRONG
// here, so the zone assertions are written to DISCRIMINATE rather than to pass:
// the same instant is rendered in two zones whose offsets differ by nine hours,
// so at most one of them can ever coincide with the machine running the test.
// A `.toLocal()` regression makes at least one of those expectations RED on any
// machine on earth.

class _MockRepo extends Mock implements AppointmentRepository {}

/// 2026-07-27 13:00 UTC. In Asia/Karachi (UTC+5, no DST) that is 18:00 the same
/// day; in America/New_York (EDT, UTC-4 in July) it is 09:00 the same day.
final _instant = DateTime.utc(2026, 7, 27, 13);

/// 2026-07-27 20:00 UTC — which is 2026-07-**28** 01:00 in Karachi. The classic
/// off-by-one: a day key taken from the UTC date files this under the wrong day.
final _lateInstant = DateTime.utc(2026, 7, 27, 20);

Appointment _appointment({
  required String id,
  AppointmentStatus status = AppointmentStatus.booked,
  DateTime? start,
  DateTime? end,
  String timezone = 'Asia/Karachi',
  String? previousAppointmentId,
  String? description,
  bool isOverbook = false,
  DateTime? desiredDate,
}) =>
    Appointment(
      id: id,
      patientId: 'p1',
      organizationId: 'o1',
      practitionerId: 'pr1',
      status: status,
      startTime: start,
      endTime: end,
      timezone: timezone,
      description: description,
      isOverbook: isOverbook,
      previousAppointmentId: previousAppointmentId,
      desiredDate: desiredDate,
    );

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // 1. The zone contract (D7-26/D7-27) — the reason this feature bans toLocal()
  // ══════════════════════════════════════════════════════════════════════════
  group('AppointmentTimeFormat renders the APPOINTMENT zone, not the device', () {
    late AppLocalizations l10n;

    setUpAll(() async {
      l10n = await AppLocalizations.delegate.load(const Locale('en'));
    });

    test('the same instant renders differently in two zones, both exact', () {
      // Karachi is UTC+5 -> 18:00. New York is UTC-4 in July -> 09:00.
      // The machine running this test cannot be in both, so at least one of
      // these two expectations is proving that the device zone was NOT used.
      expect(
        AppointmentTimeFormat.time(_instant, 'Asia/Karachi'),
        '6:00 PM',
      );
      expect(
        AppointmentTimeFormat.time(_instant, 'America/New_York'),
        '9:00 AM',
      );
    });

    test('a range inside one half-day carries the marker once', () {
      expect(
        AppointmentTimeFormat.range(
          l10n,
          DateTime.utc(2026, 7, 27, 4),
          DateTime.utc(2026, 7, 27, 4, 20),
          'Asia/Karachi',
        ),
        '9:00–9:20 AM',
      );
    });

    test('a range crossing noon carries both markers', () {
      expect(
        AppointmentTimeFormat.range(
          l10n,
          DateTime.utc(2026, 7, 27, 6, 40),
          DateTime.utc(2026, 7, 27, 7),
          'Asia/Karachi',
        ),
        '11:40 AM – 12:00 PM',
      );
    });

    test('a date stays a date — the day key follows the CLINIC calendar', () {
      // 20:00 UTC is already tomorrow in Karachi. Reading the UTC date here is
      // the off-by-one this assertion exists to catch.
      expect(
        AppointmentTimeFormat.dayKey(_lateInstant, 'Asia/Karachi'),
        DateTime.utc(2026, 7, 28),
      );
      // Same instant, a western zone: still the 27th there.
      expect(
        AppointmentTimeFormat.dayKey(_lateInstant, 'America/New_York'),
        DateTime.utc(2026, 7, 27),
      );
    });

    test('the zone suffix is offered for at least one of two opposite zones',
        () {
      // The device has ONE offset, so it cannot match both +05:00 and -04:00.
      final karachiDiffers =
          AppointmentTimeFormat.deviceRendersDifferently(_instant, 'Asia/Karachi');
      final newYorkDiffers = AppointmentTimeFormat.deviceRendersDifferently(
        _instant,
        'America/New_York',
      );
      expect(karachiDiffers || newYorkDiffers, isTrue);
    });

    test('an unknown zone falls back to UTC, never to the device', () {
      // The DB validates `timezone` on write, so this path means stale client
      // tzdata. Falling back to the device would silently reproduce the exact
      // wrong-clock bug; UTC is visibly foreign and says so.
      expect(
        AppointmentTimeFormat.time(_instant, 'Mars/Olympus_Mons'),
        '1:00 PM',
      );
      expect(
        AppointmentTimeFormat.zoneAbbreviation(_instant, 'Mars/Olympus_Mons'),
        'UTC',
      );
    });

    test('Today / Tomorrow are decided on the clinic calendar', () {
      // "now" is 27 Jul 23:00 in Karachi; the appointment is 28 Jul 01:00 there.
      final nowUtc = DateTime.utc(2026, 7, 27, 18);
      expect(
        AppointmentTimeFormat.dayHeader(l10n, _lateInstant, 'Asia/Karachi',
            nowUtc: nowUtc),
        'Tomorrow · Tue, 28 Jul 2026',
      );
      expect(
        AppointmentTimeFormat.dayHeader(l10n, _instant, 'Asia/Karachi',
            nowUtc: nowUtc),
        'Today · Mon, 27 Jul 2026',
      );
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 2. The rails + grouping (the pure domain the screen renders)
  // ══════════════════════════════════════════════════════════════════════════
  group('PatientAppointmentsView', () {
    final nowUtc = DateTime.utc(2026, 7, 27, 13, 10);

    // 18:00 Karachi, running now (13:00-13:20 UTC covers 13:10).
    final live = _appointment(
      id: 'live',
      start: _instant,
      end: _instant.add(const Duration(minutes: 20)),
    );
    final laterToday = _appointment(
      id: 'later',
      start: _lateInstant,
      end: _lateInstant.add(const Duration(minutes: 20)),
    );
    final yesterday = _appointment(
      id: 'past',
      status: AppointmentStatus.fulfilled,
      start: _instant.subtract(const Duration(days: 1)),
      end: _instant.subtract(const Duration(days: 1, minutes: -20)),
    );
    final cancelled = _appointment(
      id: 'cancelled',
      status: AppointmentStatus.cancelled,
      start: _instant.add(const Duration(days: 1)),
      end: _instant.add(const Duration(days: 1, minutes: 20)),
    );
    final missed = _appointment(
      id: 'noshow',
      status: AppointmentStatus.noshow,
      start: _instant.subtract(const Duration(days: 2)),
      end: _instant.subtract(const Duration(days: 2, minutes: -20)),
    );
    final waitlisted = _appointment(
      id: 'waitlist',
      status: AppointmentStatus.waitlist,
      desiredDate: DateTime(2026, 7, 31),
    );

    PatientAppointmentsView view(List<Appointment> rows) =>
        PatientAppointmentsView(appointments: rows, nowUtc: nowUtc);

    test('Upcoming holds live + future rows, soonest first, waitlist last', () {
      final v = view([waitlisted, laterToday, live, cancelled, yesterday]);
      expect(v.upcoming.map((a) => a.id).toList(), ['live', 'later', 'waitlist']);
    });

    test('Past excludes cancelled AND no-show — a missed visit is not a done one',
        () {
      final v = view([yesterday, missed, cancelled, live]);
      expect(v.past.map((a) => a.id).toList(), ['past']);
    });

    test('Cancelled holds both cancelled and no-show, most recent first', () {
      final v = view([missed, cancelled, yesterday]);
      expect(v.cancelled.map((a) => a.id).toList(), ['cancelled', 'noshow']);
    });

    test('Happening now selects the row whose window contains the instant', () {
      final v = view([laterToday, live, yesterday]);
      expect(v.happeningNow?.id, 'live');
    });

    test('Happening now is null when nothing is running', () {
      final v = view([laterToday, yesterday]);
      expect(v.happeningNow, isNull);
    });

    test('rows group by the CLINIC day, not the UTC day', () {
      // Both are 27 Jul in UTC; `laterToday` is 28 Jul in Karachi. Two groups.
      final v = view([live, laterToday]);
      final groups = v.groupedFor(PatientAppointmentFilter.upcoming);
      expect(groups.length, 2);
      expect(groups.first.day, DateTime.utc(2026, 7, 27));
      expect(groups.last.day, DateTime.utc(2026, 7, 28));
    });

    test('a timeless waitlist row collects in its own trailing group', () {
      final v = view([live, waitlisted]);
      final groups = v.groupedFor(PatientAppointmentFilter.upcoming);
      expect(groups.last.day, isNull);
      expect(groups.last.appointments.single.id, 'waitlist');
    });

    test('the Moved-to link is resolved across the set, not off the row', () {
      // previous_appointment_id lives on the REPLACEMENT, so the original can
      // only learn it was superseded by looking at its siblings.
      final replacement = _appointment(
        id: 'new',
        start: _instant.add(const Duration(days: 2)),
        end: _instant.add(const Duration(days: 2, minutes: 20)),
        previousAppointmentId: 'cancelled',
      );
      final v = view([cancelled, replacement]);
      expect(v.movedToIdFor(cancelled), 'new');
      expect(v.movedToIdFor(replacement), isNull);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 3. The DTO parses what the shipped read path actually returns
  // ══════════════════════════════════════════════════════════════════════════
  group('Appointment.fromJson', () {
    test('parses the patient-self projection', () {
      final a = Appointment.fromJson({
        'id': 'a1',
        'patient_id': 'p1',
        'organization_id': 'o1',
        'practitioner_id': 'pr1',
        'status': 'booked',
        'start_time': '2026-07-27T13:00:00+00:00',
        'end_time': '2026-07-27T13:20:00+00:00',
        'timezone': 'Asia/Karachi',
        'description': 'Follow-up',
        'is_overbook': false,
        'desired_date': null,
      });
      expect(a.status, AppointmentStatus.booked);
      expect(a.startTime, _instant);
      expect(a.timezone, 'Asia/Karachi');
      expect(a.isCancellable, isTrue);
      expect(a.isReschedulable, isTrue);
    });

    test('an offset-bearing timestamp resolves to the same INSTANT', () {
      // PostgREST may render either form; both are 13:00 UTC.
      final a = Appointment.fromJson({
        'id': 'a1',
        'status': 'booked',
        'start_time': '2026-07-27T18:00:00+05:00',
        'timezone': 'Asia/Karachi',
      });
      expect(a.startTime, _instant);
    });

    test('a missing timezone falls back to UTC, never to the device', () {
      final a = Appointment.fromJson({'id': 'a1', 'status': 'booked'});
      expect(a.timezone, 'UTC');
    });

    test('a fulfilled visit is neither cancellable nor reschedulable', () {
      // Mirrors the server precondition (…0119:397) so the UI never offers an
      // action the RPC will refuse.
      final a = _appointment(id: 'x', status: AppointmentStatus.fulfilled);
      expect(a.isCancellable, isFalse);
      expect(a.isReschedulable, isFalse);
    });

    test('an arrived appointment is cancellable but NOT patient-reschedulable',
        () {
      // `arrived` is staff-only on the reschedule path.
      final a = _appointment(id: 'x', status: AppointmentStatus.arrived);
      expect(a.isCancellable, isTrue);
      expect(a.isReschedulable, isFalse);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 4. The provider talks to the repository, and only to the repository
  // ══════════════════════════════════════════════════════════════════════════
  group('PatientAppointments provider', () {
    test('build() reads through the repository', () async {
      final repo = _MockRepo();
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => [_appointment(id: 'a1', start: _instant)]);

      final container = ProviderContainer(
        overrides: [notificationServiceProvider.overrideWithValue(NotificationService()),
          appointmentRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final rows = await container.read(patientAppointmentsProvider.future);
      expect(rows.single.id, 'a1');
      verify(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .called(1);
    });

    test('refresh() re-reads and keeps the list visible (no loading blank)',
        () async {
      final repo = _MockRepo();
      var call = 0;
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async {
        call++;
        return [_appointment(id: 'a$call', start: _instant)];
      });

      final container = ProviderContainer(
        overrides: [notificationServiceProvider.overrideWithValue(NotificationService()),
          appointmentRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await container.read(patientAppointmentsProvider.future);
      await container.read(patientAppointmentsProvider.notifier).refresh();

      final state = container.read(patientAppointmentsProvider);
      expect(state.hasValue, isTrue);
      expect(state.value!.single.id, 'a2');
      verify(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .called(2);
    });

    test('a failed refresh KEEPS the last-good list and reports false',
        () async {
      final repo = _MockRepo();
      var call = 0;
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async {
        call++;
        if (call == 1) return [_appointment(id: 'a1', start: _instant)];
        throw const AppointmentException('offline');
      });

      final container = ProviderContainer(
        overrides: [notificationServiceProvider.overrideWithValue(NotificationService()),
          appointmentRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final sub = container.listen(patientAppointmentsProvider, (_, __) {});
      addTearDown(sub.close);

      await container.read(patientAppointmentsProvider.future);
      final ok =
          await container.read(patientAppointmentsProvider.notifier).refresh();

      expect(ok, isFalse);
      // The list the patient can still read must survive a failed re-read.
      expect(container.read(patientAppointmentsProvider).value?.single.id, 'a1');
    });

    test('a load failure surfaces as an error state, not a silent empty list',
        () async {
      final repo = _MockRepo();
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenThrow(const AppointmentException('boom'));

      final container = ProviderContainer(
        // Riverpod 3 auto-retries a failure, so with retry ON the `.future`
        // never completes at all — it stays in `AsyncLoading(error: …,
        // retrying)`. Retry is disabled here so the FAILURE is what surfaces
        // rather than the retry machinery.
        retry: (_, __) => null,
        overrides: [notificationServiceProvider.overrideWithValue(NotificationService()),
          appointmentRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      // An autoDispose provider with no listener is torn down mid-load, and the
      // future then completes with a StateError about disposal rather than the
      // real failure. Hold a subscription so the error under test is the one
      // that surfaces.
      final sub = container.listen(patientAppointmentsProvider, (_, __) {});
      addTearDown(sub.close);

      await expectLater(
        container.read(patientAppointmentsProvider.future),
        throwsA(isA<AppointmentException>()),
      );
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 5. THE REAL TAP PATHS (M-010: a rendered screen nobody tapped is unverified)
  // ══════════════════════════════════════════════════════════════════════════
  group('PatientAppointmentsScreen tap paths', () {
    late GoRouter router;

    // Riverpod 3 auto-retries a failed provider with exponential backoff. That
    // is a genuine win on the networks this app targets, so it is LEFT ON in
    // production — but under `pumpAndSettle` (which advances the clock) it heals
    // the failure before any assertion can see it, and an always-failing mock
    // would pump retries forever. Disabling retry for the widget harness makes
    // the branch observable without changing the branch under test.
    Widget host(AppointmentRepository repo, {bool autoRetry = true}) {
      router = GoRouter(
        initialLocation: RouteNames.patientAppointments,
        routes: [
          GoRoute(
            path: RouteNames.patientAppointments,
            builder: (_, __) => const PatientAppointmentsScreen(),
          ),
          GoRoute(
            path: RouteNames.patientAppointmentBook,
            builder: (_, __) => const Scaffold(body: Text('BOOK')),
          ),
          // The destination echoes the matched :id, so "the row navigated" and
          // "the row navigated to THAT appointment" are one assertion. Reading
          // the router's own currentConfiguration was tried first and is the
          // weaker probe — it reports the shell location, not the pushed one.
          GoRoute(
            path: RouteNames.patientAppointmentDetail,
            builder: (_, state) =>
                Scaffold(body: Text('DETAIL:${state.pathParameters['id']}')),
          ),
        ],
      );
      return ProviderScope(
        retry: autoRetry ? null : (_, __) => null,
        overrides: [notificationServiceProvider.overrideWithValue(NotificationService()),
          appointmentRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          routerConfig: router,
        ),
      );
    }

    testWidgets('tapping a row opens THAT appointment\'s detail route',
        (tester) async {
      final repo = _MockRepo();
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => [
                _appointment(
                  id: 'appt-42',
                  start: DateTime.now().toUtc().add(const Duration(days: 1)),
                  end: DateTime.now()
                      .toUtc()
                      .add(const Duration(days: 1, minutes: 20)),
                  description: 'Follow-up',
                ),
              ]);

      await tester.pumpWidget(host(repo));
      await tester.pumpAndSettle();

      expect(find.text('Follow-up'), findsOneWidget);

      await tester.tap(find.text('Follow-up'));
      await tester.pumpAndSettle();

      expect(find.text('DETAIL:appt-42'), findsOneWidget);
    });

    testWidgets('tapping "Book appointment" opens the booking route',
        (tester) async {
      final repo = _MockRepo();
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => const <Appointment>[]);

      await tester.pumpWidget(host(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Book appointment'));
      await tester.pumpAndSettle();

      expect(find.text('BOOK'), findsOneWidget);
    });

    testWidgets('tapping a filter chip switches to that rail\'s OWN empty state',
        (tester) async {
      final repo = _MockRepo();
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => const <Appointment>[]);

      await tester.pumpWidget(host(repo));
      await tester.pumpAndSettle();

      // Upcoming is the default rail and has its own copy + CTA.
      expect(find.text('No upcoming appointments'), findsOneWidget);

      await tester.tap(find.text('Past'));
      await tester.pumpAndSettle();
      expect(find.text('No past appointments yet.'), findsOneWidget);
      expect(find.text('No upcoming appointments'), findsNothing);

      await tester.tap(find.text('Cancelled'));
      await tester.pumpAndSettle();
      expect(find.text('No cancelled appointments.'), findsOneWidget);
    });

    testWidgets('the Happening-now strip renders and opens the live appointment',
        (tester) async {
      final now = DateTime.now().toUtc();
      final repo = _MockRepo();
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => [
                _appointment(
                  id: 'live-1',
                  start: now.subtract(const Duration(minutes: 5)),
                  end: now.add(const Duration(minutes: 15)),
                ),
              ]);

      await tester.pumpWidget(host(repo));
      await tester.pumpAndSettle();

      expect(find.text('Happening now'), findsOneWidget);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('DETAIL:live-1'), findsOneWidget);
    });

    testWidgets('a failed pull-to-refresh keeps the list and says so',
        (tester) async {
      final repo = _MockRepo();
      var call = 0;
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async {
        call++;
        if (call == 1) {
          return [
            _appointment(
              id: 'a1',
              start: DateTime.now().toUtc().add(const Duration(days: 1)),
              end: DateTime.now()
                  .toUtc()
                  .add(const Duration(days: 1, minutes: 20)),
              description: 'Follow-up',
            ),
          ];
        }
        throw const AppointmentException('offline');
      });

      await tester.pumpWidget(host(repo));
      await tester.pumpAndSettle();
      expect(find.text('Follow-up'), findsOneWidget);

      await tester.fling(find.byType(ListView), const Offset(0, 320), 1000);
      await tester.pumpAndSettle();

      expect(call, 2);
      // The list is still readable...
      expect(find.text('Follow-up'), findsOneWidget);
      // ...and the failure is stated, not swallowed.
      expect(
        find.text(
          'Couldn’t load your appointments. Showing the last-loaded list.',
        ),
        findsOneWidget,
      );
    });

    // REGRESSION (measured 2026-07-28): Riverpod 3 parks a failed provider in
    // `AsyncLoading(error: …, retrying)`, NOT in `AsyncError`. An
    // `AsyncValue.when(loading: skeleton, error: …)` therefore renders the
    // skeleton forever and this state is unreachable. This test failed exactly
    // that way before the screen was changed to ask `hasError` first.
    testWidgets('a cold load failure shows Retry, and Retry actually re-reads',
        (tester) async {
      final repo = _MockRepo();
      var call = 0;
      var failing = true;
      when(() => repo.listMine(errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async {
        call++;
        if (failing) throw const AppointmentException('offline');
        return <Appointment>[];
      });

      await tester.pumpWidget(host(repo, autoRetry: false));
      await tester.pumpAndSettle();

      expect(find.text('Couldn’t load your appointments'), findsOneWidget);
      // No cache exists, so the copy must NOT claim one.
      expect(find.text('Check your connection and tap Retry.'), findsOneWidget);
      expect(
        find.text(
          'Couldn’t load your appointments. Showing the last-loaded list.',
        ),
        findsNothing,
      );

      expect(call, 1);

      failing = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      // The Retry actually hit the repository again, and the screen recovered.
      expect(call, 2);
      expect(find.text('No upcoming appointments'), findsOneWidget);
    });
  });
}
