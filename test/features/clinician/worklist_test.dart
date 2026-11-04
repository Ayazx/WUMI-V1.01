import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart';
import 'package:wumi_health/features/clinician/worklist/data/worklist_repository.dart';
import 'package:wumi_health/features/clinician/worklist/domain/worklist_summary.dart';
import 'package:wumi_health/features/clinician/worklist/providers/worklist_provider.dart';

// Plan 04-08 Task 2 (TDD) — proves the D4-02 clinician worklist at the logic layer
// (mirrors clinician_record_test.dart's convention):
//   • WorklistSummary.fromJson parses the api_get_clinician_worklist jsonb — the
//     three slices (today's patients / my open orders / draft encounters), their
//     minimal labels, and the server-side counts.
//   • The row models expose the dense-row helpers (display name, initials, age,
//     gender-short) + the priority maps onto the reused OrderPriority token.
//   • WorklistNotifier loads via the (mocked) repository and cancelOrder routes
//     through api_cancel_service_request then refreshes.
// The repository is mocked (mocktail) — no live Supabase.

class _MockWorklistRepo extends Mock implements WorklistRepository {}

// A representative api_get_clinician_worklist return: two today-patients (distinct),
// one open STAT order, one open urgent order, and one draft encounter, with the
// server-side counts + the acting facility label.
final _worklistJson = <String, dynamic>{
  'acting_facility': 'f1',
  'acting_facility_name': 'Aga Khan Clinic',
  'membership_count': 1,
  'today_patients': [
    {
      'id': 'p1',
      'app_id': 'WMI-0001',
      'given_name': 'Bilal',
      'family_name': 'Ahmed',
      'gender': 'male',
      'birth_date': '1972-01-01T00:00:00Z',
      'last_seen': '2026-07-08T09:40:00Z',
    },
    {
      'id': 'p2',
      'app_id': 'WMI-0002',
      'given_name': 'Fatima',
      'family_name': 'Noor',
      'gender': 'female',
      'birth_date': '1994-01-01T00:00:00Z',
      'last_seen': '2026-07-08T08:10:00Z',
    },
  ],
  'open_orders': [
    {
      'id': 'o1',
      'encounter_id': 'e1',
      'patient_id': 'p3',
      'patient_given_name': 'Imran',
      'patient_family_name': 'Ali',
      'patient_app_id': 'WMI-0003',
      'code_display': 'RFT',
      'priority': 'stat',
      'status': 'active',
      'fulfillment_actor': 'lab',
      'authored_on': '2026-07-08T08:50:00Z',
    },
    {
      'id': 'o2',
      'encounter_id': 'e2',
      'patient_id': 'p1',
      'patient_given_name': 'Bilal',
      'patient_family_name': 'Ahmed',
      'patient_app_id': 'WMI-0001',
      'code_display': 'CBC',
      'priority': 'urgent',
      'status': 'active',
      'fulfillment_actor': 'lab',
      'authored_on': '2026-07-08T09:42:00Z',
    },
  ],
  'draft_encounters': [
    {
      'id': 'd1',
      'patient_id': 'p1',
      'patient_given_name': 'Bilal',
      'patient_family_name': 'Ahmed',
      'patient_app_id': 'WMI-0001',
      'organization_id': 'f1',
      'class_code': 'AMB',
      'class_display': 'Outpatient',
      'period_start': '2026-07-08T09:12:00Z',
      'status': 'in-progress',
    },
  ],
  'counts': {
    'today_patients': 2,
    'open_orders': 2,
    'draft_encounters': 1,
  },
};

void main() {
  group('WorklistSummary.fromJson — the D4-02 worklist projection', () {
    test('parses the three slices + the server-side counts + acting facility', () {
      final w = WorklistSummary.fromJson(_worklistJson);

      expect(w.actingFacilityName, 'Aga Khan Clinic');
      expect(w.membershipCount, 1);

      expect(w.todayPatientCount, 2);
      expect(w.openOrderCount, 2);
      expect(w.draftCount, 1);

      expect(w.todayPatients, hasLength(2));
      expect(w.openOrders, hasLength(2));
      expect(w.draftEncounters, hasLength(1));
      expect(w.isEmpty, isFalse);
    });

    test('today-patient rows expose the dense-row label helpers', () {
      final p = WorklistSummary.fromJson(_worklistJson).todayPatients.first;
      expect(p.displayName, 'Bilal Ahmed');
      expect(p.initials, 'BA');
      expect(p.genderShort, 'M');
      // Age is derived from birth_date (born 1972 → 50s); assert it is plausible.
      expect(p.ageYears, greaterThanOrEqualTo(50));
    });

    test('open-order priority maps onto the reused OrderPriority token', () {
      final orders = WorklistSummary.fromJson(_worklistJson).openOrders;
      expect(orders.first.priority, OrderPriority.stat);
      expect(orders[1].priority, OrderPriority.urgent);
      expect(orders.first.patientDisplayName, 'Imran Ali');
    });

    test('"needs attention" = draft resume targets + urgent/STAT open orders', () {
      final w = WorklistSummary.fromJson(_worklistJson);
      // both open orders are urgent/stat here → both attention-worthy
      expect(w.attentionOrders, hasLength(2));
      // the single draft is a resume target
      expect(w.draftEncounters, hasLength(1));
      expect(w.hasNeedsAttention, isTrue);
    });

    test('is defensive on missing slices (an absent key → empty list + 0 count)', () {
      final w = WorklistSummary.fromJson(const {'counts': {}});
      expect(w.todayPatients, isEmpty);
      expect(w.openOrders, isEmpty);
      expect(w.draftEncounters, isEmpty);
      expect(w.todayPatientCount, 0);
      expect(w.isEmpty, isTrue);
      expect(w.hasNeedsAttention, isFalse);
    });
  });

  group('WorklistNotifier — load + cancel (online-only, no outbox)', () {
    late _MockWorklistRepo repo;

    setUp(() => repo = _MockWorklistRepo());

    ProviderContainer makeContainer() {
      final c = ProviderContainer(overrides: [
        worklistRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('build() loads the worklist via the repository', () async {
      when(() => repo.loadWorklist(
              organizationId: any(named: 'organizationId'),
              errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => WorklistSummary.fromJson(_worklistJson));

      final c = makeContainer();
      final w = await c.read(worklistProvider(null).future);

      expect(w.todayPatientCount, 2);
      verify(() => repo.loadWorklist(
          organizationId: null,
          errorMessage: any(named: 'errorMessage'))).called(1);
    });

    test('cancelOrder routes through api_cancel_service_request then refreshes', () async {
      when(() => repo.loadWorklist(
              organizationId: any(named: 'organizationId'),
              errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => WorklistSummary.fromJson(_worklistJson));
      when(() => repo.cancelOrder(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async {});

      final c = makeContainer();
      // Hold a subscription so the auto-dispose provider survives the
      // cancel→invalidateSelf and actually REBUILDS (the screen's ref.watch does
      // the same in production).
      c.listen(worklistProvider(null), (_, __) {}, fireImmediately: true);
      await c.read(worklistProvider(null).future);

      await c.read(worklistProvider(null).notifier).cancelOrder(
            'o1',
            errorMessage: 'could not cancel',
          );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      verify(() => repo.cancelOrder('o1', errorMessage: 'could not cancel'))
          .called(1);
      // A refresh re-loads (build ran twice: initial + post-cancel invalidation).
      verify(() => repo.loadWorklist(
              organizationId: any(named: 'organizationId'),
              errorMessage: any(named: 'errorMessage')))
          .called(greaterThanOrEqualTo(2));
    });

    test('a load failure surfaces as an AsyncError (localized message)', () async {
      when(() => repo.loadWorklist(
              organizationId: any(named: 'organizationId'),
              errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async =>
              throw const WorklistException('could not load your worklist'));

      final c = makeContainer();
      c.listen(worklistProvider(null), (_, __) {}, fireImmediately: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = c.read(worklistProvider(null));
      expect(state.hasError, isTrue);
      expect(state.error, isA<WorklistException>());
      expect((state.error as WorklistException).message,
          'could not load your worklist');
    });
  });
}
