import 'package:wumi_health/core/notifications/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/appointments/data/appointment_repository.dart';
import 'package:wumi_health/features/appointments/data/availability_repository.dart';
import 'package:wumi_health/features/appointments/domain/appointment.dart';
import 'package:wumi_health/features/appointments/domain/appointment_status.dart';
import 'package:wumi_health/features/appointments/domain/availability_template.dart';
import 'package:wumi_health/features/appointments/presentation/appointment_detail_screen.dart';
import 'package:wumi_health/features/appointments/presentation/manage_availability_screen.dart';
import 'package:wumi_health/features/appointments/presentation/widgets/lifecycle_actions.dart';
import 'package:wumi_health/features/appointments/providers/appointment_today_provider.dart';
import 'package:wumi_health/features/appointments/providers/manage_availability_provider.dart';
import 'package:wumi_health/features/appointments/providers/provider_schedule_provider.dart';
import 'package:wumi_health/features/auth/domain/app_user.dart';
import 'package:wumi_health/features/auth/providers/auth_state_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// F2 — the close-with-bookings advisory UNDER-REPORTED how many patients a
// closure would affect, and it is the one number that surface exists to state.
//
// ## The defect, and why nothing in this repo could see it
//
// Measured on-device 2026-09-06: open the availability editor, toggle Monday
// closed, and the amber card said **"2 appointments"**. Back out, cancel the
// 9:00 in-app (the schedule's own stat card correctly dropped to 1 Booked, and
// the database agreed), re-open the editor — and the card still said **2**. A
// COLD LAUNCH read it correctly, which is exactly what rules out "the snapshot
// is taken when the screen opens" and points at a cache that outlives the
// screen and that no appointment write ever drops.
//
// `availabilityEditor` is autoDispose, so on its face it cannot outlive the
// editor. It does, because `scheduleAvailability` watches the SAME family entry
// (`provider_schedule_provider.dart:62`) and the Schedule tab is a
// `StatefulShellRoute.indexedStack` branch (`app_router.dart:729`) whose
// IndexedStack keeps that screen mounted for the rest of the process. Every
// test in this repo mounts ONE screen, so the keeper never exists and the entry
// always looks freshly read — which is why a green suite sat over this for a
// whole phase. The host below reproduces the keeper deliberately.
//
// ## What each row DISCRIMINATES (M-025)
//
//  * The count is re-read on ENTRY — not merely "some read happened": the
//    advisory's rendered COPY is asserted, so an implementation that re-reads
//    and then keeps painting the stale snapshot still goes red.
//  * Every writer that moves a row ACROSS the counted `('booked','arrived')`
//    boundary (`…0124:225`) drops the cache — cancel on the PATIENT rail and
//    no-show on the STAFF rail, which is the M-006 half the first fix missed.
//  * `arrive` does NOT drop it, asserted as a `verifyNever`-shaped negative:
//    `…0119:846` maps `booked`|`arrived` → `arrived`, so the count provably
//    cannot move and spending an RPC per arrival would be waste. The exclusion
//    is a CHECK here rather than a sentence in a doc comment.

class _MockAvailability extends Mock implements AvailabilityRepository {}

class _MockAppointments extends Mock implements AppointmentRepository {}

class _StubAuthState extends AuthState {
  _StubAuthState(this._initial);
  final AppUser? _initial;
  @override
  Future<AppUser?> build() async => _initial;
}

const _doctor = AppUser(
  id: 'uid-doctor',
  email: 'doctor@wumihealth.dev',
  role: 'doctor',
  status: 'active',
  permVersion: 1,
  requiresMfa: false,
  hasMfaVerified: false,
);

/// 2026-08-03 and 2026-08-10 are both MONDAYS (`date -d … +%A`, verified rather
/// than assumed — `CalendarDate.postgresWeekday` is `DateTime.weekday % 7`, so
/// Monday is 1 and an off-by-one here would silently test Sunday).
const _monday1 = '2026-08-03';
const _monday2 = '2026-08-10';

/// The payload shape `api_get_availability_editor` (`…0124`) actually emits:
/// wall times as `HH:mm` TEXT, dates as `yyyy-MM-dd` TEXT. Monday is the only
/// open weekday, so toggling its switch is the whole close-with-bookings case.
Map<String, dynamic> _payload(Map<String, dynamic> bookedByDate) =>
    <String, dynamic>{
      'can_edit': true,
      'can_grant_delegate': true,
      'practitioner_label': 'Dev Doctor',
      'timezone': 'Asia/Karachi',
      'today': '2026-07-28',
      'weekly': <Map<String, dynamic>>[
        {
          'id': 'rule-mon',
          'weekday': 1,
          'starts_at_local': '09:00',
          'ends_at_local': '13:00',
          'slot_minutes': 30,
          'effective_from': '2026-01-01',
          'effective_to': null,
          'active': true,
        },
      ],
      'overrides': const <Map<String, dynamic>>[],
      'delegates': const <Map<String, dynamic>>[],
      'booked_by_date': bookedByDate,
    };

/// TWO standing appointments on Mondays, then ONE — the device's own sequence,
/// where the second read is what a cancel leaves behind.
const _twoOnMondays = <String, dynamic>{_monday1: 1, _monday2: 1};
const _oneOnMonday = <String, dynamic>{_monday2: 1};

Appointment _appointment({
  AppointmentStatus status = AppointmentStatus.booked,
}) => Appointment(
  id: 'appt-1',
  patientId: 'p1',
  organizationId: 'org-1',
  practitionerId: 'prac-1',
  status: status,
  startTime: DateTime.utc(2026, 8, 3, 4),
  endTime: DateTime.utc(2026, 8, 3, 4, 30),
  timezone: 'Asia/Karachi',
  description: 'Follow-up visit',
  isOverbook: false,
  bookedByUid: 'uid-patient',
);

void main() {
  setUpAll(() {
    registerFallbackValue(_appointment());
  });

  /// Stands in for `ProviderScheduleScreen`, which watches
  /// `scheduleAvailability` for its "Manage availability" affordance and its
  /// closed-day rows. THIS is the keeper: without a listener on the family
  /// entry, autoDispose collapses it the moment the editor pops and every open
  /// looks fresh — the reason the real defect is invisible to a single-screen
  /// test.
  Widget scheduleKeeper() => Consumer(
    builder: (context, ref, _) {
      final snapshot = ref.watch(scheduleAvailabilityProvider).value;
      return Text('KEEPER:${snapshot?.canEdit ?? false}');
    },
  );

  /// Counts the reads and hands back a DIFFERENT answer each time, because
  /// "was it re-read" and "did the screen use the re-read answer" are two
  /// claims and only the second is the defect.
  ({_MockAvailability repo, int Function() reads}) availabilityReturning(
    List<Map<String, dynamic>> payloads,
  ) {
    final repo = _MockAvailability();
    var reads = 0;
    when(
      () => repo.editorSnapshot(
        practitionerId: any(named: 'practitionerId'),
        organizationId: any(named: 'organizationId'),
        errorMessage: any(named: 'errorMessage'),
      ),
    ).thenAnswer((_) async {
      final index = reads < payloads.length ? reads : payloads.length - 1;
      reads++;
      return AvailabilityEditorSnapshot.fromJson(_payload(payloads[index]));
    });
    return (repo: repo, reads: () => reads);
  }

  Widget host({
    required AvailabilityRepository availability,
    AppointmentRepository? appointments,
    required Widget home,
  }) {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => Scaffold(body: home)),
        GoRoute(
          path: RouteNames.clinicianManageAvailability,
          builder: (_, state) => ManageAvailabilityScreen(
            practitionerId:
                state.pathParameters['practitionerId'] ??
                kAvailabilitySelfSentinel,
          ),
        ),
      ],
    );
    return ProviderScope(
      // Riverpod 3 auto-retries a failed provider; under pumpAndSettle that
      // heals a failure before it can be observed. Off for determinism.
      retry: (_, __) => null,
      overrides: [
        availabilityRepositoryProvider.overrideWithValue(availability),
        notificationServiceProvider.overrideWithValue(
          NotificationService(currentOwner: () => 'fixture-patient'),
        ),
        if (appointments != null)
          appointmentRepositoryProvider.overrideWithValue(appointments),
        scheduleContextProvider.overrideWith(
          (ref) async => const ScheduleContext(
            selfPractitionerId: 'prac-1',
            organizationId: 'org-1',
            facilityName: 'Wumi Clinic',
          ),
        ),
        authStateProvider.overrideWith(() => _StubAuthState(_doctor)),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        routerConfig: router,
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 1. ENTRY — the editor opens on a CURRENT count, not on the cache
  // ══════════════════════════════════════════════════════════════════════════
  group('the editor re-reads its counts on entry', () {
    testWidgets(
      'a pinned family entry does NOT survive into a second open: the advisory '
      'states the count the SERVER now holds, not the one it opened on',
      (tester) async {
        final availability = availabilityReturning([
          _twoOnMondays,
          _oneOnMonday,
        ]);

        await tester.pumpWidget(
          host(
            availability: availability.repo,
            home: Builder(
              builder: (context) => Column(
                children: [
                  scheduleKeeper(),
                  TextButton(
                    onPressed: () => context.push(
                      RouteNames.clinicianManageAvailabilityPath(
                        kAvailabilitySelfSentinel,
                      ),
                    ),
                    child: const Text('OPEN EDITOR'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // The keeper alone has read once and is holding the entry alive — the
        // production state after any visit to the Schedule tab.
        expect(availability.reads(), 1);
        expect(find.text('KEEPER:true'), findsOneWidget);

        await tester.tap(find.text('OPEN EDITOR'));
        await tester.pumpAndSettle();

        // RED before the fix: the screen watched the pinned entry and never
        // asked the server again, so this stayed at 1 for the process lifetime.
        expect(
          availability.reads(),
          2,
          reason: 'opening the editor must re-read the counted appointments',
        );

        // …and the number the clinician actually sees is the fresh one. Close
        // Monday — the only open weekday, so its switch is the whole case.
        await tester.tap(
          find.descendant(
            of: find.bySemanticsLabel('Monday'),
            matching: find.byType(Switch),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            '1 appointment is already booked in the hours you just closed.',
          ),
          findsOneWidget,
        );
        // The stale figure, stated in the plural copy. Asserting its ABSENCE is
        // what makes this a test of the NUMBER rather than of the card.
        expect(
          find.text(
            '2 appointments are already booked in the hours you just closed.',
          ),
          findsNothing,
        );
      },
    );
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 2. WRITERS — every write that crosses the counted boundary drops the cache
  // ══════════════════════════════════════════════════════════════════════════
  group('an appointment write invalidates the editor snapshot', () {
    testWidgets('CANCEL on the patient rail (…0119:408 → cancelled)', (
      tester,
    ) async {
      final availability = availabilityReturning([
        _twoOnMondays,
        _oneOnMonday,
      ]);
      final appointments = _MockAppointments();
      when(
        () => appointments.detail(
          any(),
          errorMessage: any(named: 'errorMessage'),
        ),
      ).thenAnswer((_) async => _appointment());
      when(
        () => appointments.cancel(
          any(),
          reason: any(named: 'reason'),
          errorMessage: any(named: 'errorMessage'),
        ),
      ).thenAnswer((_) async => const AppointmentCancelResult(cancelled: true));

      await tester.pumpWidget(
        host(
          availability: availability.repo,
          appointments: appointments,
          home: Column(
            children: [
              scheduleKeeper(),
              const Expanded(
                child: AppointmentDetailScreen(
                  appointmentId: 'appt-1',
                  rail: AppointmentDetailRail.patient,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(availability.reads(), 1);

      await tester.tap(find.text('Cancel appointment'));
      await tester.pumpAndSettle();
      // The sheet's destructive button carries the same label; the LAST match
      // is the sheet's.
      await tester.tap(find.text('Cancel appointment').last);
      await tester.pumpAndSettle();

      verify(
        () => appointments.cancel(
          'appt-1',
          reason: any(named: 'reason'),
          errorMessage: any(named: 'errorMessage'),
        ),
      ).called(1);
      // RED before the fix: `_confirmCancel` invalidated the detail and the
      // patient rails and left the editor's count exactly as it was.
      expect(
        availability.reads(),
        2,
        reason: 'a cancel removes a row from the counted set',
      );
    });

    testWidgets('NO-SHOW on the staff rail (…0119:972 → noshow)', (
      tester,
    ) async {
      final availability = availabilityReturning([
        _twoOnMondays,
        _oneOnMonday,
      ]);
      final appointments = _MockAppointments();
      when(
        () => appointments.markNoShow(
          any(),
          errorMessage: any(named: 'errorMessage'),
        ),
      ).thenAnswer((_) async => const AppointmentNoShowResult(marked: true));

      await tester.pumpWidget(
        host(
          availability: availability.repo,
          appointments: appointments,
          home: Column(
            children: [
              scheduleKeeper(),
              LifecycleActions(appointment: _appointment()),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(availability.reads(), 1);

      await tester.tap(find.text('Mark no-show'));
      await tester.pumpAndSettle();
      // The confirm sheet's own button repeats the label.
      await tester.tap(find.text('Mark no-show').last);
      await tester.pumpAndSettle();

      verify(
        () => appointments.markNoShow(
          'appt-1',
          errorMessage: any(named: 'errorMessage'),
        ),
      ).called(1);
      // The M-006 half. This widget has THREE hosts (the staff detail rail, a
      // schedule row, the worklist), so the invalidation lives here rather than
      // in `onChanged` — which is each host's own knowledge and would have
      // fixed exactly the one host that got reported.
      expect(
        availability.reads(),
        2,
        reason: 'a no-show removes a row from the counted set',
      );
    });

    testWidgets(
      'ARRIVE does not — booked|arrived → arrived stays INSIDE the counted set',
      (tester) async {
        final availability = availabilityReturning([_twoOnMondays]);
        final appointments = _MockAppointments();
        when(
          () => appointments.arrive(
            any(),
            errorMessage: any(named: 'errorMessage'),
          ),
        ).thenAnswer(
          (_) async => const AppointmentArriveResult(
            arrived: true,
            status: 'arrived',
          ),
        );

        await tester.pumpWidget(
          host(
            availability: availability.repo,
            appointments: appointments,
            home: Column(
              children: [
                scheduleKeeper(),
                LifecycleActions(appointment: _appointment()),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(availability.reads(), 1);

        await tester.tap(find.text('Mark arrived'));
        await tester.pumpAndSettle();

        verify(
          () => appointments.arrive(
            'appt-1',
            errorMessage: any(named: 'errorMessage'),
          ),
        ).called(1);
        // The exclusion, MEASURED. `…0119:846` writes `arrived` over
        // `booked`|`arrived`, both of which `…0124:225` counts, so the number
        // cannot have moved — and a guard that only ever asserts the positive
        // direction is how a "deliberately not done" claim rots into a bug.
        expect(
          availability.reads(),
          1,
          reason: 'an arrival cannot change a count over (booked, arrived)',
        );
      },
    );
  });
}
