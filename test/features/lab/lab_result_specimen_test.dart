import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart'
    show OrderPriority;
import 'package:wumi_health/features/lab/data/lab_result_repository.dart';
import 'package:wumi_health/features/lab/domain/lab_result_draft.dart';
import 'package:wumi_health/features/lab/providers/lab_result_provider.dart';

// W-6 regression (deep code review 2026-07-13): the specimen fields wrote a network RPC
// on EVERY keystroke (setSpecimen), so on flaky links an out-of-order completion could
// persist a stale prefix ("Seru" after "Serum"). Split into in-memory updateSpecimen +
// a serialized commitSpecimen (blur / discrete pick / publish). See 05-REVIEW.md W-6.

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
        ),
      ],
    );

void main() {
  late _MockLabResultRepository repo;

  setUpAll(() => registerFallbackValue(const LabSpecimen()));

  setUp(() {
    repo = _MockLabResultRepository();
    when(() => repo.loadDraft(any())).thenAnswer((_) async => _base());
    when(() => repo.loadDraftObservations(any()))
        .thenAnswer((_) async => const []);
    when(() => repo.saveSpecimen(
          serviceRequestId: any(named: 'serviceRequestId'),
          specimen: any(named: 'specimen'),
        )).thenAnswer((_) async {});
  });

  ProviderContainer makeContainer() {
    final c = ProviderContainer(
      overrides: [labResultRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('updateSpecimen updates state WITHOUT a network write (no per-keystroke RPC)',
      () async {
    final container = makeContainer();
    await container.read(labResultProvider('o1').future);
    final notifier = container.read(labResultProvider('o1').notifier);

    notifier.updateSpecimen(const LabSpecimen().copyWith(specimenType: 'Serum'));

    verifyNever(() => repo.saveSpecimen(
          serviceRequestId: any(named: 'serviceRequestId'),
          specimen: any(named: 'specimen'),
        ));
    expect(
        container.read(labResultProvider('o1')).value!.specimen.specimenType,
        'Serum');
  });

  test('commitSpecimen persists the current specimen, then no-ops when unchanged',
      () async {
    final saved = <LabSpecimen>[];
    when(() => repo.saveSpecimen(
          serviceRequestId: any(named: 'serviceRequestId'),
          specimen: any(named: 'specimen'),
        )).thenAnswer((inv) async {
      saved.add(inv.namedArguments[#specimen] as LabSpecimen);
    });

    final container = makeContainer();
    await container.read(labResultProvider('o1').future);
    final notifier = container.read(labResultProvider('o1').notifier);

    notifier.updateSpecimen(const LabSpecimen().copyWith(specimenType: 'Serum'));
    await notifier.commitSpecimen();
    await notifier.commitSpecimen(); // nothing dirty now → no redundant write

    expect(saved.length, 1);
    expect(saved.single.specimenType, 'Serum');
  });

  test('commitPending flushes a typed-but-unblurred specimen too (W-6)', () async {
    final saved = <LabSpecimen>[];
    when(() => repo.saveSpecimen(
          serviceRequestId: any(named: 'serviceRequestId'),
          specimen: any(named: 'specimen'),
        )).thenAnswer((inv) async {
      saved.add(inv.namedArguments[#specimen] as LabSpecimen);
    });

    final container = makeContainer();
    await container.read(labResultProvider('o1').future);
    final notifier = container.read(labResultProvider('o1').notifier);

    notifier.updateSpecimen(const LabSpecimen().copyWith(specimenType: 'Plasma'));
    await notifier.commitPending(); // the publish path must flush the specimen

    expect(saved.single.specimenType, 'Plasma');
  });
}
