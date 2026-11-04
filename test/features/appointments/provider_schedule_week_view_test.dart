// ════════════════════════════════════════════════════════════════════════════
// PROVIDER SCHEDULE — the WEEK toggle: what it shows, and WHICH week it shows.
// ════════════════════════════════════════════════════════════════════════════
// Two on-device UAT findings, both on `ProviderScheduleScreen`'s Week surface.
//
// ── F8 · a CLOSED day rendered the word "Closed" over five standing patients ─
// `_WeekRow` chose between the counts and the hours-state as three EXCLUSIVE
// branches keyed on `hasPublishedHours`. A date closed by an availability
// override resolves to zero windows, so it took the "Closed" branch — while
// `bookedCount`/`arrivedCount` sat correctly populated on the very same
// summary and were never rendered. Closing a date does NOT cancel what is
// already booked (D7-01b), so "Closed" alone over five booked patients is a
// routine state and the most dangerous reading this surface can produce.
//
// ── F4 · Day and Week disagreed about which days were on screen ─────────────
// `_weekStart` was a SECOND cursor beside `_selectedDay`, assigned once — the
// first time Week was opened — and never re-anchored. Observed: the day view
// paged forward to Mon 14 Sep, then Week still listed 7–13 Sep. The fix is
// structural rather than another assignment: the week is DERIVED from
// `_selectedDay` in build, so the two views cannot hold different answers.
//
// Both rows below are REGRESSION proofs, not guards: each was driven RED by
// mutating the shipped implementation back to the pre-fix rule (F8:
// `showsCounts => hasPublishedHours`; F4: `anchorDay = todayKey`) and each
// failed with the pre-fix symptom.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/appointments/domain/appointment_time_format.dart';
import 'package:wumi_health/features/appointments/domain/provider_schedule.dart';
import 'package:wumi_health/features/appointments/presentation/provider_schedule_screen.dart';
import 'package:wumi_health/features/appointments/providers/appointment_today_provider.dart';
import 'package:wumi_health/features/appointments/providers/provider_schedule_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// The clinic's zone, not the device's — every date below is a FACILITY-local
// calendar day, and the two are ten hours apart on the UAT machine.
const String kZone = 'Asia/Karachi';

// 7 and 14 Sep 2026 are both Mondays; the founder's report is the pair of them.
final DateTime kMon7 = DateTime.utc(2026, 9, 7);
final DateTime kMon14 = DateTime.utc(2026, 9, 14);

const ScheduleTarget kTarget = ScheduleTarget(
  practitionerId: 'p1',
  organizationId: 'f1',
  facilityName: 'Wumi Dev Clinic',
);

/// A day with nothing on it — the schedule's own reads, not the week's.
ProviderScheduleDay _emptyDay(DateTime day) => ProviderScheduleDay(
  day: day,
  timezone: kZone,
  appointments: const [],
  slots: const [],
  fetchedAt: DateTime.utc(2026, 9, 6, 19),
);

/// Seven summaries for the week beginning [start].
///
/// The FIRST row of the week beginning 7 Sep is the F8 state: closed by an
/// override, no published hours, and five patients still standing on it.
List<ScheduleDaySummary> _week(DateTime start) => <ScheduleDaySummary>[
  for (var i = 0; i < 7; i++)
    () {
      final day = AppointmentTimeFormat.shiftDay(start, i);
      final isClosedWithRows = day == kMon7;
      return ScheduleDaySummary(
        day: day,
        anchor: AppointmentTimeFormat.dayStartInstant(day, kZone),
        timezone: kZone,
        bookedCount: isClosedWithRows ? 5 : 0,
        arrivedCount: 0,
        freeSlotCount: 0,
        hasPublishedHours: false,
        closedByOverride: isClosedWithRows,
        hasRowsOutsidePublishedHours: isClosedWithRows,
      );
    }(),
];

/// The live TODAY notifier, stubbed so nothing reaches Supabase and "today" is
/// a known facility-local date rather than the test machine's.
class _StubToday extends AppointmentToday {
  _StubToday(this._day);
  final DateTime _day;

  @override
  Future<ProviderScheduleDay?> build() async => _emptyDay(_day);
}

void main() {
  setUpAll(AppointmentTimeFormat.ensureInitialized);

  // Every week start the screen actually asked for, in order — the direct
  // evidence for F4, independent of what the rows happen to render.
  late List<DateTime> requestedWeeks;

  Widget host() => ProviderScope(
    overrides: [
      appointmentTodayProvider.overrideWith(() => _StubToday(kMon7)),
      scheduleTargetProvider.overrideWith((ref) async => kTarget),
      // A doctor: their own practitioner row, so the header renders no picker.
      scheduleContextProvider.overrideWith(
        (ref) async => const ScheduleContext(
          selfPractitionerId: 'p1',
          organizationId: 'f1',
          facilityName: 'Wumi Dev Clinic',
        ),
      ),
      // "We do not know" — the screen's own degraded path: no edit affordance,
      // and closure comes from the week summaries below rather than from here.
      scheduleAvailabilityProvider.overrideWith((ref) async => null),
      providerScheduleDayProvider.overrideWith(
        (ref, DateTime day) async => _emptyDay(day),
      ),
      providerScheduleWeekProvider.overrideWith((ref, DateTime start) async {
        requestedWeeks.add(start);
        return _week(start);
      }),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('en')],
      home: const ProviderScheduleScreen(),
    ),
  );

  setUp(() => requestedWeeks = <DateTime>[]);

  Future<void> openWeek(WidgetTester tester) async {
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
  }

  group('F8 · a closed day still discloses the patients standing on it', () {
    testWidgets('renders the counts AND the "Closed" state, not one or the '
        'other', (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      await openWeek(tester);

      // The row IS Mon 7 Sep, and it says BOTH things about it.
      expect(find.text('Mon, 7 Sep 2026'), findsOneWidget);
      expect(
        find.text('5 booked · 0 arrived · 0 free'),
        findsOneWidget,
        reason: 'the counts were populated all along; the render suppressed '
            'them behind hasPublishedHours',
      );
      expect(find.text('Closed'), findsWidgets);
    });

    testWidgets('a day that is merely unpublished still says so and shows no '
        'phantom bookings', (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      await openWeek(tester);

      // Tue 8 Sep: no hours, no override, nothing booked. The counts line must
      // NOT appear for it — "0 booked · 0 arrived · 0 free" would imply hours
      // exist and are simply empty, which is the inverse lie.
      expect(find.text('Tue, 8 Sep 2026'), findsOneWidget);
      expect(find.text('No hours published'), findsNWidgets(6));
      expect(find.text('0 booked · 0 arrived · 0 free'), findsNothing);
    });

    // The fix makes the closed row TALLER — counts and state word are now two
    // lines where there was one. A widget test on the default 800x600 surface
    // renders under loose constraints and cannot see a layout overflow (M-010),
    // so this row measures the real thing: 360dp, the narrowest Android phone
    // the project targets, at every stock "Font size" step.
    for (final scale in <double>[1.0, 1.15, 1.3, 1.6, 2.0]) {
      testWidgets('the two-line closed row does not overflow at 360dp, '
          'textScale $scale', (tester) async {
        tester.view.physicalSize = const Size(360, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: host(),
          ),
        );
        await tester.pumpAndSettle();
        await openWeek(tester);

        expect(tester.takeException(), isNull, reason: 'scale $scale');
        expect(find.text('5 booked · 0 arrived · 0 free'), findsOneWidget);
        expect(find.text('Closed'), findsWidgets);
      });
    }
  });

  group('F4 · Week follows the day the provider is actually looking at', () {
    testWidgets('Week opens on the week CONTAINING the paged-to day, not the '
        'week it was first opened on', (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      // 1 · Open Week once, on today's week. This is what USED to pin it.
      await openWeek(tester);
      expect(find.text('Mon, 7 Sep 2026'), findsOneWidget);
      expect(requestedWeeks, <DateTime>[kMon7]);

      // 2 · Back to Day, then page forward seven days to Mon 14 Sep.
      await tester.tap(find.text('Day'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 7; i++) {
        await tester.tap(find.byTooltip('Next day'));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Mon, 14 Sep 2026'), findsWidgets);

      // 3 · Week again. The founder's exact tap: it used to still list 7–13.
      await openWeek(tester);
      expect(
        requestedWeeks.last,
        kMon14,
        reason: 'the week must re-anchor on the selected day, not stay on the '
            'week it was first opened with',
      );
      expect(find.text('Mon, 14 Sep 2026'), findsOneWidget);
      expect(find.text('Sun, 20 Sep 2026'), findsOneWidget);
      expect(find.text('Mon, 7 Sep 2026'), findsNothing);
    });

    testWidgets('tapping a week row and coming back keeps the same week — the '
        'Week → Day → Week round trip closes', (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      // Page to 14 Sep first so the week under test is NOT today's — a round
      // trip that lands back on today's week is green against either rule.
      for (var i = 0; i < 7; i++) {
        await tester.tap(find.byTooltip('Next day'));
        await tester.pumpAndSettle();
      }
      await openWeek(tester);
      expect(requestedWeeks.last, kMon14);

      // Thu 17 Sep is in the same week; selecting it must not move the week.
      await tester.tap(find.text('Thu, 17 Sep 2026'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Thu, 17 Sep 2026'), findsWidgets);

      await openWeek(tester);
      expect(requestedWeeks.last, kMon14);
      expect(find.text('Mon, 14 Sep 2026'), findsOneWidget);
    });
  });

  group('ScheduleDaySummary — the widget-free rule behind F8', () {
    ScheduleDaySummary summary({
      required bool hasPublishedHours,
      required bool hasRowsOutsidePublishedHours,
    }) => ScheduleDaySummary(
      day: kMon7,
      anchor: AppointmentTimeFormat.dayStartInstant(kMon7, kZone),
      timezone: kZone,
      bookedCount: 5,
      arrivedCount: 0,
      freeSlotCount: 0,
      hasPublishedHours: hasPublishedHours,
      closedByOverride: true,
      hasRowsOutsidePublishedHours: hasRowsOutsidePublishedHours,
    );

    test('a CLOSED day carrying standing appointments shows its counts', () {
      expect(
        summary(
          hasPublishedHours: false,
          hasRowsOutsidePublishedHours: true,
        ).showsCounts,
        isTrue,
      );
    });

    test('a closed day with nothing on it does not', () {
      expect(
        summary(
          hasPublishedHours: false,
          hasRowsOutsidePublishedHours: false,
        ).showsCounts,
        isFalse,
      );
    });

    test('a day with published hours always does', () {
      expect(
        summary(
          hasPublishedHours: true,
          hasRowsOutsidePublishedHours: false,
        ).showsCounts,
        isTrue,
      );
    });

    test('the default is the conservative one, so a caller that has not been '
        'taught the field cannot claim standing rows', () {
      final bare = ScheduleDaySummary(
        day: kMon7,
        anchor: AppointmentTimeFormat.dayStartInstant(kMon7, kZone),
        timezone: kZone,
        bookedCount: 0,
        arrivedCount: 0,
        freeSlotCount: 0,
        hasPublishedHours: false,
      );
      expect(bare.hasRowsOutsidePublishedHours, isFalse);
      expect(bare.showsCounts, isFalse);
    });
  });
}
