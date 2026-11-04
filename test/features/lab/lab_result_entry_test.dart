import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/clinician/orders/domain/service_order.dart'
    show OrderPriority;
import 'package:wumi_health/features/lab/data/lab_result_repository.dart';
import 'package:wumi_health/features/lab/domain/lab_result_draft.dart';
import 'package:wumi_health/features/lab/presentation/lab_result_entry_screen.dart';
import 'package:wumi_health/features/lab/providers/lab_result_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 05-09 Task 2 — proves the LAB-03 result grid (Composition ③) at the render
// layer (the LabResultRepository is mocked with mocktail; no live Supabase): the
// panel auto-expands to its component analytes, each collapsed row renders the value
// input per value_type + the canonical auto-flag chip (Low / Normal / Critical via
// C11), a coded analyte renders its analyte_value_sets dropdown (C15), and the sticky
// Publish (re-auth) + Save-draft CTAs are present.

class _MockLabResultRepository extends Mock implements LabResultRepository {}

LabResultDraft _cbcDraft() => const LabResultDraft(
      orderId: 'o1',
      diagnosticReportId: 'r1',
      serviceRequestId: 'o1',
      testLabel: 'Complete Blood Count',
      panelSystem: 'http://loinc.org',
      panelCode: '58410-2',
      priority: OrderPriority.urgent,
      patientAppId: 'WMI-0007',
      patientAge: 42,
      patientSex: 'female',
      reason: 'Rule out anemia; fatigue 2 weeks.',
      rows: [
        // Below-range → Low chip.
        AnalyteRow(
          codeSystem: 'http://loinc.org',
          codeCode: '718-7',
          display: 'Hemoglobin',
          valueQuantity: 12.0,
          unit: 'g/dL',
          rangeLow: 13.5,
          rangeHigh: 17.5,
          rangeUnit: 'g/dL',
          interpretation: 'L',
        ),
        // In-range → Normal chip.
        AnalyteRow(
          codeSystem: 'http://loinc.org',
          codeCode: '6690-2',
          display: 'WBC',
          valueQuantity: 7.0,
          unit: '10*3/uL',
          rangeLow: 4.5,
          rangeHigh: 11.0,
          rangeUnit: '10*3/uL',
          interpretation: 'N',
        ),
        // Directional panic → Critical chip (canonical C11).
        AnalyteRow(
          codeSystem: 'http://loinc.org',
          codeCode: '777-3',
          display: 'Platelets',
          valueQuantity: 18.0,
          unit: '10*3/uL',
          rangeLow: 150,
          rangeHigh: 450,
          rangeUnit: '10*3/uL',
          interpretation: 'LL',
        ),
        // Coded serology analyte — the dropdown is POPULATED from analyte_value_sets.
        AnalyteRow(
          codeSystem: 'http://loinc.org',
          codeCode: '5195-3',
          display: 'HBsAg',
          valueType: LabValueType.codeable,
          valueCodeableSystem: 'urn:wumi:lab-answer',
          valueCodeableCode: 'reactive',
          valueCodeableDisplay: 'Reactive',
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
  Widget host({required LabResultRepository repo, required Widget child}) =>
      ProviderScope(
        overrides: [labResultRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: child,
        ),
      );

  testWidgets(
      'renders the auto-expanded panel grid — value inputs + Low/Normal/Critical '
      'flags (C11) + a coded dropdown (C15) + the Publish/Save CTAs', (tester) async {
    final repo = _MockLabResultRepository();
    when(() => repo.loadDraft(any())).thenAnswer((_) async => _cbcDraft());

    await tester.pumpWidget(host(
      repo: repo,
      child: const LabResultEntryScreen(orderId: 'o1'),
    ));
    await tester.pump(); // resolve the async build (loadDraft)
    await tester.pumpAndSettle();

    // The order+demographics header (test · reason · age/sex).
    expect(find.text('Complete Blood Count'), findsWidgets);
    expect(find.textContaining('Rule out anemia'), findsOneWidget);
    expect(find.textContaining('42 yrs'), findsOneWidget);

    // The panel auto-expanded to its component analytes.
    expect(find.text('Hemoglobin'), findsOneWidget);
    expect(find.text('WBC'), findsOneWidget);
    expect(find.text('Platelets'), findsOneWidget);
    expect(find.text('HBsAg'), findsOneWidget);

    // The canonical auto-flag chips (collapsed rows).
    expect(find.text('Low'), findsOneWidget); // Hemoglobin below range
    expect(find.text('Normal'), findsOneWidget); // WBC in range
    expect(find.text('Critical'), findsOneWidget); // Platelets LL (C11)

    // The numeric value renders verbatim (not locale-grouped).
    expect(find.widgetWithText(TextFormField, '12.0'), findsOneWidget);

    // The coded analyte renders a dropdown populated from analyte_value_sets (C15) —
    // the selected 'Reactive' answer is shown.
    expect(find.text('Reactive'), findsWidgets);

    // The sticky CTAs.
    expect(find.text('Publish results'), findsOneWidget);
    expect(find.text('Save draft & close'), findsOneWidget);
    expect(find.text('Add analyte'), findsOneWidget);

    verify(() => repo.loadDraft('o1')).called(1);
  });

  testWidgets(
      'I-18: entering a numeric value recomputes the ROW auto-flag from the real '
      'value+range compute (not the seeded interpretation)', (tester) async {
    final repo = _MockLabResultRepository();
    when(() => repo.loadDraft(any())).thenAnswer((_) async => _cbcDraft());

    await tester.pumpWidget(host(
      repo: repo,
      child: const LabResultEntryScreen(orderId: 'o1'),
    ));
    await tester.pump();
    await tester.pumpAndSettle();

    // Baseline: Hemoglobin seeds interpretation 'L' → a Low chip; no High yet.
    expect(find.text('Low'), findsOneWidget);
    expect(find.text('High'), findsNothing);

    // Enter a value ABOVE the high bound (17.5 g/dL) into Hemoglobin's numeric field. The screen's
    // REAL compute path (field onChanged → row.withQuantity → autoInterpretation, unit-guarded) must
    // flip the flag to High. The OLD test only asserted the hardcoded fixture 'L', so the widget-level
    // auto-flag wiring was unproven — a value that no longer drove the chip would have stayed green.
    await tester.enterText(find.widgetWithText(TextFormField, '12.0'), '20');
    await tester.pumpAndSettle();

    expect(find.text('High'), findsOneWidget); // recomputed live: 20 > 17.5 → 'H'
    expect(find.text('Low'), findsNothing); // the seeded 'L' has been replaced by the compute
  });

  testWidgets(
      'W-8: a coded row whose persisted valueCodeableCode is NOT among its codedOptions '
      '(value-set drift) renders WITHOUT the dropdown "one item" assertion crash',
      (tester) async {
    // A re-hydrated draft where the stored answer ('indeterminate') is no longer in the fetched value
    // set [reactive, non-reactive] — the exact value-set drift the Wave-2 fix guards. Without the
    // guard, DropdownButtonFormField(initialValue: 'indeterminate') trips its "value must match
    // exactly one item" assertion during build (debug crash) / blanks (release).
    const drifted = LabResultDraft(
      orderId: 'o1',
      diagnosticReportId: 'r1',
      serviceRequestId: 'o1',
      testLabel: 'Hepatitis B Surface Antigen',
      priority: OrderPriority.routine,
      patientAppId: 'WMI-0007',
      rows: [
        AnalyteRow(
          codeSystem: 'http://loinc.org',
          codeCode: '5195-3',
          display: 'HBsAg',
          valueType: LabValueType.codeable,
          valueCodeableSystem: 'urn:wumi:lab-answer',
          valueCodeableCode: 'indeterminate', // ← drift: NOT one of codedOptions below
          valueCodeableDisplay: 'Indeterminate',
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
    final repo = _MockLabResultRepository();
    when(() => repo.loadDraft(any())).thenAnswer((_) async => drifted);

    await tester.pumpWidget(host(
      repo: repo,
      child: const LabResultEntryScreen(orderId: 'o1'),
    ));
    await tester.pump();
    await tester.pumpAndSettle();

    // The screen built with NO dropdown assertion (the guard fell back to a null selection); without
    // the guard this pumpWidget would have recorded the "value must match exactly one item" error.
    expect(tester.takeException(), isNull);
    // The coded field still rendered (empty/null selection, not a crash).
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(find.text('HBsAg'), findsOneWidget);
  });

  testWidgets('tap-to-expand reveals the value-type + range + note controls',
      (tester) async {
    final repo = _MockLabResultRepository();
    when(() => repo.loadDraft(any())).thenAnswer((_) async => _cbcDraft());

    await tester.pumpWidget(host(
      repo: repo,
      child: const LabResultEntryScreen(orderId: 'o1'),
    ));
    await tester.pump();
    await tester.pumpAndSettle();

    // Collapsed — the override/note controls are hidden.
    expect(find.text('Interpretation'), findsNothing);

    // Expand the Hemoglobin row.
    await tester.tap(find.text('Hemoglobin'));
    await tester.pumpAndSettle();

    expect(find.text('Value type'), findsOneWidget);
    expect(find.text('Interpretation'), findsOneWidget); // override picker
    expect(find.text('Note'), findsOneWidget); // per-analyte note (C12)
    expect(find.text('Auto'), findsOneWidget); // clear-override option
  });

  // C15 — the Add-analyte path must fetch the coded value set so a manually-added
  // coded test (e.g. HCV-Ab) auto-becomes a Reactive/Non-reactive dropdown, exactly
  // like the panel-seed path — NOT a dead-end numeric line with "no coded options".
  group('LabResultNotifier.addAnalyte fetches the coded value set (C15)', () {
    late _MockLabResultRepository repo;

    setUp(() {
      repo = _MockLabResultRepository();
      when(() => repo.loadDraft(any())).thenAnswer((_) async => _cbcDraft());
    });

    ProviderContainer makeContainer() {
      final c = ProviderContainer(
        overrides: [labResultRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('a CODED analyte auto-becomes codeable with its Reactive/Non-reactive '
        'options', () async {
      // HCV-Ab (16128-1) HAS a value set — the mocked loader returns its 2 answers.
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
      final c = makeContainer();
      await c.read(labResultProvider('o1').future); // build → loadDraft

      await c.read(labResultProvider('o1').notifier).addAnalyte(
          system: 'http://loinc.org', code: '16128-1', display: 'HCV Ab');

      final row = c
          .read(labResultProvider('o1'))
          .value!
          .rowFor('http://loinc.org|16128-1')!;
      expect(row.valueType, LabValueType.codeable);
      expect(row.codedOptions.length, 2);
      verify(() => repo.loadValueSet('16128-1')).called(1);
    });

    test('a NON-coded analyte (empty value set) stays a quantity line', () async {
      // Glucose (2345-7) has NO value set → empty options → numeric line.
      when(() => repo.loadValueSet('2345-7')).thenAnswer((_) async => const []);
      final c = makeContainer();
      await c.read(labResultProvider('o1').future);

      await c.read(labResultProvider('o1').notifier).addAnalyte(
          system: 'http://loinc.org', code: '2345-7', display: 'Glucose');

      final row = c
          .read(labResultProvider('o1'))
          .value!
          .rowFor('http://loinc.org|2345-7')!;
      expect(row.valueType, LabValueType.quantity);
      expect(row.codedOptions, isEmpty);
    });
  });
}
