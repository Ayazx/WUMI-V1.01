import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/appointments/data/availability_repository.dart';
import 'package:wumi_health/features/appointments/domain/free_slot.dart';
import 'package:wumi_health/features/appointments/domain/provider_search.dart';
import 'package:wumi_health/features/appointments/presentation/book_appointment_screen.dart';
import 'package:wumi_health/features/appointments/providers/appointment_today_provider.dart';
import 'package:wumi_health/features/clinician/lookup/domain/patient_lookup_result.dart';
import 'package:wumi_health/features/clinician/lookup/providers/clinician_lookup_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// F6 — a staff booking launched from a doctor's OWN schedule called that doctor
// **"Doctor not named"** on the Pick-a-time step.
//
// ## Why the name was missing, and why it was never missing
//
// `?practitionerId=&organizationId=` carries IDs, so `_applyStaffPrefill` can
// only build a `ProviderResult(label: '')` — inventing a name from an id is
// what ENGINEERING.md §2.1 forbids, and the placeholder was right to be blank. Its
// comment said the blank gets "filled from `facilityPractitioners` at step 1
// when the acting user browses", and that is true of the path that BROWSES.
// A pre-filled entry never walks it: `_useStaffPatient` sends a resolved
// pre-fill from step 0 straight to `_BookStep.time`, skipping step 1 entirely.
// So the blank reached `_providerHeader`, which rendered its honest "we do not
// know" fallback — on the one entry where the app knew perfectly well.
//
// The write was never affected (it travels on the ids, and `…0117` re-checks
// authority server-side), which is precisely what makes this a display defect
// that a server-side verification cannot see.
//
// ## What these rows DISCRIMINATE (M-025)
//
//  * The name is RESOLVED on the pre-filled entry — the tap path a receptionist
//    actually takes, not the browse path that already worked (M-010: the
//    missing half of a render assertion is the tap).
//  * It is resolved from the SAME read step 1 uses, and only for the practitioner
//    the pre-fill named.
//  * When that read genuinely cannot name the doctor, the fallback SURVIVES.
//    Without this row a "fix" that fabricates a label — or that shows the first
//    doctor in the facility — passes the first row and ships a false statement
//    about who the visit is with.

class _MockAvailability extends Mock implements AvailabilityRepository {}

class _StubLookup extends ClinicianLookupNotifier {
  @override
  ClinicianLookupState build() => const ClinicianLookupState(
    status: LookupStatus.found,
    result: PatientLookupResult(
      found: true,
      patientId: 'pat-1',
      appId: 'WH-000001',
      givenName: 'Dev',
      familyName: 'Patient',
    ),
  );
}

const _zone = 'Asia/Karachi';
late tz.Location _karachi;

const _seedDoctor = ProviderResult(
  practitionerId: 'prac-1',
  label: 'Dev Doctor',
  specialties: ['General Medicine'],
  organizations: [FacilityRef(id: 'org-1', name: 'Wumi Dev Clinic')],
  takingAppointments: true,
);

/// TOMORROW at 10:00 Karachi — comfortably future whatever the wall clock says
/// when this runs, so `_HorizonView`'s passed-slot filter cannot empty the day
/// and turn the Pick-a-time step into the horizon empty state.
List<DaySlots> _horizonWithOneFreeSlot() {
  final base = tz.TZDateTime.now(_karachi).add(const Duration(days: 1));
  final start = tz.TZDateTime(_karachi, base.year, base.month, base.day, 10);
  return [
    DaySlots(
      day: DateTime.utc(base.year, base.month, base.day),
      slots: [
        FreeSlot(
          start: start.toUtc(),
          end: start.add(const Duration(minutes: 30)).toUtc(),
          timezone: _zone,
          slotMinutes: 30,
          taken: false,
        ),
      ],
    ),
  ];
}

void main() {
  setUpAll(() {
    tzdata.initializeTimeZones();
    _karachi = tz.getLocation(_zone);
    // `any(named: 'mode')` over an ENUM needs a registered fallback or mocktail
    // throws while BUILDING the stub — a failure that reads like a screen bug
    // and is not one. The value is never compared; `any` matches anything.
    registerFallbackValue(ProviderSearchMode.provider);
    registerFallbackValue(DateTime.utc(2026));
  });

  _MockAvailability availabilityWith(List<ProviderSearchResult> practitioners) {
    final repo = _MockAvailability();
    when(
      () => repo.search(
        mode: any(named: 'mode'),
        query: any(named: 'query'),
        specialtyCode: any(named: 'specialtyCode'),
        organizationId: any(named: 'organizationId'),
        errorMessage: any(named: 'errorMessage'),
        reasonMessage: any(named: 'reasonMessage'),
      ),
    ).thenAnswer((_) async => practitioners);
    when(
      () => repo.horizon(
        practitionerId: any(named: 'practitionerId'),
        organizationId: any(named: 'organizationId'),
        now: any(named: 'now'),
        errorMessage: any(named: 'errorMessage'),
      ),
    ).thenAnswer((_) async => _horizonWithOneFreeSlot());
    when(
      () => repo.bookingSubjects(errorMessage: any(named: 'errorMessage')),
    ).thenAnswer((_) async => const <BookingSubject>[]);
    return repo;
  }

  Widget host(AvailabilityRepository availability) => ProviderScope(
    // Riverpod 3 auto-retries a failed provider; under pumpAndSettle that heals
    // the failure before it can be observed. Off for determinism.
    retry: (_, _) => null,
    overrides: [
      availabilityRepositoryProvider.overrideWithValue(availability),
      scheduleContextProvider.overrideWith(
        (ref) async => const ScheduleContext(
          selfPractitionerId: 'prac-1',
          organizationId: 'org-1',
          facilityName: 'Wumi Dev Clinic',
        ),
      ),
      clinicianLookupProvider.overrideWith(_StubLookup.new),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('en'), Locale('ur')],
      // The pre-filled staff entry: exactly what
      // `/clinician/appointment/new?practitionerId=…&organizationId=…` mounts
      // when a free-window row on a doctor's own schedule is tapped.
      home: const BookAppointmentScreen(
        staffMode: true,
        initialPractitionerId: 'prac-1',
        initialOrganizationId: 'org-1',
      ),
    ),
  );

  /// Step 0 → the time step, by TAPPING the patient card the way a receptionist
  /// does. This is the jump that skips step 1 and strands the blank label.
  Future<void> reachTimeStep(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.tap(find.text('Book for this patient'));
    await tester.pumpAndSettle();
    expect(
      find.text('Pick a time'),
      findsOneWidget,
      reason: 'the pre-fill must land on the time step, skipping step 1',
    );
  }

  testWidgets(
    'a PRE-FILLED staff booking names the doctor it was launched from',
    (tester) async {
      await tester.pumpWidget(host(availabilityWith([_seedDoctor])));
      await reachTimeStep(tester);

      // RED before the fix: the header fell through to `appointmentUnknownProvider`
      // because the placeholder's label was still ''.
      expect(find.text('Dev Doctor'), findsOneWidget);
      expect(find.text('Doctor not named'), findsNothing);
      // The facility degrades on the same entry for the same reason — the
      // pre-fill carries `organizationId` and no name — and the header joins
      // the two on one line.
      expect(find.textContaining('Wumi Dev Clinic'), findsWidgets);
    },
  );

  testWidgets(
    'the fallback SURVIVES when the facility read cannot name that doctor — '
    'a resolved name, never an invented one',
    (tester) async {
      // The facility publishes a DIFFERENT practitioner. A fix that grabbed the
      // first row, or that manufactured a label from the id, goes red here.
      await tester.pumpWidget(
        host(
          availabilityWith([
            const ProviderResult(
              practitionerId: 'prac-someone-else',
              label: 'Dr Someone Else',
              specialties: ['Cardiology'],
              organizations: [FacilityRef(id: 'org-1', name: 'Wumi Dev Clinic')],
              takingAppointments: true,
            ),
          ]),
        ),
      );
      await reachTimeStep(tester);

      expect(find.text('Doctor not named'), findsOneWidget);
      expect(find.text('Dr Someone Else'), findsNothing);
    },
  );
}
