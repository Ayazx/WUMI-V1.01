import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/features/clinician/care_thread/data/care_thread_repository.dart';
import 'package:wumi_health/features/clinician/care_thread/domain/care_thread.dart';
import 'package:wumi_health/features/clinician/care_thread/providers/care_thread_provider.dart';
import 'package:wumi_health/features/timeline/domain/timeline_entry.dart';

// Plan 04-11 Task 2 (TDD) — proves the D4-35/36 care-thread at the logic layer
// (mirrors clinician_record_test.dart's convention):
//   • CareThread.fromJson parses the api_get_care_thread jsonb — the episode header
//     + the same-topic items, each reusing the Phase-3 TimelineEntryType vocabulary
//     (NOT a forked enum).
//   • The before↓ / after↑ split (the founder's spine): the current visit is
//     highlighted, later items sort above, earlier items below.
//   • CareThreadNotifier loads via the (mocked) repository and surfaces a failure
//     as an AsyncError carrying the localized message.
// The repository is mocked (mocktail) — no live Supabase.

class _MockCareThreadRepo extends Mock implements CareThreadRepository {}

// A representative api_get_care_thread return (items ordered DESC — later first):
//   follow-up (26 Jun) · lab result (15 Jun) · THIS visit (12 Jun, current) · refill original (2 Apr)
const _threadJson = <String, dynamic>{
  'patient_id': 'b1',
  'organization_id': 'f1',
  'anchor_encounter_id': 'e-current',
  'episode': {
    'id': 'ep1',
    'title': 'Hypertension management',
    'status': 'active',
    'type_display': null,
  },
  'items': [
    {
      'entry_type': 'encounter',
      'resource_id': 'e-followup',
      'encounter_id': 'e-followup',
      'occurred_at': '2026-06-26T00:00:00Z',
      'title': 'Review',
      'status': 'planned',
      'is_current': false,
    },
    {
      'entry_type': 'diagnostic_report',
      'resource_id': 'd1',
      'encounter_id': 'e-current',
      'occurred_at': '2026-06-15T00:00:00Z',
      'title': 'Lipid panel — resulted',
      'status': 'final',
      'is_current': false,
    },
    {
      'entry_type': 'encounter',
      'resource_id': 'e-current',
      'encounter_id': 'e-current',
      'occurred_at': '2026-06-12T00:00:00Z',
      'title': 'OPD — Dr. Khan',
      'status': 'in-progress',
      'is_current': true,
    },
    {
      'entry_type': 'medication_request',
      'resource_id': 'm-original',
      'encounter_id': null,
      'occurred_at': '2026-04-02T00:00:00Z',
      'title': 'Amlodipine 5 mg',
      'status': 'completed',
      'is_current': false,
    },
  ],
};

void main() {
  group('CareThread.fromJson — the D4-35/36 projection', () {
    test('parses the episode header + the same-topic items', () {
      final t = CareThread.fromJson(_threadJson);

      expect(t.patientId, 'b1');
      expect(t.organizationId, 'f1');
      expect(t.anchorEncounterId, 'e-current');
      expect(t.episode, isNotNull);
      expect(t.episode!.title, 'Hypertension management');
      expect(t.items, hasLength(4));
      expect(t.isEmpty, isFalse);
    });

    test('each item reuses the Phase-3 TimelineEntryType vocabulary (not forked)', () {
      final t = CareThread.fromJson(_threadJson);
      expect(t.items[0].entryType, TimelineEntryType.encounter);
      expect(t.items[1].entryType, TimelineEntryType.report);
      expect(t.items[3].entryType, TimelineEntryType.prescription);
      // The refill→original carries its own id (a navigable card).
      expect(t.items[3].resourceId, 'm-original');
    });

    test('the before/current/after split highlights the current visit', () {
      final t = CareThread.fromJson(_threadJson);

      // Current = the is_current item.
      expect(t.currentItem, isNotNull);
      expect(t.currentItem!.resourceId, 'e-current');
      expect(t.currentItem!.isCurrent, isTrue);

      // Later (after ↑) = the items above the current in the DESC list.
      expect(t.laterItems.map((i) => i.resourceId), ['e-followup', 'd1']);

      // Earlier (before ↓) = the items below the current.
      expect(t.earlierItems.map((i) => i.resourceId), ['m-original']);
    });

    test('is defensive on an empty thread (no items, no episode)', () {
      final t = CareThread.fromJson(const {
        'patient_id': 'b1',
        'anchor_encounter_id': 'e-current',
        'items': [],
      });
      expect(t.isEmpty, isTrue);
      expect(t.currentItem, isNull);
      expect(t.laterItems, isEmpty);
      expect(t.earlierItems, isEmpty);
      expect(t.episode, isNull);
    });
  });

  group('CareThreadNotifier — load + failure (no outbox — a cross-actor read is online-only)', () {
    late _MockCareThreadRepo repo;

    setUp(() => repo = _MockCareThreadRepo());

    ProviderContainer makeContainer() {
      final c = ProviderContainer(overrides: [
        careThreadRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('build() loads the thread for the anchor encounter', () async {
      when(() => repo.loadThread(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => CareThread.fromJson(_threadJson));

      final c = makeContainer();
      final thread = await c.read(careThreadProvider('e-current').future);

      expect(thread.currentItem!.resourceId, 'e-current');
      verify(() => repo.loadThread('e-current',
          errorMessage: any(named: 'errorMessage'))).called(1);
    });

    test('a load failure surfaces as an AsyncError (localized message)', () async {
      when(() => repo.loadThread(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async =>
              throw const CareThreadException('could not load this care thread'));

      final c = makeContainer();
      c.listen(careThreadProvider('e-current'), (_, __) {}, fireImmediately: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = c.read(careThreadProvider('e-current'));
      expect(state.hasError, isTrue);
      expect(state.error, isA<CareThreadException>());
      expect((state.error as CareThreadException).message,
          'could not load this care thread');
    });
  });
}
