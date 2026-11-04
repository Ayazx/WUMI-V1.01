import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart'
    show OrderPriority;
import 'package:wumi_health/features/lab/data/lab_result_repository.dart';
import 'package:wumi_health/features/lab/domain/lab_result_draft.dart';
import 'package:wumi_health/features/lab/providers/lab_result_provider.dart';

// Plan 05-11 — DRAFT-RESTART RE-HYDRATION. The lab enters values (each write-throughs
// via api_upsert_result_observation, …0082, as a 'preliminary' observation), but the old
// loadDraft only re-seeded rows from panel_components — so after a full app restart the
// entered values AND any manually-added analytes were invisible on the grid. build() now
// merges the report's persisted observations (api_get_lab_result_draft, …0090) back onto
// the panel seed. These prove that merge THROUGH the provider (LabResultRepository mocked
// with mocktail; no live Supabase) — mirroring the lab_result_entry container pattern.

class _MockLabResultRepository extends Mock implements LabResultRepository {}

/// A CMP panel base as loadDraft would seed it (BEFORE re-hydration): a blank Glucose
/// quantity row (prefilled range) + a blank HBsAg coded row (with its value set).
LabResultDraft _panelBase() => const LabResultDraft(
      orderId: 'o1',
      diagnosticReportId: 'r1',
      serviceRequestId: 'o1',
      testLabel: 'Comprehensive metabolic panel',
      panelSystem: 'http://loinc.org',
      panelCode: '24323-8',
      priority: OrderPriority.routine,
      patientAppId: 'WMI-0042',
      patientAge: 40,
      patientSex: 'male',
      rows: [
        AnalyteRow(
          codeSystem: 'http://loinc.org',
          codeCode: '1558-6',
          display: 'Glucose',
          unit: 'mg/dL',
          rangeLow: 70,
          rangeHigh: 99,
          rangeUnit: 'mg/dL',
        ),
        AnalyteRow(
          codeSystem: 'http://loinc.org',
          codeCode: '5195-3',
          display: 'HBsAg',
          valueType: LabValueType.codeable,
          codedOptions: [
            CodedAnswer(
                system: 'urn:wumi:lab-answer',
                code: 'reactive',
                display: 'Reactive'),
            CodedAnswer(
                system: 'urn:wumi:lab-answer',
                code: 'non-reactive',
                display: 'Non-reactive'),
          ],
        ),
      ],
    );

void main() {
  late _MockLabResultRepository repo;

  setUp(() {
    repo = _MockLabResultRepository();
    when(() => repo.loadDraft(any())).thenAnswer((_) async => _panelBase());
    // Default: a fresh draft (no persisted observations) — overridden per test.
    when(() => repo.loadDraftObservations(any()))
        .thenAnswer((_) async => const []);
  });

  ProviderContainer makeContainer() {
    final c = ProviderContainer(
      overrides: [labResultRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('(a) a panel analyte\'s persisted value re-hydrates onto its row', () async {
    when(() => repo.loadDraftObservations('r1')).thenAnswer((_) async => const [
          DraftObservation(
            id: 'obs-1',
            codeSystem: 'http://loinc.org',
            codeCode: '1558-6',
            codeDisplay: 'Glucose',
            valueType: LabValueType.quantity,
            valueQuantity: 60,
            unit: 'mg/dL',
            rangeLow: 70,
            rangeHigh: 99,
            rangeUnit: 'mg/dL',
            interpretation: 'L',
            note: 'Repeat fasting glucose recommended',
            status: 'preliminary',
          ),
        ]);

    final draft = await makeContainer().read(labResultProvider('o1').future);

    final row = draft.rowFor('http://loinc.org|1558-6')!;
    expect(row.valueQuantity, 60);
    expect(row.unit, 'mg/dL');
    // The interpretation re-computes from the re-hydrated value+range+unit (unit-matched).
    expect(row.flag, LabFlag.low);
    expect(row.note, 'Repeat fasting glucose recommended');
    expect(row.observationId, 'obs-1'); // enables a later amend + marks the row committed
    // No regression: the untouched HBsAg panel row is still present and blank.
    expect(draft.rows.length, 2);
    expect(draft.rowFor('http://loinc.org|5195-3')!.hasValue, isFalse);
  });

  test(
      '(b) a NON-panel persisted observation re-appears as a new row '
      '(coded → codeable with its options)', () async {
    when(() => repo.loadDraftObservations('r1')).thenAnswer((_) async => const [
          DraftObservation(
            id: 'obs-2',
            codeSystem: 'http://loinc.org',
            codeCode: '16128-1', // HCV Ab — NOT one of the CMP panel components
            codeDisplay: 'HCV Ab',
            valueType: LabValueType.codeable,
            valueCodeableSystem: 'urn:wumi:lab-answer',
            valueCodeableCode: 'reactive',
            valueCodeableDisplay: 'Reactive',
            status: 'preliminary',
          ),
        ]);
    // The non-panel coded analyte's value set is re-fetched so its dropdown re-populates.
    when(() => repo.loadValueSet('16128-1')).thenAnswer((_) async => const [
          CodedAnswer(
              system: 'urn:wumi:lab-answer',
              code: 'reactive',
              display: 'Reactive'),
          CodedAnswer(
              system: 'urn:wumi:lab-answer',
              code: 'non-reactive',
              display: 'Non-reactive'),
        ]);

    final draft = await makeContainer().read(labResultProvider('o1').future);

    final row = draft.rowFor('http://loinc.org|16128-1');
    expect(row, isNotNull); // the manually-added analyte re-appears as a new row
    expect(row!.valueType, LabValueType.codeable);
    expect(row.codedOptions.length, 2); // the C15 dropdown re-populated
    expect(row.valueCodeableCode, 'reactive');
    expect(row.observationId, 'obs-2');
    expect(draft.rows.length, 3); // 2 panel components + 1 appended
    verify(() => repo.loadValueSet('16128-1')).called(1);
  });

  test('(c) an empty draft still seeds the panel unchanged (no regression)',
      () async {
    when(() => repo.loadDraftObservations('r1'))
        .thenAnswer((_) async => const []);

    final draft = await makeContainer().read(labResultProvider('o1').future);

    expect(draft.rows.length, 2); // the panel is seeded exactly as before
    expect(draft.rows.every((r) => !r.hasValue), isTrue);
    expect(draft.rowFor('http://loinc.org|1558-6')!.observationId, isNull);
    verify(() => repo.loadDraftObservations('r1')).called(1);
    verifyNever(() => repo.loadValueSet(any()));
  });

  test('a persisted manual critical (LL) re-hydrates as Critical, never downgraded to Low',
      () async {
    // A directional manual critical is stored WITHOUT the overridden marker (…0082); a
    // naive auto-recompute would yield 'L'. The merge must preserve the critical chip.
    when(() => repo.loadDraftObservations('r1')).thenAnswer((_) async => const [
          DraftObservation(
            id: 'obs-3',
            codeSystem: 'http://loinc.org',
            codeCode: '1558-6',
            valueType: LabValueType.quantity,
            valueQuantity: 40,
            unit: 'mg/dL',
            rangeLow: 70,
            rangeHigh: 99,
            rangeUnit: 'mg/dL',
            interpretation: 'LL',
            status: 'preliminary',
          ),
        ]);

    final draft = await makeContainer().read(labResultProvider('o1').future);
    expect(draft.rowFor('http://loinc.org|1558-6')!.flag, LabFlag.critical);
  });

  test('an RPC failure falls back to the panel seed (never blanks the grid)',
      () async {
    when(() => repo.loadDraftObservations('r1'))
        .thenThrow(const LabResultException(LabResultErrorKind.generic));

    final draft = await makeContainer().read(labResultProvider('o1').future);

    expect(draft.rows.length, 2); // fell back to the panel seed
    expect(draft.rows.every((r) => !r.hasValue), isTrue);
  });
}
