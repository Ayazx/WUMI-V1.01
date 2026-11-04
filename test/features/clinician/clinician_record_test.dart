import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/features/clinician/record/data/clinician_record_repository.dart';
import 'package:wumi_health/features/clinician/record/domain/clinician_summary.dart';
import 'package:wumi_health/features/clinician/record/providers/clinician_record_provider.dart';
import 'package:wumi_health/features/timeline/domain/timeline_entry.dart';

// Plan 04-03 Task 2 (TDD) — proves the ENC-03 point-of-care read at the logic
// layer (mirrors clinician_lookup_test.dart's convention):
//   • ClinicianSummary.fromJson parses the api_get_clinician_summary jsonb — the
//     4 safety-summary groups + the reused TimelineEntry feed + the access flags.
//   • SummaryAccess derives the per-category "Restricted — request access" flags
//     from the consent booleans (the quiet restricted state the header renders).
//   • ClinicianRecordNotifier loads the summary via the (mocked) repository,
//     THREADS the open's correlation id (D4-10 one-open-one-READ), and surfaces a
//     failure as an AsyncError carrying the localized message.
// The repository is mocked (mocktail) — no live Supabase.

class _MockRecordRepo extends Mock implements ClinicianRecordRepository {}

// A representative api_get_clinician_summary return: a coded allergy (flagged
// highest), an active problem, an active medication, a recent result, one
// cross-facility timeline entry, and the Private (no-consent) access flags.
const _summaryJson = <String, dynamic>{
  'summary': {
    'allergies': [
      {
        'id': 'a1',
        'code_system': 'urn:wumi:allergen',
        'code_code': 'penicillin',
        'code_display': 'Penicillin',
        'clinical_status': 'active',
        'verification_status': 'confirmed',
        'asserter': 'practitioner',
        'recorded_date': '2026-03-01T00:00:00Z',
      },
    ],
    'active_problems': [
      {
        'id': 'c1',
        'code_system': 'http://hl7.org/fhir/sid/icd-10',
        'code_code': 'I10',
        'code_display': 'Essential (primary) hypertension',
        'clinical_status': 'active',
        'verification_status': 'confirmed',
        'asserter': 'practitioner',
        'recorded_date': '2026-03-01T00:00:00Z',
      },
    ],
    'current_medications': [
      {
        'id': 'm1',
        'medication_code_system': 'urn:wumi:formulary',
        'medication_code_code': 'METF-500',
        'medication_code_display': 'Metformin 500mg tablet',
        'status': 'active',
        'authored_on': '2026-06-01T00:00:00Z',
      },
    ],
    'recent_results': [
      {
        'kind': 'observation',
        'id': 'o1',
        'code_display': 'Systolic blood pressure',
        'value_type': 'quantity',
        'value_quantity': 130,
        'value_unit': 'mmHg',
        'status': 'final',
        'effective_time': '2026-06-01T00:00:00Z',
      },
    ],
  },
  'timeline': [
    {
      'entry_type': 'encounter',
      'resource_id': 'e1',
      'occurred_at': '2026-06-01T00:00:00Z',
      'title': 'Type 2 diabetes mellitus',
      'facility_id': 'f1',
      'status': 'finished',
    },
  ],
  'access': {
    'posture': 'private',
    'active_facility': 'f1',
    'consent_whole': false,
    'consent_encounters': false,
    'consent_prescriptions': false,
    'consent_labs': false,
  },
};

void main() {
  group('ClinicianSummary.fromJson — the ENC-03 projection', () {
    test('parses the 4 safety-summary groups + the reused TimelineEntry feed', () {
      final s = ClinicianSummary.fromJson(_summaryJson);

      // Allergies (flagged highest) — coded, with verification status.
      expect(s.allergies, hasLength(1));
      expect(s.allergies.first.codeDisplay, 'Penicillin');
      expect(s.allergies.first.isConfirmed, isTrue);

      expect(s.activeProblems.single.codeDisplay,
          'Essential (primary) hypertension');
      expect(s.currentMedications.single.display, 'Metformin 500mg tablet');

      final result = s.recentResults.single;
      expect(result.codeDisplay, 'Systolic blood pressure');
      expect(result.valueLabel, '130 mmHg');

      // The timeline reuses the Phase-3 TimelineEntry model (not a duplicate).
      expect(s.timeline.single, isA<TimelineEntry>());
      expect(s.timeline.single.entryType, TimelineEntryType.encounter);
      expect(s.timeline.single.title, 'Type 2 diabetes mellitus');
    });

    test('is defensive on missing groups (an absent key → an empty list)', () {
      final s = ClinicianSummary.fromJson(const {
        'summary': {'allergies': []},
        'access': {'posture': 'private'},
      });
      expect(s.allergies, isEmpty);
      expect(s.activeProblems, isEmpty);
      expect(s.currentMedications, isEmpty);
      expect(s.recentResults, isEmpty);
      expect(s.timeline, isEmpty);
    });
  });

  group('SummaryAccess — the quiet "Restricted — request access" flags', () {
    test('Private + no consent → every non-consented category is restricted', () {
      final s = ClinicianSummary.fromJson(_summaryJson);
      expect(s.access.restrictedProblems, isTrue);
      expect(s.access.restrictedMedications, isTrue);
      expect(s.access.restrictedResults, isTrue);
    });

    test('an explicit category consent clears that category\'s restricted flag', () {
      final s = ClinicianSummary.fromJson({
        ..._summaryJson,
        'access': {
          'posture': 'private',
          'active_facility': 'f1',
          'consent_whole': false,
          'consent_encounters': false,
          'consent_prescriptions': false,
          'consent_labs': true,
        },
      });
      expect(s.access.restrictedResults, isFalse); // labs consent granted
      expect(s.access.restrictedProblems, isTrue); // encounters still restricted
    });

    test('a whole-scope consent clears every restricted flag', () {
      final s = ClinicianSummary.fromJson({
        ..._summaryJson,
        'access': {
          'posture': 'private',
          'consent_whole': true,
          'consent_encounters': true,
          'consent_prescriptions': true,
          'consent_labs': true,
        },
      });
      expect(s.access.restrictedProblems, isFalse);
      expect(s.access.restrictedMedications, isFalse);
      expect(s.access.restrictedResults, isFalse);
    });
  });

  group('ClinicianRecordNotifier — load + correlation threading (no outbox)', () {
    late _MockRecordRepo repo;

    setUp(() => repo = _MockRecordRepo());

    ProviderContainer makeContainer() {
      final c = ProviderContainer(overrides: [
        clinicianRecordRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('build() loads the summary and THREADS the open correlation id', () async {
      when(() => repo.loadSummary(any(),
              correlationId: any(named: 'correlationId'),
              errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => ClinicianSummary.fromJson(_summaryJson));

      final c = makeContainer();
      final summary =
          await c.read(clinicianRecordProvider('p1', 'corr-1').future);

      expect(summary.allergies.single.codeDisplay, 'Penicillin');
      verify(() => repo.loadSummary('p1',
          correlationId: 'corr-1',
          errorMessage: any(named: 'errorMessage'))).called(1);
    });

    test('a load failure surfaces as an AsyncError (localized message)', () async {
      // Async throw (like the real `async` repo → a failed Future).
      when(() => repo.loadSummary(any(),
              correlationId: any(named: 'correlationId'),
              errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async =>
              throw const ClinicianRecordException('could not load record'));

      final c = makeContainer();
      // Retain a subscription (so the auto-dispose provider isn't reaped mid-load)
      // and inspect the settled AsyncValue rather than racing the `.future`.
      c.listen(clinicianRecordProvider('p1', null), (_, __) {},
          fireImmediately: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = c.read(clinicianRecordProvider('p1', null));
      expect(state.hasError, isTrue);
      expect(state.error, isA<ClinicianRecordException>());
      expect((state.error as ClinicianRecordException).message,
          'could not load record');
    });
  });
}
