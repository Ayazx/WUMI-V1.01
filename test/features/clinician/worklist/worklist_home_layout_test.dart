// ════════════════════════════════════════════════════════════════════════════
// CLINICIAN WORKLIST HOME — the whole body, at the real device box, both modes
// ════════════════════════════════════════════════════════════════════════════
// Covers two 07-UAT findings on the doctor Home:
//
// **F5** (dark-only 16 px overflow on the "Draft encounters" stat tile) — the
//   whole body is rendered at 411.43 x 914.29 (1080x2400 @ 2.625, the founder's
//   emulator) in LIGHT and DARK at three text scales, and every framework error
//   is drained and asserted empty. It does NOT reproduce. See
//   `worklist_stat_tile_layout_test.dart` for the 48-case sweep of the stat row
//   itself plus the positive control that proves the needle can fire. F5 is
//   therefore recorded here as UNREPRODUCED, not as fixed.
//
// **F10** ("Today's patients: 0" while the list beneath showed booked
//   appointments) — adjudicated against the LIVE `pg_proc` body of
//   `public.api_get_clinician_worklist` (migration …0072): `today_patients` is
//   `DISTINCT ON (e.patient_id)` over `public.encounters` where
//   `recorded_by = auth.uid()` and `period_start` falls in the clinic-local
//   (Asia/Karachi) day. It never reads `public.appointments`. On 2026-09-07 the
//   seed doctor had 3 booked appointments today and 0 encounters today, so the
//   0 was ARITHMETICALLY CORRECT and the LABEL was the defect. The copy now says
//   what the number is, and the assertions below pin that — including the
//   adjacency that made the old wording misleading: "Today's appointments" sits
//   directly above it.
//
// Data is the live-seed shape at the moment F10 was reported: 0 seen today,
// 1 in-progress draft, 1 STAT open order.
//
// SCOPE LIMIT, stated so it is not mistaken for coverage: `appointmentTodayProvider`
// is stubbed to `null`, so the appointments section renders its header + the
// quiet inline line rather than real `AppointmentActionRow`s. The two SECTION
// HEADERS — which are what produced the misreading — both render, and both are
// asserted. Actual appointment rows are exercised by the appointments suite.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/appointments/domain/provider_schedule.dart';
import 'package:wumi_health/features/appointments/providers/appointment_today_provider.dart';
import 'package:wumi_health/features/auth/domain/app_user.dart';
import 'package:wumi_health/features/auth/providers/auth_state_provider.dart';
import 'package:wumi_health/features/clinician/worklist/data/worklist_repository.dart';
import 'package:wumi_health/features/clinician/worklist/domain/worklist_summary.dart';
import 'package:wumi_health/features/clinician/worklist/presentation/clinician_worklist_screen.dart';
import 'package:wumi_health/features/clinician/worklist/providers/worklist_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

class _MockWorklistRepo extends Mock implements WorklistRepository {}

class _StubAuthState extends AuthState {
  _StubAuthState(this._initial);
  final AppUser? _initial;
  @override
  Future<AppUser?> build() async => _initial;
}

class _StubToday extends AppointmentToday {
  _StubToday(this._day);
  final ProviderScheduleDay? _day;
  @override
  Future<ProviderScheduleDay?> build() async => _day;
}

const _doctor = AppUser(
  id: 'd0000000-0000-0000-0000-000000000002',
  email: 'doctor@wumihealth.dev',
  role: 'doctor',
  status: 'active',
  permVersion: 1,
  requiresMfa: true,
  hasMfaVerified: true,
);

/// The projection shape the seed produced when F10 was reported: the clinician
/// has documented NOTHING today (`counts.today_patients == 0`) while holding an
/// in-progress draft and a STAT order.
final _summary = WorklistSummary.fromJson(<String, dynamic>{
  'acting_facility': '00000000-0000-0000-0000-0000000000c1',
  'acting_facility_name': 'Wumi Health Dev Clinic',
  'membership_count': 1,
  'today_patients': const <Map<String, dynamic>>[],
  'open_orders': const [
    {
      'id': 'o1',
      'encounter_id': 'e1',
      'patient_id': 'p3',
      'patient_given_name': 'Imran',
      'patient_family_name': 'Ali',
      'code_display': 'Renal function test',
      'priority': 'stat',
      'status': 'active',
      'fulfillment_actor': 'lab',
      'authored_on': '2026-09-06T08:50:00Z',
    },
  ],
  'draft_encounters': const [
    {
      'id': 'd1',
      'patient_id': 'p1',
      'patient_given_name': 'Bilal',
      'patient_family_name': 'Ahmed',
      'organization_id': '00000000-0000-0000-0000-0000000000c1',
      'class_code': 'AMB',
      'class_display': 'Outpatient',
      'period_start': '2026-09-06T07:00:00Z',
      'status': 'in-progress',
    },
  ],
  'counts': const {
    'today_patients': 0,
    'open_orders': 1,
    'draft_encounters': 1,
  },
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void device(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget host(ThemeData theme, {double scale = 1.0}) {
    final repo = _MockWorklistRepo();
    when(
      () => repo.loadWorklist(
        organizationId: any(named: 'organizationId'),
        errorMessage: any(named: 'errorMessage'),
      ),
    ).thenAnswer((_) async => _summary);

    return ProviderScope(
      overrides: [
        worklistRepositoryProvider.overrideWithValue(repo),
        authStateProvider.overrideWith(() => _StubAuthState(_doctor)),
        appointmentTodayProvider.overrideWith(() => _StubToday(null)),
      ],
      child: MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en')],
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(
              body: ClinicianWorklistScreen(
                roleLabel: 'Doctor',
                schedulePath: '/doctor/schedule',
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Object> drain(WidgetTester tester) {
    final out = <Object>[];
    for (Object? e = tester.takeException(); e != null; e = tester
        .takeException()) {
      out.add(e);
    }
    return out;
  }

  // ── F5: no layout overflow anywhere on the body, in either mode ────────────
  for (final scale in const <double>[1.0, 1.3, 1.6]) {
    for (final mode in const <String>['light', 'dark']) {
      testWidgets('home body has no layout overflow — $mode, textScale $scale', (
        tester,
      ) async {
        device(tester);
        await tester.pumpWidget(
          host(mode == 'light' ? AppTheme.light : AppTheme.dark, scale: scale),
        );
        await tester.pumpAndSettle();

        expect(drain(tester), isEmpty, reason: '$mode / textScale $scale');
      });
    }
  }

  // ── F10: the stat says what the number MEANS ──────────────────────────────
  for (final mode in const <String>['light', 'dark']) {
    testWidgets('the seen-today stat is not labelled as the day\'s book '
        '— $mode', (tester) async {
      device(tester);
      await tester.pumpWidget(
        host(mode == 'light' ? AppTheme.light : AppTheme.dark),
      );
      await tester.pumpAndSettle();

      // The number the server computed — encounters documented today, not the
      // day's bookings.
      expect(find.text('Seen today'), findsOneWidget);
      expect(find.text('Patients seen today'), findsOneWidget);

      // The old copy is gone from the WHOLE body, not just the tile: the stat
      // and the section header shared one root cause and one wording
      // (ENGINEERING.md §2 principle 8).
      expect(find.text("Today's patients"), findsNothing);

      // The adjacency that made the old wording wrong: the day's PLAN sits
      // directly above the day's WORK, so a label reading "Today's patients"
      // was read as the list above it.
      expect(find.text("Today's appointments"), findsOneWidget);
      expect(
        tester.getTopLeft(find.text("Today's appointments")).dy,
        lessThan(tester.getTopLeft(find.text('Patients seen today')).dy),
        reason: 'the appointments section must render above the seen list',
      );

      // The section's own empty line says SEEN, so a clinician with a full book
      // and no encounters yet is not told their day is empty.
      expect(find.text('No patients seen yet today'), findsWidgets);
    });
  }
}
