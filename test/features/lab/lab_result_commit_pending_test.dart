import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart'
    show OrderPriority;
import 'package:wumi_health/features/lab/data/lab_result_repository.dart';
import 'package:wumi_health/features/lab/domain/lab_result_draft.dart';
import 'package:wumi_health/features/lab/providers/lab_result_provider.dart';

// C-1 regression (deep code review 2026-07-13). commitPending() guarded on
// `observationId == null`, so a RE-EDITED already-committed cell (glucose 90→900,
// corrected without blurring before tapping the sticky Publish button) was SKIPPED
// and the DB finalized the STALE value — a wrong clinical result reaching the patient.
// commitPending() must now flush dirty re-edits too. See Phase-5 review finding C-1.

class _MockLabResultRepository extends Mock implements LabResultRepository {}

LabResultDraft _base() => const LabResultDraft(
      orderId: 'o1',
      diagnosticReportId: 'r1',
      serviceRequestId: 'o1',
      testLabel: 'Basic metabolic panel',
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
      ],
    );

void main() {
  const key = 'http://loinc.org|1558-6';
  late _MockLabResultRepository repo;

  setUpAll(() {
    registerFallbackValue(
        const AnalyteRow(codeSystem: 'x', codeCode: 'y', display: 'z'));
  });

  setUp(() {
    repo = _MockLabResultRepository();
    when(() => repo.loadDraft(any())).thenAnswer((_) async => _base());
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

  test(
      'commitPending re-flushes a re-edited already-committed row (Publish '
      'finalizes the corrected value, not the stale one)', () async {
    final upserted = <AnalyteRow>[];
    when(() => repo.upsertObservation(
          serviceRequestId: any(named: 'serviceRequestId'),
          diagnosticReportId: any(named: 'diagnosticReportId'),
          row: any(named: 'row'),
        )).thenAnswer((inv) async {
      upserted.add(inv.namedArguments[#row] as AnalyteRow);
      return 'obs-1';
    });

    final container = makeContainer();
    await container.read(labResultProvider('o1').future);
    final notifier = container.read(labResultProvider('o1').notifier);

    AnalyteRow rowOf() =>
        container.read(labResultProvider('o1')).value!.rowFor(key)!;

    // 1. Enter 90 and blur → first commit persists it and stores the observation id.
    notifier.updateRow(rowOf().withQuantity(90));
    await notifier.commitRow(key);
    expect(rowOf().observationId, 'obs-1',
        reason: 'the blur-commit marks the row committed');

    // 2. Correct to 900 WITHOUT blurring — only updateRow runs (the sticky Publish
    //    button fires no onEditingComplete on focus-loss, so no commitRow).
    notifier.updateRow(rowOf().withQuantity(900));

    // 3. Publish flush.
    final ok = await notifier.commitPending();

    expect(ok, isTrue);
    expect(upserted.length, 2,
        reason: 'the re-edited committed row must be re-flushed, not skipped '
            '(the C-1 bug skipped it because observationId != null)');
    expect(upserted.last.valueQuantity, 900,
        reason: 'Publish must finalize the corrected 900, never the stale 90');
  });

  test('commitPending does NOT re-upsert an unchanged committed row', () async {
    when(() => repo.upsertObservation(
          serviceRequestId: any(named: 'serviceRequestId'),
          diagnosticReportId: any(named: 'diagnosticReportId'),
          row: any(named: 'row'),
        )).thenAnswer((_) async => 'obs-1');

    final container = makeContainer();
    await container.read(labResultProvider('o1').future);
    final notifier = container.read(labResultProvider('o1').notifier);

    notifier.updateRow(container
        .read(labResultProvider('o1'))
        .value!
        .rowFor(key)!
        .withQuantity(90));
    await notifier.commitRow(key); // blurred → dirty cleared
    await notifier.commitPending(); // nothing dirty → no redundant write

    verify(() => repo.upsertObservation(
          serviceRequestId: any(named: 'serviceRequestId'),
          diagnosticReportId: any(named: 'diagnosticReportId'),
          row: any(named: 'row'),
        )).called(1);
  });

  test('commitPending still flushes a first-time value typed but not blurred',
      () async {
    final upserted = <AnalyteRow>[];
    when(() => repo.upsertObservation(
          serviceRequestId: any(named: 'serviceRequestId'),
          diagnosticReportId: any(named: 'diagnosticReportId'),
          row: any(named: 'row'),
        )).thenAnswer((inv) async {
      upserted.add(inv.namedArguments[#row] as AnalyteRow);
      return 'obs-9';
    });

    final container = makeContainer();
    await container.read(labResultProvider('o1').future);
    final notifier = container.read(labResultProvider('o1').notifier);

    // Type a value, never blur, go straight to Publish.
    notifier.updateRow(
        container.read(labResultProvider('o1')).value!.rowFor(key)!.withQuantity(88));
    final ok = await notifier.commitPending();

    expect(ok, isTrue);
    expect(upserted.single.valueQuantity, 88);
  });
}
