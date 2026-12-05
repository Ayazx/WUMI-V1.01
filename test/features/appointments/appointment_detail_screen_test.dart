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
import 'package:wumi_health/features/appointments/presentation/appointment_detail_screen.dart';
import 'package:wumi_health/features/auth/domain/app_user.dart';
import 'package:wumi_health/features/auth/providers/auth_state_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 07-11 — the appointment detail (D7-16/D7-18, UI-SPEC surface 8) at the REAL
// TAP layer. The repository is mocked; there is no live Supabase.
//
// M-010 is why these are tap tests and not render tests: a green suite over an
// untapped screen is an UNVERIFIED screen. Every assertion below drives the same
// affordance a patient's thumb does — the rail button, then the sheet button — and
// checks the ARGUMENT the repository received, not merely that something was called.
//
// M-045 is why the cancel path is asserted against `repo.cancel(thatId)`: a
// server-tested RPC with no client call site is an unbuilt feature that reads as
// done. This file is the evidence that `api_cancel_appointment` now has one.

class _MockRepo extends Mock implements AppointmentRepository {}

class _StubAuthState extends AuthState {
  _StubAuthState(this._initial);
  final AppUser? _initial;
  @override
  Future<AppUser?> build() async => _initial;
}

const _me = AppUser(
  id: 'uid-patient',
  email: 'patient@wumihealth.dev',
  role: 'patient',
  status: 'active',
  permVersion: 1,
  requiresMfa: false,
  hasMfaVerified: false,
);

final _start = DateTime.utc(2026, 7, 29, 4);

Appointment _appointment({
  String id = 'appt-1',
  AppointmentStatus status = AppointmentStatus.booked,
  DateTime? start,
  String? previousAppointmentId,
  String? cancellationReason,
  String? bookedByUid = 'uid-patient',
  // DF-136. Defaults to null — the server only populates it on the audited
  // detail read, and null must keep meaning "unknown", not "false".
  bool? bookedBySelf,
  bool isOverbook = false,
  String? overbookReason,
}) =>
    Appointment(
      id: id,
      patientId: 'p1',
      organizationId: 'o1',
      practitionerId: 'pr1',
      status: status,
      startTime: start ?? _start,
      endTime: (start ?? _start).add(const Duration(minutes: 30)),
      timezone: 'Asia/Karachi',
      description: 'Follow-up visit',
      isOverbook: isOverbook,
      overbookReason: overbookReason,
      cancellationReason: cancellationReason,
      previousAppointmentId: previousAppointmentId,
      bookedByUid: bookedByUid,
      bookedBySelf: bookedBySelf,
    );

void main() {
  late GoRouter router;

  Widget host(
    AppointmentRepository repo, {
    String id = 'appt-1',
    AppointmentDetailRail rail = AppointmentDetailRail.patient,
  }) {
    router = GoRouter(
      initialLocation: RouteNames.patientAppointmentDetailPath(id),
      routes: [
        GoRoute(
          path: RouteNames.patientAppointments,
          builder: (_, __) => const Scaffold(body: Text('TAB')),
        ),
        // The booking route echoes the rescheduleOf query param, so "the
        // reschedule handed off" and "it handed off THIS appointment" are one
        // assertion rather than two.
        GoRoute(
          path: RouteNames.patientAppointmentBook,
          builder: (_, state) => Scaffold(
            body: Text('BOOK:${state.uri.queryParameters['rescheduleOf']}'),
          ),
        ),
        GoRoute(
          path: RouteNames.patientAppointmentDetail,
          builder: (_, state) => AppointmentDetailScreen(
            appointmentId: state.pathParameters['id'] ?? '',
            rail: rail,
          ),
        ),
        // DF-133 — the STAFF destination. It echoes the id so "the link
        // navigated" and "it navigated to the CLINICIAN route for THAT id" are
        // one assertion rather than two, the same way the booking route above
        // echoes `rescheduleOf`. Without this route the staff link's real
        // failure is invisible here: in production the push resolves to a
        // route the clinician is not authorized for, the router redirects
        // mid-push, and Navigator asserts `!keyReservation.contains(key)`.
        GoRoute(
          path: RouteNames.clinicianAppointmentDetail,
          builder: (_, state) =>
              Scaffold(body: Text('CLINICIAN:${state.pathParameters['id']}')),
        ),
      ],
    );
    return ProviderScope(
      // Riverpod 3 auto-retries a failed provider; under pumpAndSettle that heals
      // the failure before the error state can be observed. Off for determinism —
      // the branch under test is unchanged. (Left ON in production.)
      retry: (_, __) => null,
      overrides: [
        notificationServiceProvider.overrideWithValue(NotificationService()),
          appointmentRepositoryProvider.overrideWithValue(repo),
        authStateProvider.overrideWith(() => _StubAuthState(_me)),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        routerConfig: router,
      ),
    );
  }

  void stubDetail(_MockRepo repo, Appointment appointment) {
    when(() => repo.detail(any(), errorMessage: any(named: 'errorMessage')))
        .thenAnswer((_) async => appointment);
  }

  testWidgets('an upcoming booked appointment renders the full patient rail',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment());

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    // 09:00 Karachi from a 04:00 UTC instant — the appointment's OWN zone.
    expect(find.textContaining('9:00'), findsWidgets);
    expect(find.text('Reschedule'), findsOneWidget);
    expect(find.text('Cancel appointment'), findsOneWidget);
    expect(find.text('Book again'), findsNothing);
  });

  testWidgets('the cancel confirm offers an EXPLICIT safe dismissal, not "Cancel"',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment());

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel appointment'));
    await tester.pumpAndSettle();

    expect(find.text('Cancel this appointment?'), findsOneWidget);
    expect(find.text('Keep it'), findsOneWidget);
    // On a screen whose destructive action is itself called Cancel, a bare
    // "Cancel"/"OK" dismissal names both choices at once.
    expect(find.text('OK'), findsNothing);
  });

  testWidgets('the safe dismissal really is safe — it calls NOTHING',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment());

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel appointment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();

    verifyNever(() => repo.cancel(any(),
        reason: any(named: 'reason'), errorMessage: any(named: 'errorMessage')));
    // Still on the detail, rail intact.
    expect(find.text('Cancel appointment'), findsOneWidget);
  });

  testWidgets('confirming cancel calls api_cancel_appointment for THAT id',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(id: 'appt-42'));
    when(() => repo.cancel(any(),
            reason: any(named: 'reason'),
            errorMessage: any(named: 'errorMessage')))
        .thenAnswer(
            (_) async => const AppointmentCancelResult(cancelled: true));

    await tester.pumpWidget(host(repo, id: 'appt-42'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel appointment'));
    await tester.pumpAndSettle();
    // The sheet's own destructive button carries the same label; tapping the LAST
    // match is the one inside the sheet.
    await tester.tap(find.text('Cancel appointment').last);
    await tester.pumpAndSettle();

    final captured = verify(() => repo.cancel(captureAny(),
            reason: any(named: 'reason'),
            errorMessage: any(named: 'errorMessage')))
        .captured;
    expect(captured.single, 'appt-42');
    expect(
      find.text(
        'Appointment cancelled. The time is available to other patients again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a typed refusal is STATED, never a silent no-op', (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment());
    // The RPC RETURNs {cancelled:false, reason:'not_cancellable'} when the row has
    // already moved on. That is a RESULT, not an exception, and the patient must be
    // told which of the two happened (T-07-35).
    when(() => repo.cancel(any(),
            reason: any(named: 'reason'),
            errorMessage: any(named: 'errorMessage')))
        .thenAnswer((_) async => const AppointmentCancelResult(
              cancelled: false,
              reason: 'not_cancellable',
            ));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel appointment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel appointment').last);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('can no longer be cancelled'),
      findsOneWidget,
    );
  });

  testWidgets('a failed cancel says NOTHING WAS CHANGED', (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment());
    when(() => repo.cancel(any(),
            reason: any(named: 'reason'),
            errorMessage: any(named: 'errorMessage')))
        .thenThrow(const AppointmentException(
            'Couldn’t cancel this appointment. Nothing was changed — check your '
            'connection and try again.'));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel appointment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel appointment').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('Nothing was changed'), findsOneWidget);
  });

  testWidgets('reschedule confirms with the reassurance framing, then hands off',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(id: 'appt-77'));

    await tester.pumpWidget(host(repo, id: 'appt-77'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Reschedule'));
    await tester.pumpAndSettle();

    expect(find.text('Move this appointment?'), findsOneWidget);
    expect(find.textContaining('Nothing is lost'), findsOneWidget);
    expect(find.text('Keep this time'), findsOneWidget);

    await tester.tap(find.text('Pick a new time'));
    await tester.pumpAndSettle();

    // The booking flow is entered carrying THIS appointment's id, which is the
    // 07-11 -> 07-12 handoff contract: 07-12 reads rescheduleOf and calls
    // api_reschedule_appointment instead of api_book_appointment.
    expect(find.text('BOOK:appt-77'), findsOneWidget);
  });

  testWidgets('a completed visit reduces the rail to Book again', (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(status: AppointmentStatus.fulfilled));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    // Mirrors the server precondition — the RPC refuses both actions on a
    // fulfilled row, so offering them would be a button that always fails.
    expect(find.text('Cancel appointment'), findsNothing);
    expect(find.text('Reschedule'), findsNothing);
    expect(find.text('Book again'), findsOneWidget);
  });

  testWidgets('a rescheduled-away appointment shows the Moved-to row',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(
      repo,
      _appointment(
        status: AppointmentStatus.cancelled,
        cancellationReason: 'rescheduled',
      ),
    );

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    // The successor is not in the loaded list here (a cold deep-link), so the row
    // renders the true generic label and is NOT tappable — never a link to nowhere.
    expect(find.text('Moved to a new time'), findsOneWidget);
    expect(find.text('Book again'), findsOneWidget);
  });

  testWidgets('the replacement shows the Moved-from row', (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(previousAppointmentId: 'appt-old'));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(find.text('Moved from an earlier time'), findsOneWidget);
  });

  // ── DF-133 ────────────────────────────────────────────────────────────────
  // The two tests above prove the moved rows RENDER. Neither ever TAPPED one,
  // which is exactly why a rail-blind link shipped: `_LinkRow` pushed
  // `patientAppointmentDetailPath` unconditionally, so on the STAFF rail it
  // aimed at a route the clinician cannot enter. On-device that is not a silent
  // no-op — the router redirects mid-push and Navigator asserts
  // `!keyReservation.contains(key)`, a full-screen red ErrorWidget.
  //
  // The pair is deliberate: one test alone cannot tell "routes by rail" from
  // "always routes to the clinician". Both directions have to be pinned.
  testWidgets('DF-133 the STAFF Moved-from link opens the CLINICIAN route',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(previousAppointmentId: 'appt-old'));

    await tester.pumpWidget(host(repo, rail: AppointmentDetailRail.staff));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Moved from an earlier time'));
    await tester.pumpAndSettle();

    // The id travels with the rail: the clinician lands on the SAME appointment
    // this row pointed at, not merely on some clinician screen.
    expect(find.text('CLINICIAN:appt-old'), findsOneWidget);
    // And the crash the rail-blind push produced must not reappear.
    expect(tester.takeException(), isNull);
  });

  testWidgets('DF-133 the PATIENT Moved-from link still opens the patient route',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(previousAppointmentId: 'appt-old'));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Moved from an earlier time'));
    await tester.pumpAndSettle();

    // The patient rail must NOT have been diverted to the staff destination;
    // it pushes the patient detail, which builds the screen again.
    expect(find.text('CLINICIAN:appt-old'), findsNothing);
    expect(find.byType(AppointmentDetailScreen), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an overbook shows the MARKER and never the recorded reason',
      (tester) async {
    final repo = _MockRepo();
    // T-07-33: the reason is staff accountability. The DETAIL rpc projects the
    // column to both rails (one projection, `…0123`), so the `rail` gate is the
    // whole mitigation — which means this row must carry a reason for the
    // assertion to discriminate. With `overbookReason` null the test passes
    // against a screen that renders the reason unconditionally.
    stubDetail(
      repo,
      _appointment(
        isOverbook: true,
        overbookReason: 'emergency: walked in, consultant agreed',
      ),
    );

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(find.text('Overbooked'), findsOneWidget);
    expect(find.text('Overbook reason'), findsNothing);
    expect(find.textContaining('Emergency / urgent case'), findsNothing);
    expect(find.textContaining('consultant agreed'), findsNothing);
  });

  testWidgets('the STAFF rail shows the recorded reason, label and note',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(
      repo,
      _appointment(
        isOverbook: true,
        overbookReason: 'emergency: walked in, consultant agreed',
      ),
    );

    await tester.pumpWidget(host(repo, rail: AppointmentDetailRail.staff));
    await tester.pumpAndSettle();

    expect(find.text('Overbooked'), findsOneWidget);
    expect(find.text('Overbook reason'), findsOneWidget);
    // The coded token is rendered as its LABEL, never as `emergency`, and the
    // free-text half survives beside it.
    expect(
      find.text('Emergency / urgent case · walked in, consultant agreed'),
      findsOneWidget,
    );
  });

  testWidgets('an UNRECOGNISED reason token keeps the recorded words',
      (tester) async {
    final repo = _MockRepo();
    // 07-13 wrote free text before the coded picker shipped, and
    // `supabase/tests/` still seeds such a row. Dropping those words because the
    // token moved on would lose the only record of WHY someone was fitted in.
    stubDetail(
      repo,
      _appointment(
        isOverbook: true,
        overbookReason: 'walk-in emergency, consultant agreed',
      ),
    );

    await tester.pumpWidget(host(repo, rail: AppointmentDetailRail.staff));
    await tester.pumpAndSettle();

    expect(
      find.text('Other · walk-in emergency, consultant agreed'),
      findsOneWidget,
    );
  });

  testWidgets('a staff-booked appointment says so, without naming the staff',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(bookedByUid: 'uid-nurse'));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    // No shipped read path gives a patient the staff member's name (DF-111), so
    // the line is deliberately unnamed rather than fabricated.
    expect(find.text('Booked by clinic staff'), findsOneWidget);
  });

  // DF-135 — the two tests above bracket the predicate on the PATIENT rail, and
  // both are right there. Neither pinned the rail, so the same predicate ran on
  // the STAFF rail where "not the signed-in user" means "not the clinician" and
  // the answer inverts: measured on-device, a patient-booked row told the doctor
  // "Booked by clinic staff" while the row that doctor had just booked showed
  // nothing at all. The signed-in user in this file is a PATIENT (`_me`), so
  // `uid-nurse` is "someone else" in both tests below — the only difference is
  // the rail, which is exactly the variable under test.
  testWidgets('DF-135 the STAFF rail never claims staff booked it',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(bookedByUid: 'uid-nurse'));

    await tester.pumpWidget(host(repo, rail: AppointmentDetailRail.staff));
    await tester.pumpAndSettle();

    // On the patient rail this identical appointment DOES render the line (the
    // test directly above). Here it must not: the clinician is not the person
    // the comparison is about.
    expect(find.text('Booked by clinic staff'), findsNothing);
  });

  testWidgets('DF-135 the STAFF rail is silent for a self-booked row too',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(bookedByUid: _me.id));

    await tester.pumpWidget(host(repo, rail: AppointmentDetailRail.staff));
    await tester.pumpAndSettle();

    expect(find.text('Booked by clinic staff'), findsNothing);
  });

  // ── DF-136 ────────────────────────────────────────────────────────────────
  // The staff rail now gets the TRUE answer, from the server (`…0126`'s
  // `booked_by_self`), because the client cannot compute it: it holds an auth
  // uid and a patients-row id with nothing mapping them.
  //
  // The two DF-135 tests directly above are also the NULL case — they pass no
  // `bookedBySelf`, and the staff rail stays silent. That is what stops the
  // rail from quietly falling back to the uid comparison that inverted.
  //
  // Every row below keeps `bookedByUid` pointed somewhere that would make the
  // OLD client-side predicate give the WRONG answer, so a regression to it
  // cannot pass these.
  testWidgets('DF-136 the STAFF rail says the PATIENT booked it', (tester) async {
    final repo = _MockRepo();
    // bookedByUid is the nurse: the old predicate would have said "clinic
    // staff" here. The server says the patient booked it, and the server wins.
    stubDetail(repo,
        _appointment(bookedByUid: 'uid-nurse', bookedBySelf: true));

    await tester.pumpWidget(host(repo, rail: AppointmentDetailRail.staff));
    await tester.pumpAndSettle();

    expect(find.text('Booked by the patient'), findsOneWidget);
    expect(find.text('Booked by clinic staff'), findsNothing);
  });

  testWidgets('DF-136 the STAFF rail says CLINIC STAFF booked it',
      (tester) async {
    final repo = _MockRepo();
    // bookedByUid is the signed-in user: the old predicate would have rendered
    // NOTHING here, which is precisely the half of DF-135 that went silent.
    stubDetail(repo, _appointment(bookedByUid: _me.id, bookedBySelf: false));

    await tester.pumpWidget(host(repo, rail: AppointmentDetailRail.staff));
    await tester.pumpAndSettle();

    expect(find.text('Booked by clinic staff'), findsOneWidget);
    expect(find.text('Booked by the patient'), findsNothing);
  });

  testWidgets('DF-136 the PATIENT rail ignores the server flag and uses its own',
      (tester) async {
    final repo = _MockRepo();
    // The two disagree on purpose. On the patient rail the signed-in user IS
    // the subject, so "not me" is the right question and must win; consuming
    // the flag here would make the patient's own screen answer a question about
    // somebody else's booking.
    stubDetail(repo,
        _appointment(bookedByUid: 'uid-nurse', bookedBySelf: true));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(find.text('Booked by clinic staff'), findsOneWidget);
    expect(find.text('Booked by the patient'), findsNothing);
  });

  testWidgets('a self-booked appointment does NOT claim staff booked it',
      (tester) async {
    final repo = _MockRepo();
    stubDetail(repo, _appointment(bookedByUid: 'uid-patient'));

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    expect(find.text('Booked by clinic staff'), findsNothing);
  });

  testWidgets('a failed open shows the error state, and Retry re-reads',
      (tester) async {
    final repo = _MockRepo();
    var call = 0;
    var failing = true;
    when(() => repo.detail(any(), errorMessage: any(named: 'errorMessage')))
        .thenAnswer((_) async {
      call++;
      if (failing) throw const AppointmentException('nope');
      return _appointment();
    });

    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();

    // Absent-row and unauthorized-row share this copy on purpose: the RPC refuses
    // both identically so appointment ids cannot be probed for existence.
    expect(find.text('Couldn’t open this appointment'), findsOneWidget);
    expect(call, 1);

    failing = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(call, 2);
    expect(find.text('Cancel appointment'), findsOneWidget);
  });
}
