import 'package:wumi_health/core/notifications/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/inline_banner.dart';
import 'package:wumi_health/features/appointments/data/appointment_repository.dart';
import 'package:wumi_health/features/appointments/data/availability_repository.dart';
import 'package:wumi_health/features/appointments/domain/appointment.dart';
import 'package:wumi_health/features/appointments/domain/appointment_reminder.dart';
import 'package:wumi_health/features/appointments/domain/appointment_status.dart';
import 'package:wumi_health/features/appointments/domain/appointment_time_format.dart';
import 'package:wumi_health/features/appointments/domain/availability_template.dart';
import 'package:wumi_health/features/appointments/domain/free_slot.dart';
import 'package:wumi_health/features/appointments/domain/provider_search.dart';
import 'package:wumi_health/features/appointments/presentation/appointment_detail_screen.dart';
import 'package:wumi_health/features/appointments/presentation/book_appointment_screen.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Plan 07-12 — the booking flow (UI-SPEC surfaces 3-7) at the REAL TAP layer.
// ═══════════════════════════════════════════════════════════════════════════
// M-010 is why these are tap tests rather than render tests: a green suite over
// an untapped screen is an UNVERIFIED screen. Every case below drives the same
// affordance a thumb does — a segment, a result row, a date square, a time chip,
// the sheet's button, a recovery row — and asserts the ARGUMENT the repository
// received, never merely that something was called.
//
// M-045 is why the booking cases assert against `repo.bookCalls`: a server-tested
// RPC with no client call site is an unbuilt feature that reads as done. This
// file is the evidence that `api_book_appointment` now has a real one.
//
// The fakes are HAND-WRITTEN rather than mocktail mocks, deliberately: the whole
// point of most assertions is WHICH arguments arrived, and a recorded call list
// says that directly.

class _FakeAvailability implements AvailabilityRepository {
  _FakeAvailability({
    this.results = const [],
    this.horizonDaysData = const [],
    this.subjects = const [],
    this.searchThrows,
    this.subjectsThrow = false,
  });

  List<ProviderSearchResult> results;
  List<DaySlots> horizonDaysData;
  List<BookingSubject> subjects;
  Object? searchThrows;
  bool subjectsThrow;

  /// Every committed search, in order. The discovery assertions read this.
  final List<
      ({
        ProviderSearchMode mode,
        String query,
        String? specialtyCode,
        String? organizationId,
      })> searchCalls = [];

  @override
  Future<List<ProviderSearchResult>> search({
    required ProviderSearchMode mode,
    required String query,
    String? specialtyCode,
    String? organizationId,
    String? errorMessage,
    String Function(String reason)? reasonMessage,
  }) async {
    searchCalls.add((
      mode: mode,
      query: query,
      specialtyCode: specialtyCode,
      organizationId: organizationId,
    ));
    if (searchThrows != null) throw searchThrows!;
    return results;
  }

  @override
  Future<List<DaySlots>> horizon({
    required String practitionerId,
    required String organizationId,
    DateTime? now,
    String? errorMessage,
  }) async =>
      horizonDaysData;

  @override
  Future<List<FreeSlot>> slotsForDay({
    required String practitionerId,
    required String organizationId,
    required DateTime date,
    String? errorMessage,
  }) async =>
      const [];

  @override
  Future<List<BookingSubject>> bookingSubjects({String? errorMessage}) async {
    if (subjectsThrow) throw const AvailabilityException('nope');
    return subjects;
  }

  // ── The 07-14 availability-editor seam ────────────────────────────────────
  // Recorded, not silently swallowed: a fake that returned a plausible value
  // here would let a screen that called the WRONG editor RPC pass. These cases
  // are exercised by `manage_availability_provider_test.dart`, which owns them;
  // this fake only has to keep the interface honest.

  @override
  Future<AvailabilityEditorSnapshot> editorSnapshot({
    required String practitionerId,
    required String organizationId,
    String? errorMessage,
  }) async =>
      throw UnimplementedError('editorSnapshot is not part of the booking flow');

  @override
  Future<void> upsertRule({
    required String practitionerId,
    required String organizationId,
    required int weekday,
    required WallTime start,
    required WallTime end,
    required int slotMinutes,
    bool active = true,
    String? ruleId,
    String? errorMessage,
  }) async =>
      throw UnimplementedError('upsertRule is not part of the booking flow');

  @override
  Future<void> setOverride({
    required String practitionerId,
    required String organizationId,
    required CalendarDate date,
    required String kind,
    WallTime? start,
    WallTime? end,
    int? slotMinutes,
    String? reason,
    String? errorMessage,
  }) async =>
      throw UnimplementedError('setOverride is not part of the booking flow');

  @override
  Future<void> setDelegate({
    required String practitionerId,
    required String delegateUserId,
    required bool active,
    String? errorMessage,
  }) async =>
      throw UnimplementedError('setDelegate is not part of the booking flow');

  @override
  Future<List<DelegateCandidate>> searchStaff({
    required String query,
    String? errorMessage,
    String Function(String reason)? reasonMessage,
  }) async =>
      throw UnimplementedError('searchStaff is not part of the booking flow');
}

class _FakeAppointments implements AppointmentRepository {
  _FakeAppointments({
    this.mine = const [],
    this.mineThrows = false,
    this.bookResults = const [],
    this.rescheduleResults = const [],
    this.detailResults = const [],
  });

  List<Appointment> mine;
  bool mineThrows;

  /// Consumed in order, so a slot_taken can be followed by a success.
  List<BookingResult> bookResults;
  List<AppointmentRescheduleResult> rescheduleResults;

  /// The DETAIL read, also consumed in order — so the ORIGINAL row can answer
  /// `booked` before a move and `cancelled`/`'rescheduled'` after it, which is
  /// exactly what `api_reschedule_appointment` leaves on that id. The last entry
  /// is sticky: a re-read past the end gets the row's SETTLED state, never a
  /// wrap back to a status the server has already left.
  ///
  /// EMPTY by default, which keeps the seam UNIMPLEMENTED for every case that
  /// must never reach it — see the throw below.
  List<Appointment> detailResults;

  final List<
      ({
        String patientId,
        String practitionerId,
        String organizationId,
        DateTime start,
        DateTime end,
        bool isOverbook,
        String? overbookReason,
      })> bookCalls = [];

  final List<({String appointmentId, DateTime start, DateTime end})>
      rescheduleCalls = [];

  /// Every detail read, in order. This is the list that says whether a screen
  /// RE-READ a row or merely re-rendered the copy it was already holding — the
  /// two are indistinguishable from a widget tree alone.
  final List<String> detailCalls = [];

  @override
  Future<List<Appointment>> listMine({String? errorMessage}) async {
    if (mineThrows) throw const AppointmentException('offline');
    return mine;
  }

  @override
  Future<BookingResult> book({
    required String patientId,
    required String practitionerId,
    required String organizationId,
    required DateTime start,
    required DateTime end,
    String? description,
    bool isOverbook = false,
    String? overbookReason,
    String? errorMessage,
  }) async {
    bookCalls.add((
      patientId: patientId,
      practitionerId: practitionerId,
      organizationId: organizationId,
      start: start,
      end: end,
      isOverbook: isOverbook,
      overbookReason: overbookReason,
    ));
    return bookResults.length >= bookCalls.length
        ? bookResults[bookCalls.length - 1]
        : const BookingResult(booked: true, id: 'new-appt');
  }

  @override
  Future<AppointmentRescheduleResult> reschedule({
    required String appointmentId,
    required DateTime newStart,
    required DateTime newEnd,
    bool isOverbook = false,
    String? overbookReason,
    String? errorMessage,
  }) async {
    rescheduleCalls.add(
      (appointmentId: appointmentId, start: newStart, end: newEnd),
    );
    return rescheduleResults.length >= rescheduleCalls.length
        ? rescheduleResults[rescheduleCalls.length - 1]
        : const AppointmentRescheduleResult(rescheduled: true);
  }

  @override
  Future<Map<String, AppointmentLabel>> labels(
    List<String> appointmentIds, {
    String? errorMessage,
  }) async =>
      const {};

  // The DF-114 staff label read (`…0123`). Answers with an EMPTY map rather
  // than throwing, because that is what the SERVER returns to a patient caller
  // — this suite drives the patient booking flow, and the RPC has no patient
  // limb at all. A throw here would be a fixture inventing a failure mode the
  // real function does not have.
  @override
  Future<Map<String, String>> patientLabels(
    List<String> appointmentIds, {
    String? errorMessage,
  }) async =>
      const {};

  @override
  Future<Appointment> detail(String id, {String? errorMessage}) async {
    detailCalls.add(id);
    // Unconfigured, this is still the seam the patient booking flow must never
    // reach on its own — a fake that answered here would hide that. It answers
    // only for the cases that mount a REAL detail screen underneath the flow.
    if (detailResults.isEmpty) throw UnimplementedError();
    return detailResults.length >= detailCalls.length
        ? detailResults[detailCalls.length - 1]
        : detailResults.last;
  }

  // ── Reminder preferences (07-15). The READ is genuinely reachable from this
  //    flow: booking invalidates `patientAppointmentsProvider`, whose rebuild
  //    fires the device re-sync, which asks for the lead times. It answers with
  //    the D7-23 defaults — the same thing the real repository returns for an
  //    account with no `reminder_preferences` row. The WRITE is not reachable
  //    from the booking flow, so it throws rather than returning a plausible
  //    success (the convention this file already states below).
  @override
  Future<List<int>> reminderLeadMinutes({String? errorMessage}) async =>
      kDefaultReminderLeads;

  @override
  Future<ReminderPreferencesResult> setReminderLeadMinutes(
    List<int> leadMinutes, {
    String? errorMessage,
  }) async =>
      throw UnimplementedError();

  @override
  Future<AppointmentCancelResult> cancel(
    String appointmentId, {
    String? reason,
    String? errorMessage,
  }) async =>
      throw UnimplementedError();

  // ── The provider-side seam 07-13 added. Unreachable from the PATIENT booking
  //    flow under test here, so each one throws rather than returning a
  //    plausible empty: a fake that answers a call the screen must never make
  //    would hide exactly the bug worth catching.
  @override
  Future<ProviderScheduleRange> providerSchedule({
    required String practitionerId,
    required String organizationId,
    DateTime? from,
    DateTime? to,
    String? errorMessage,
  }) async =>
      throw UnimplementedError();

  @override
  Future<AppointmentArriveResult> arrive(
    String appointmentId, {
    String? errorMessage,
  }) async =>
      throw UnimplementedError();

  @override
  Future<AppointmentNoShowResult> markNoShow(
    String appointmentId, {
    String? errorMessage,
  }) async =>
      throw UnimplementedError();
}

const String kZone = 'Asia/Karachi';
late tz.Location _karachi;

/// A slot at [hour]:[minute] KARACHI WALL TIME on [dayOffset] days from now.
///
/// Built through the tz database rather than by adding a hard-coded "+5" to a
/// UTC instant: Pakistan is UTC+5 today but observed DST in 2002 and 2008-09, so
/// an offset is not a zone (Time contract § 3 rule 2). It also means the
/// part-of-day grouping under test is exercised against a REAL zone conversion.
FreeSlot _slot(
  int dayOffset,
  int hour,
  int minute, {
  bool taken = false,
  int minutes = 30,
}) {
  final base = tz.TZDateTime.now(_karachi).add(Duration(days: dayOffset));
  final start = tz.TZDateTime(
    _karachi,
    base.year,
    base.month,
    base.day,
    hour,
    minute,
  );
  return FreeSlot(
    start: start.toUtc(),
    end: start.add(Duration(minutes: minutes)).toUtc(),
    timezone: kZone,
    slotMinutes: minutes,
    taken: taken,
  );
}

/// A 30-minute slot starting at an explicit INSTANT, for the cases that must be
/// past-or-future relative to the real clock rather than at a fixed wall time.
FreeSlot _slotAt(DateTime instantUtc) => FreeSlot(
      start: instantUtc.toUtc(),
      end: instantUtc.toUtc().add(const Duration(minutes: 30)),
      timezone: kZone,
      slotMinutes: 30,
      taken: false,
    );

DateTime _dayKeyFor(int dayOffset) {
  final base = tz.TZDateTime.now(_karachi).add(Duration(days: dayOffset));
  return DateTime.utc(base.year, base.month, base.day);
}

DaySlots _day(int dayOffset, List<FreeSlot> slots) =>
    DaySlots(day: _dayKeyFor(dayOffset), slots: slots);

const _provider = ProviderResult(
  practitionerId: 'pr-1',
  label: 'Ayesha Khan',
  specialties: ['Pediatrics'],
  organizations: [FacilityRef(id: 'org-1', name: 'Wumi Dev Clinic')],
  takingAppointments: true,
);

const _self = BookingSubject(patientId: 'pat-self', isSelf: true, label: 'Omar');
const _dependent = BookingSubject(
  patientId: 'pat-child',
  isSelf: false,
  label: 'Ayesha',
  relationship: 'child',
);

void main() {
  setUpAll(() {
    AppointmentTimeFormat.ensureInitialized();
    _karachi = tz.getLocation(kZone);
  });

  Widget host(
    _FakeAvailability availability,
    _FakeAppointments appointments, {
    String? rescheduleOf,
  }) =>
      ProviderScope(
        // Riverpod 3 auto-retries a failed provider, which under pumpAndSettle
        // heals the failure before the error branch can be observed. Off for
        // determinism; the branch under test is unchanged (07-11's precedent).
        retry: (_, _) => null,
        overrides: [
          availabilityRepositoryProvider.overrideWithValue(availability),
          notificationServiceProvider.overrideWithValue(NotificationService()),
          appointmentRepositoryProvider.overrideWithValue(appointments),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: BookAppointmentScreen(rescheduleOf: rescheduleOf),
        ),
      );

  /// The REAL handoff: an [AppointmentDetailScreen] for [appointmentId] with the
  /// booking route mounting the REAL [BookAppointmentScreen], so `Reschedule`
  /// pushes the flow the way the app does rather than a stub.
  ///
  /// [host] above cannot express DF-131 at all: with the booking screen alone on
  /// the stack there is no screen UNDERNEATH to be left holding a pre-move
  /// snapshot, and `_finish`'s second `pop` never even runs.
  Widget hostFromDetail(
    _FakeAvailability availability,
    _FakeAppointments appointments, {
    required String appointmentId,
  }) {
    final router = GoRouter(
      initialLocation: RouteNames.patientAppointmentDetailPath(appointmentId),
      routes: [
        // The literal `/book` sibling is registered FIRST, exactly as the app
        // registers it — `:id` would otherwise swallow it.
        GoRoute(
          path: RouteNames.patientAppointmentBook,
          builder: (_, state) => BookAppointmentScreen(
            rescheduleOf: state.uri.queryParameters['rescheduleOf'],
          ),
        ),
        GoRoute(
          path: RouteNames.patientAppointmentDetail,
          builder: (_, state) => AppointmentDetailScreen(
            appointmentId: state.pathParameters['id'] ?? '',
          ),
        ),
      ],
    );
    return ProviderScope(
      retry: (_, _) => null,
      overrides: [
        availabilityRepositoryProvider.overrideWithValue(availability),
        notificationServiceProvider.overrideWithValue(NotificationService()),
          appointmentRepositoryProvider.overrideWithValue(appointments),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        routerConfig: router,
      ),
    );
  }

  /// Walks discovery → the time step by tapping the doctor row, exactly as a
  /// patient does. Nothing here jumps a step.
  Future<void> reachTimeStep(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ayesha Khan'));
    await tester.pumpAndSettle();
  }

  /// Resolved from a DESCENDANT of `MaterialApp`, never from the `MaterialApp`
  /// element itself: `MaterialApp` is what CREATES the `Localizations` widget, so
  /// looking it up at that element finds nothing and returns null.
  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(Scaffold).first))!;

  /// The EXACT text a chip renders for [slot], obtained from the production
  /// formatter rather than re-implemented here.
  ///
  /// This matters because the suite runs on machines that are NOT in
  /// `Asia/Karachi`, where the cross-zone rule correctly appends the zone suffix
  /// ("9:00–9:30 AM PKT"). Hard-coding the bare label would make these tests
  /// pass or fail on the RUNNER'S location rather than on the behaviour under
  /// test — and the behaviour under test here is WHICH slot is offered, not how
  /// a time is formatted (07-11 proves the formatter in two zones nine hours
  /// apart, which is where that claim belongs).
  String labelOf(WidgetTester tester, FreeSlot slot) =>
      AppointmentTimeFormat.rangeWithZone(
        l10nOf(tester),
        slot.start,
        slot.end,
        slot.timezone,
      );

  /// The exact text a recovery-card alternative row renders.
  String altLabelOf(WidgetTester tester, FreeSlot slot) {
    final l10n = l10nOf(tester);
    return l10n.bookSlotTakenAlternative(
      AppointmentTimeFormat.shortDay(
        l10n,
        slot.start,
        slot.timezone,
        nowUtc: DateTime.now().toUtc(),
      ),
      labelOf(tester, slot),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Surface 3 — discovery
  // ══════════════════════════════════════════════════════════════════════════

  testWidgets(
    'the founder-approved SEGMENTED control renders all three paths with '
    'specialty selected by default',
    (tester) async {
      final availability = _FakeAvailability(results: const []);
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      expect(find.text('By specialty'), findsOneWidget);
      expect(find.text('By doctor'), findsOneWidget);
      expect(find.text('By clinic'), findsOneWidget);
      // The very first RPC proves the DEFAULT rather than the rendered chrome.
      expect(availability.searchCalls.first.mode, ProviderSearchMode.specialty);
    },
  );

  testWidgets(
    'tapping a specialty NARROWS to its doctors — the next search carries that '
    'specialty CODE, which is what makes the alias path lead anywhere',
    (tester) async {
      final availability = _FakeAvailability(
        results: const [
          SpecialtyResult(
            code: 'pediatrics',
            display: 'Pediatrics',
            doctorCount: 1,
            aliasHint: 'child specialist',
          ),
        ],
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      // The D7-40 alias sub-line is on the row the patient actually reads.
      expect(find.text('also called child specialist'), findsOneWidget);

      await tester.tap(find.text('Pediatrics'));
      await tester.pumpAndSettle();

      final last = availability.searchCalls.last;
      expect(last.mode, ProviderSearchMode.provider);
      expect(last.specialtyCode, 'pediatrics');
    },
  );

  testWidgets(
    'a bookable specialty that NO doctor publishes hours for gets its own '
    'honest empty, naming the specialty — not a generic "nothing here"',
    (tester) async {
      final availability = _FakeAvailability(
        results: const [
          SpecialtyResult(code: 'cardiology', display: 'Cardiology', doctorCount: 0),
        ],
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      availability.results = const [];
      await tester.tap(find.text('Cardiology'));
      await tester.pumpAndSettle();

      expect(
        find.text('No doctors are taking appointments in Cardiology yet.'),
        findsOneWidget,
      );
      expect(find.text('Try another specialty.'), findsOneWidget);
    },
  );

  testWidgets(
    'the no-match empty names the query AND its "Search doctors" action really '
    'switches the mode, carrying the query over',
    (tester) async {
      final availability = _FakeAvailability(results: const []);
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'zzzz');
      // The search is DEBOUNCED (the RPC charges its hourly budget before
      // matching), so the committed query only lands after the pause.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(
        find.text('No specialty matches “zzzz”. Try a doctor or clinic name instead.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Search doctors'));
      await tester.pumpAndSettle();

      final last = availability.searchCalls.last;
      expect(last.mode, ProviderSearchMode.provider);
      expect(last.query, 'zzzz');
    },
  );

  testWidgets(
    'a doctor with NO published hours is still TAPPABLE — the time step owns the '
    'empty, because a dead row explains nothing',
    (tester) async {
      final availability = _FakeAvailability(
        results: const [
          ProviderResult(
            practitionerId: 'pr-2',
            label: 'Bilal Qureshi',
            specialties: ['Cardiology'],
            organizations: [],
            takingAppointments: false,
          ),
        ],
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      expect(find.text('No open times'), findsOneWidget);
      await tester.tap(find.text('Bilal Qureshi'));
      await tester.pumpAndSettle();

      expect(
        find.text('This doctor has no open times in the next 14 days.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'the doctor row names the CLINIC — one by name, several by count, none '
    'without a stray separator (UI-SPEC surface 3)',
    (tester) async {
      final availability = _FakeAvailability(
        results: const [
          ProviderResult(
            practitionerId: 'pr-one',
            label: 'Sara Ahmed',
            specialties: ['Cardiology'],
            organizations: [FacilityRef(id: 'org-1', name: 'Wumi Dev Clinic')],
            takingAppointments: true,
          ),
          ProviderResult(
            practitionerId: 'pr-many',
            label: 'Imran Shah',
            specialties: ['Dermatology'],
            organizations: [
              FacilityRef(id: 'org-1', name: 'Wumi Dev Clinic'),
              FacilityRef(id: 'org-2', name: 'North Clinic'),
            ],
            takingAppointments: true,
          ),
          ProviderResult(
            practitionerId: 'pr-nospec',
            label: 'Hina Malik',
            specialties: [],
            organizations: [FacilityRef(id: 'org-3', name: 'City Clinic')],
            takingAppointments: true,
          ),
        ],
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      expect(find.text('Cardiology · Wumi Dev Clinic'), findsOneWidget);
      // Which clinic is not guessable with several, so the row states how many
      // and the facility picker resolves it on tap.
      expect(find.text('Dermatology · 2 clinics'), findsOneWidget);
      // No specialties recorded: the clinic stands alone rather than behind a
      // leading separator.
      expect(find.text('City Clinic'), findsOneWidget);
      // No row ends in the separator.
      expect(find.textContaining(RegExp(r'·\s*$')), findsNothing);
    },
  );

  testWidgets(
    'a doctor whose only facility carries a BLANK name shows no clinic part '
    'and no trailing separator',
    (tester) async {
      // `_chooseProvider` constructs `FacilityRef(id: '', name: '')` as its
      // no-published-facility sentinel and `FacilityRef.fromJson` decodes a
      // missing name to '', so a blank name is a real case, not a hypothetical.
      final availability = _FakeAvailability(
        results: const [
          ProviderResult(
            practitionerId: 'pr-blank',
            label: 'Omar Riaz',
            specialties: ['Neurology'],
            organizations: [FacilityRef(id: '', name: '')],
            takingAppointments: true,
          ),
        ],
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      expect(find.text('Neurology'), findsOneWidget);
      expect(find.textContaining(RegExp(r'·\s*$')), findsNothing);
    },
  );

  // ══════════════════════════════════════════════════════════════════════════
  // Surface 4 — the date strip + the two-column chip grid
  // ══════════════════════════════════════════════════════════════════════════

  testWidgets(
    'free times group under Morning / Afternoon / Evening by the FACILITY-zone '
    'hour, and a TAKEN slot is never offered',
    (tester) async {
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [
            _slot(1, 9, 0),
            _slot(1, 9, 30, taken: true),
            _slot(1, 12, 0),
            _slot(1, 17, 0),
          ]),
        ],
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await reachTimeStep(tester);

      expect(find.text('Morning'), findsOneWidget);
      expect(find.text('Afternoon'), findsOneWidget);
      expect(find.text('Evening'), findsOneWidget);
      // 09:30 is TAKEN: the advisory list must not offer a window the EXCLUDE
      // constraint would refuse a moment later.
      expect(find.text(labelOf(tester, _slot(1, 9, 30))), findsNothing);
      expect(find.text(labelOf(tester, _slot(1, 9, 0))), findsOneWidget);
      // The honesty line is present exactly once, quietly.
      expect(
        find.text('Times can be taken by someone else while you’re choosing.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a day with no free times is NON-SELECTABLE and says "no times" to a screen '
    'reader — never a silently-dead tap',
    (tester) async {
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(0, const []),
          _day(1, [_slot(1, 9, 0)]),
          _day(2, const []),
        ],
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await reachTimeStep(tester);

      final handle = tester.ensureSemantics();
      // The unavailable squares announce their emptiness rather than relying on
      // a dim colour, which a screen reader cannot see at all.
      expect(
        find.bySemanticsLabel(RegExp(r', no times')),
        findsAtLeastNWidgets(2),
      );
      expect(
        find.bySemanticsLabel(RegExp(r', times available')),
        findsAtLeastNWidgets(1),
      );
      handle.dispose();
    },
  );

  testWidgets(
    'a slot whose start has already PASSED is not offered, even though the '
    'server would still emit it and still book it',
    (tester) async {
      // Both windows come back for the SAME day, which is exactly what the
      // server does: `api_get_available_slots` answers "is this window on the
      // published grid" and never consults `now`, so this morning's 09:00 is
      // still emitted at 5pm — and `authz.is_bookable_window` would still ACCEPT
      // a booking for it. The client is the only thing between the patient and
      // an appointment in the past.
      //
      // Anchored to the REAL clock rather than to a wall time, so the pair is
      // genuinely past-and-future on every machine at every hour (M-027), and
      // the two labels differ so `findsNothing` discriminates.
      final now = DateTime.now().toUtc();
      final past = _slotAt(now.subtract(const Duration(hours: 2)));
      final future = _slotAt(now.add(const Duration(hours: 2)));
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          DaySlots(day: _dayKeyFor(0), slots: [past, future]),
        ],
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await reachTimeStep(tester);

      expect(find.text(labelOf(tester, future)), findsOneWidget);
      expect(find.text(labelOf(tester, past)), findsNothing);
    },
  );

  // ══════════════════════════════════════════════════════════════════════════
  // Surface 3 step → confirm (the write), surface 6 and surface 7
  // ══════════════════════════════════════════════════════════════════════════

  testWidgets(
    'tapping a time then Confirm calls api_book_appointment with EXACTLY that '
    'window and the caller’s own patient id (M-045)',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments();
      await tester.pumpWidget(host(availability, appointments));
      await reachTimeStep(tester);

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();

      expect(find.text('Book this appointment?'), findsOneWidget);
      expect(find.text('For: You'), findsOneWidget);

      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();

      expect(appointments.bookCalls, hasLength(1));
      final call = appointments.bookCalls.single;
      expect(call.patientId, 'pat-self');
      expect(call.practitionerId, 'pr-1');
      expect(call.organizationId, 'org-1');
      expect(call.start, slot.start);
      expect(call.end, slot.end);
    },
  );

  testWidgets(
    'a typed slot_taken becomes the RECOVERY CARD IN PLACE — the sheet does not '
    'dismiss, and every alternative row carries its own DAY',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final alternatives = [_slot(1, 9, 30), _slot(2, 9, 0), _slot(2, 12, 0)];
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(
        bookResults: [
          BookingResult(booked: false, reason: 'slot_taken', nextFree: alternatives),
        ],
      );
      await tester.pumpWidget(host(availability, appointments));
      await reachTimeStep(tester);

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();

      // A first-class state, not a snackbar and not a dead end.
      expect(find.text('That time was just taken'), findsOneWidget);
      expect(find.text('See all times'), findsOneWidget);

      // Three ROWS, each carrying its day. The founder chose rows over chips
      // precisely because next_free rolls onto another day and a bare time is a
      // date misread.
      for (final alternative in alternatives) {
        final row = altLabelOf(tester, alternative);
        expect(find.text(row), findsOneWidget, reason: 'missing recovery row: $row');
        // The DAY is on the row itself — that is the whole reason the founder
        // chose rows over bare time chips.
        expect(row.contains(' · '), isTrue);
      }
      expect(altLabelOf(tester, alternatives.first).startsWith('Tomorrow'), isTrue);
    },
  );

  testWidgets(
    'tapping an alternative on the recovery card re-books with THAT window — the '
    'recovery is wired, not decorative',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final alternative = _slot(2, 12, 0);
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(
        bookResults: [
          BookingResult(
            booked: false,
            reason: 'slot_taken',
            nextFree: [alternative],
          ),
          const BookingResult(booked: true, id: 'new-appt'),
        ],
      );
      await tester.pumpWidget(host(availability, appointments));
      await reachTimeStep(tester);

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(altLabelOf(tester, alternative)));
      await tester.pumpAndSettle();

      expect(appointments.bookCalls, hasLength(2));
      expect(appointments.bookCalls.last.start, alternative.start);
      expect(appointments.bookCalls.last.end, alternative.end);
    },
  );

  testWidgets(
    'a self-overlap WARNS and ALLOWS — the primary reads "Book anyway", it is '
    'enabled, and pressing it really books',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(
        mine: [
          Appointment(
            id: 'other',
            patientId: 'pat-self',
            organizationId: 'org-9',
            practitionerId: 'pr-9',
            status: AppointmentStatus.booked,
            // Overlaps the candidate by 15 minutes.
            startTime: slot.start.add(const Duration(minutes: 15)),
            endTime: slot.end.add(const Duration(minutes: 15)),
            timezone: kZone,
          ),
        ],
      );
      await tester.pumpWidget(host(availability, appointments));
      await reachTimeStep(tester);

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();

      expect(
        find.text('You already have an appointment at this time'),
        findsOneWidget,
      );
      expect(find.text('Overlaps'), findsOneWidget);
      // NOT errorRed, and NOT a block: the label changes, the affordance does not.
      expect(find.text('Book anyway'), findsOneWidget);
      expect(find.text('Confirm booking'), findsNothing);

      await tester.tap(find.text('Book anyway'));
      await tester.pumpAndSettle();
      expect(appointments.bookCalls, hasLength(1));
    },
  );

  testWidgets(
    'a back-to-back appointment does NOT warn — the overlap test is half-open, '
    'exactly like the server’s own range operator',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(
        mine: [
          Appointment(
            id: 'adjacent',
            patientId: 'pat-self',
            organizationId: 'org-9',
            practitionerId: 'pr-9',
            status: AppointmentStatus.booked,
            // Starts exactly when the candidate ends.
            startTime: slot.end,
            endTime: slot.end.add(const Duration(minutes: 30)),
            timezone: kZone,
          ),
        ],
      );
      await tester.pumpWidget(host(availability, appointments));
      await reachTimeStep(tester);

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();

      expect(find.text('You already have an appointment at this time'), findsNothing);
      expect(find.text('Confirm booking'), findsOneWidget);
    },
  );

  testWidgets(
    'when the overlap CHECK fails the sheet FAILS OPEN — it says so and Confirm '
    'stays enabled (the deliberate inverse of the fail-CLOSED dispense gate)',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(mineThrows: true);
      await tester.pumpWidget(host(availability, appointments));
      await reachTimeStep(tester);

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();

      expect(find.text('We couldn’t check your other appointments.'), findsOneWidget);
      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();
      expect(appointments.bookCalls, hasLength(1));
    },
  );

  // ══════════════════════════════════════════════════════════════════════════
  // Surface 5 — "Booking for…"
  // ══════════════════════════════════════════════════════════════════════════

  testWidgets(
    'with NO active relationships the selector is a STATIC label with no chevron '
    '— never a dead dropdown (DF-76)',
    (tester) async {
      final availability = _FakeAvailability(
        results: const [],
        subjects: const [_self],
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      expect(find.text('Booking for you'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsNothing);
    },
  );

  testWidgets(
    'choosing a dependent sends THAT patient id to api_book_appointment — the '
    'D7-08 proxy branch is genuinely reachable from a client',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self, _dependent],
      );
      final appointments = _FakeAppointments();
      await tester.pumpWidget(host(availability, appointments));
      await tester.pumpAndSettle();

      // The live control names the current subject.
      expect(find.text('Booking for: You'), findsOneWidget);
      await tester.tap(find.text('Booking for: You'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ayesha (child)'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ayesha Khan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();

      expect(find.text('For: Ayesha (child)'), findsOneWidget);
      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();

      expect(appointments.bookCalls.single.patientId, 'pat-child');
    },
  );

  // ══════════════════════════════════════════════════════════════════════════
  // D7-16 — reschedule mode
  // ══════════════════════════════════════════════════════════════════════════

  testWidgets(
    'in RESCHEDULE mode a lost race adds the mandatory "Your original '
    'appointment is still booked." line, and it called reschedule — not book',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final original = Appointment(
        id: 'appt-original',
        patientId: 'pat-self',
        organizationId: 'org-1',
        practitionerId: 'pr-1',
        status: AppointmentStatus.booked,
        startTime: slot.start.add(const Duration(days: 3)),
        endTime: slot.end.add(const Duration(days: 3)),
        timezone: kZone,
      );
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(
        mine: [original],
        rescheduleResults: [
          AppointmentRescheduleResult(
            rescheduled: false,
            reason: 'slot_taken',
            nextFree: [
              {
                'start': _slot(2, 9, 0).start.toIso8601String(),
                'end': _slot(2, 9, 30).start.toIso8601String(),
                'timezone': kZone,
                'slot_minutes': 30,
                'taken': false,
              },
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        host(availability, appointments, rescheduleOf: 'appt-original'),
      );
      await tester.pumpAndSettle();

      // Reschedule SKIPS discovery: the server re-inserts against the original
      // row's own practitioner, so a doctor picker here would be overruled.
      expect(find.text('By specialty'), findsNothing);
      expect(find.text('Move appointment'), findsOneWidget);

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to this time'));
      await tester.pumpAndSettle();

      expect(find.text('That time was just taken'), findsOneWidget);
      expect(
        find.text('Your original appointment is still booked.'),
        findsOneWidget,
      );
      expect(appointments.rescheduleCalls, hasLength(1));
      expect(appointments.rescheduleCalls.single.appointmentId, 'appt-original');
      expect(appointments.bookCalls, isEmpty);
    },
  );

  testWidgets(
    'the appointment being MOVED never warns that it overlaps ITSELF',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final original = Appointment(
        id: 'appt-original',
        patientId: 'pat-self',
        organizationId: 'org-1',
        practitionerId: 'pr-1',
        status: AppointmentStatus.booked,
        // Deliberately the SAME window the patient is re-picking.
        startTime: slot.start,
        endTime: slot.end,
        timezone: kZone,
      );
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(mine: [original]);
      await tester.pumpWidget(
        host(availability, appointments, rescheduleOf: 'appt-original'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();

      expect(find.text('You already have an appointment at this time'), findsNothing);
    },
  );

  testWidgets(
    'DF-131 — a COMPLETED move re-reads the detail it was opened FROM: the '
    'screen it pops back to shows Cancelled · Book again, never the pre-move '
    'Booked snapshot with live Reschedule/Cancel',
    (tester) async {
      final slot = _slot(1, 9, 0);
      // Deliberately a DIFFERENT wall time from the slot being picked: the
      // detail underneath stays in the tree while the flow is on top, so a
      // matching time would make the hero and the chip the same string.
      final originalSlot = _slot(4, 14, 30);
      final booked = Appointment(
        id: 'appt-original',
        patientId: 'pat-self',
        organizationId: 'org-1',
        practitionerId: 'pr-1',
        status: AppointmentStatus.booked,
        startTime: originalSlot.start,
        endTime: originalSlot.end,
        timezone: kZone,
      );
      // What the SERVER leaves on that id once the move commits: the original
      // row is `cancelled` carrying the reason token `api_reschedule_appointment`
      // writes, and the replacement is a DIFFERENT row with its own id. That is
      // the whole reason this needs its own invalidate — the flow never touches
      // the id the detail screen is bound to.
      final movedAway = Appointment(
        id: 'appt-original',
        patientId: 'pat-self',
        organizationId: 'org-1',
        practitionerId: 'pr-1',
        status: AppointmentStatus.cancelled,
        cancellationReason: 'rescheduled',
        startTime: originalSlot.start,
        endTime: originalSlot.end,
        timezone: kZone,
      );
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(
        mine: [booked],
        detailResults: [booked, movedAway],
      );

      await tester.pumpWidget(
        hostFromDetail(availability, appointments, appointmentId: 'appt-original'),
      );
      await tester.pumpAndSettle();

      // The detail as the patient left it — this is the state the bug restored.
      expect(find.text('Booked'), findsOneWidget);
      expect(find.text('Reschedule'), findsOneWidget);
      expect(find.text('Cancel appointment'), findsOneWidget);

      // Hand off through the REAL affordances: the rail button, the confirm
      // sheet, then the flow's own time chip and Move button.
      await tester.tap(find.text('Reschedule'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pick a new time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to this time'));
      await tester.pumpAndSettle();

      // The move really committed, against the original id.
      expect(appointments.rescheduleCalls.single.appointmentId, 'appt-original');

      // The USER-VISIBLE truth first, because that is what broke: the screen
      // the patient is looking at after the move.
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('Book again'), findsOneWidget);
      expect(find.text('Booked'), findsNothing);
      expect(find.text('Reschedule'), findsNothing);
      expect(find.text('Cancel appointment'), findsNothing);

      // Then the mechanism: TWO reads of that id — the mount, and the re-read
      // the move owes it. One read means the screen came back rendering a status
      // the server has already left, which is the defect. It is not a RENDERING
      // bug: a cold open of this same row is correct, and
      // `appointment_detail_screen_test.dart` proves that separately.
      expect(appointments.detailCalls, ['appt-original', 'appt-original']);
    },
  );

  // ══════════════════════════════════════════════════════════════════════════
  // P2 error states
  // ══════════════════════════════════════════════════════════════════════════

  testWidgets(
    'the server’s rate_limited refusal gets its OWN copy, not a generic failure',
    (tester) async {
      final availability = _FakeAvailability(
        searchThrows: const AvailabilityException('x', reason: 'rate_limited'),
      );
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'You’ve searched a lot in the last hour. Wait a few minutes and try again.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a failed subject read still lets the patient book for themselves — it adds '
    'a retry line rather than blocking the flow',
    (tester) async {
      final availability = _FakeAvailability(results: const [], subjectsThrow: true);
      await tester.pumpWidget(host(availability, _FakeAppointments()));
      await tester.pumpAndSettle();

      expect(
        find.text('Couldn’t load your family members. Tap to retry.'),
        findsOneWidget,
      );
      expect(find.text('Booking for you'), findsOneWidget);
    },
  );

  // ─────────────────────────────────────────────────────────────────────────
  // DF-112 (`…0127`) — the `in_the_past` refusal, on BOTH writers' rails.
  //
  // Each case asserts the new sentence appears AND the sentence it replaced does
  // NOT. Only the pair discriminates: a mapping that silently fell through to
  // the catch-all would satisfy "some snackbar appeared" just as well, and the
  // reschedule case USED to do exactly that for every non-slot_taken refusal.
  // ─────────────────────────────────────────────────────────────────────────

  testWidgets(
    'BOOKING rail: a not_bookable/in_the_past refusal says the time has PASSED, '
    'not that it is off the published hours',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(
        bookResults: const [
          BookingResult(
            booked: false,
            reason: 'not_bookable',
            detail: 'in_the_past',
          ),
        ],
      );
      await tester.pumpWidget(host(availability, appointments));
      await reachTimeStep(tester);

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();

      expect(
        find.text('That time has already passed. Pick a later one.'),
        findsOneWidget,
      );
      // The detail this one is most easily confused with — and the string it
      // would have shown before `in_the_past` had a case of its own, because
      // ('not_bookable', _) is the catch-all sitting directly beneath it.
      expect(
        find.text(
          'That time is no longer on the doctor’s published hours. '
          'Pick another time.',
        ),
        findsNothing,
      );
      expect(appointments.bookCalls, hasLength(1));
    },
  );

  testWidgets(
    'RESCHEDULE rail: the SAME refusal says the SAME true thing — it no longer '
    'collapses into the generic "can no longer be moved"',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final original = Appointment(
        id: 'appt-original',
        patientId: 'pat-self',
        organizationId: 'org-1',
        practitionerId: 'pr-1',
        status: AppointmentStatus.booked,
        startTime: slot.start.add(const Duration(days: 3)),
        endTime: slot.end.add(const Duration(days: 3)),
        timezone: kZone,
      );
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(
        mine: [original],
        rescheduleResults: const [
          AppointmentRescheduleResult(
            rescheduled: false,
            reason: 'not_bookable',
            detail: 'in_the_past',
          ),
        ],
      );
      await tester.pumpWidget(
        host(availability, appointments, rescheduleOf: 'appt-original'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to this time'));
      await tester.pumpAndSettle();

      expect(
        find.text('That time has already passed. Pick a later one.'),
        findsOneWidget,
      );
      // The pre-fix behaviour: EVERY non-slot_taken reschedule refusal rendered
      // as this one sentence, which is false here — the appointment can still be
      // moved, just not to a time that has gone.
      expect(
        find.text(
          'This appointment can no longer be moved — it has already moved on. '
          'Go back and refresh.',
        ),
        findsNothing,
      );
      expect(appointments.rescheduleCalls, hasLength(1));
      expect(appointments.bookCalls, isEmpty);
    },
  );

  testWidgets(
    'DF-137: a refusal is said INSIDE the sheet, not in a SnackBar behind it — '
    'the sheet stays open, so a SnackBar renders under the modal and is invisible',
    (tester) async {
      final slot = _slot(1, 9, 0);
      final availability = _FakeAvailability(
        results: const [_provider],
        horizonDaysData: [
          _day(1, [slot]),
        ],
        subjects: const [_self],
      );
      final appointments = _FakeAppointments(
        bookResults: const [
          BookingResult(
            booked: false,
            reason: 'not_bookable',
            detail: 'day_closed',
          ),
        ],
      );
      await tester.pumpWidget(host(availability, appointments));
      await reachTimeStep(tester);

      await tester.tap(find.text(labelOf(tester, slot)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();

      // The sheet is STILL standing — only success pops it. That is precisely
      // why the message may not live in a SnackBar: the modal covers it.
      expect(find.text('Book this appointment?'), findsOneWidget);

      // And the refusal is a child of the banner INSIDE that sheet. Asserting
      // the text alone would pass on the pre-fix build too, because `find.text`
      // matches a SnackBar just as happily as a banner — and occlusion is the
      // one thing a widget test cannot see. The descendant relationship is what
      // makes this row discriminate.
      expect(
        find.descendant(
          of: find.byType(InlineBanner),
          matching: find.text(
            'The clinic isn’t open then any more. Pick another time.',
          ),
        ),
        findsOneWidget,
      );
    },
  );
}
