import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/clinician/prescribe/data/prescribe_repository.dart';
import 'package:wumi_health/features/clinician/prescribe/domain/prescription_draft.dart';
import 'package:wumi_health/features/clinician/prescribe/presentation/prescribe_screen.dart';
import 'package:wumi_health/features/clinician/prescribe/providers/prescribe_provider.dart';
import 'package:wumi_health/features/clinician/record/data/clinician_record_repository.dart';
import 'package:wumi_health/features/clinician/record/domain/clinician_summary.dart';
import 'package:wumi_health/features/clinician/record/providers/clinician_record_provider.dart';
import 'package:wumi_health/features/pharmacist/domain/medication_safety.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// ════════════════════════════════════════════════════════════════════════════
// Phase-4 Plan 06 (RX-01 / D4-26) — the prescribe-time allergy safety gate
// (composition ⑧). Two layers of proof:
//   1. the PURE client-side matcher (matchedAllergens) — incl. the founder-approved
//      demo case (Amoxicillin ↔ a Penicillin allergy, a class cross-reactivity a
//      substring match would miss);
//   2. the SCREEN gate — the passive amber banner always shows; a match raises the
//      active red alert + DISABLES Prescribe until the recorded override checkbox;
//      checking it enables Prescribe and the recorded override (flag + reason)
//      reaches the RPC.
// ════════════════════════════════════════════════════════════════════════════

class _MockPrescribeRepository extends Mock implements PrescribeRepository {}

class _MockClinicianRecordRepository extends Mock
    implements ClinicianRecordRepository {}

const _amoxicillin = SelectedMedication(
  codeSystem: 'http://www.nlm.nih.gov/research/umls/rxnorm',
  codeCode: '723',
  display: 'Amoxicillin 500 mg',
);

void main() {
  // ── (1) The pure client-side matcher ─────────────────────────────────────
  const coAmoxiclav = SelectedMedication(
    codeSystem: 'urn:wumi:formulary',
    codeCode: 'COAMOX-625',
    display: 'Amoxicillin/clavulanate 625mg tablet',
  );
  const metformin = SelectedMedication(
    codeSystem: 'http://www.nlm.nih.gov/research/umls/rxnorm',
    codeCode: '6809',
    display: 'Metformin 850mg tablet',
  );
  const cotrimoxazole = SelectedMedication(display: 'Co-trimoxazole 480mg');
  const ibuprofen = SelectedMedication(display: 'Ibuprofen 400mg');

  group('matchedAllergens (D4-26 client-side match)', () {
    test('a penicillin-class drug matches a "Penicillin" allergy '
        '(cross-reactivity — the comp ⑧ demo)', () {
      expect(matchedAllergens(_amoxicillin, ['Penicillin']), ['Penicillin']);
      expect(matchedAllergens(coAmoxiclav, ['Penicillin']), ['Penicillin']);
    });

    test('a sulfonamide drug matches a "Sulfa" allergy (cross-reactivity)', () {
      expect(matchedAllergens(cotrimoxazole, ['Sulfa']), ['Sulfa']);
    });

    test('a direct-name allergy matches its drug (either direction)', () {
      expect(matchedAllergens(metformin, ['Metformin']), ['Metformin']);
    });

    test('a non-reacting drug does NOT match', () {
      expect(matchedAllergens(ibuprofen, ['Penicillin', 'Sulfa']), isEmpty);
    });

    test('an unrelated allergen (e.g. dust mite) never false-matches a drug', () {
      expect(matchedAllergens(_amoxicillin, ['Dust mite']), isEmpty);
    });

    test('a null medication or empty allergen list yields no match', () {
      expect(matchedAllergens(null, ['Penicillin']), isEmpty);
      expect(matchedAllergens(_amoxicillin, const []), isEmpty);
      expect(matchedAllergens(_amoxicillin, ['  ']), isEmpty);
    });

    test('multiple matching allergens are all returned', () {
      expect(
        matchedAllergens(coAmoxiclav, ['Penicillin', 'Clavulanate', 'Sulfa']),
        containsAll(<String>['Penicillin', 'Clavulanate']),
      );
    });
  });

  // ── (2) The prescribe screen gate (composition ⑧) ────────────────────────
  const args = (
    encounterId: 'enc-1',
    priorPrescriptionId: null,
    partOfEncounterId: null,
    episodeOfCareId: null,
  );

  late _MockPrescribeRepository repo;
  late _MockClinicianRecordRepository recordRepo;

  setUpAll(() {
    registerFallbackValue(const SelectedMedication(display: 'x'));
    registerFallbackValue(<String>[]);
  });

  // The D6-09 prescribe-time RX-02 advisory check the screen now fires when an
  // RxNorm-coded drug is picked (plan 06-12). Default to a clean all-clear so the
  // advisory panel renders without a fail-closed Retry button (which would add a
  // second FilledButton and break submitButton's `.first`). A test that wants the
  // fail-closed shape can re-stub it to throw.
  void stubSafety() {
    when(() => repo.checkCandidateSafety(
          patientId: any(named: 'patientId'),
          candidateIngredientRxcuis: any(named: 'candidateIngredientRxcuis'),
        )).thenAnswer((_) async => const MedicationSafetyResult(
          allClear: true,
          checkedAllergies: 0,
          checkedActiveMeds: 0,
          coverage: SafetyCoverage(recordAccess: 'granted', allergyAccess: 'granted'),
          findings: [],
          resultDigest: 'clear',
        ));
  }

  setUp(() {
    repo = _MockPrescribeRepository();
    recordRepo = _MockClinicianRecordRepository();
    stubSafety();
  });

  ClinicianSummary summaryWith(List<String> allergens) => ClinicianSummary(
        allergies: [
          for (var i = 0; i < allergens.length; i++)
            SummaryCodedFact(id: 'a$i', codeDisplay: allergens[i], asserter: 'patient'),
        ],
        access: const SummaryAccess(),
      );

  void stubSummary(List<String> allergens) {
    when(() => recordRepo.loadSummary(
          any(),
          correlationId: any(named: 'correlationId'),
          errorMessage: any(named: 'errorMessage'),
        )).thenAnswer((_) async => summaryWith(allergens));
  }

  void stubPrescribeOk() {
    when(() => repo.createPrescription(
          encounterId: any(named: 'encounterId'),
          system: any(named: 'system'),
          code: any(named: 'code'),
          display: any(named: 'display'),
          doseQuantity: any(named: 'doseQuantity'),
          doseUnit: any(named: 'doseUnit'),
          route: any(named: 'route'),
          frequency: any(named: 'frequency'),
          durationDays: any(named: 'durationDays'),
          dispenseQuantity: any(named: 'dispenseQuantity'),
          refillsAllowed: any(named: 'refillsAllowed'),
          instructions: any(named: 'instructions'),
          priorPrescriptionId: any(named: 'priorPrescriptionId'),
          allergyOverride: any(named: 'allergyOverride'),
          allergyOverrideReason: any(named: 'allergyOverrideReason'),
        )).thenAnswer((_) async {});
  }

  ProviderContainer makeContainer() {
    final c = ProviderContainer(
      // Disable Riverpod 3's automatic error-retry so a failed clinician-summary
      // fetch does not leave a pending backoff Timer at teardown (and stays in the
      // error state the fail-open test asserts on).
      retry: (_, __) => null,
      overrides: [
        prescribeRepositoryProvider.overrideWithValue(repo),
        clinicianRecordRepositoryProvider.overrideWithValue(recordRepo),
        canPrescribeProvider.overrideWith((ref) => Future.value(true)),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Widget app(ProviderContainer c) => UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PrescribeScreen(
            encounterId: 'enc-1',
            patientId: 'pat-1',
          ),
        ),
      );

  // A tall surface so the whole single-scroll form (incl. the bottom override
  // checkbox) is laid out — the ClinicalFormScaffold's ListView builds lazily, so an
  // off-screen child would not be in the element tree.
  Future<void> pumpScreen(WidgetTester tester, ProviderContainer c) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(c));
    await tester.pumpAndSettle();
  }

  FilledButton prescribeButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.ancestor(
        of: find.text('Prescribe'),
        matching: find.byType(FilledButton),
      ));

  // The single sticky submit button — found regardless of its label (it reads
  // "Checking allergies…" while the summary loads). No other FilledButton exists on
  // the prescribe form (the error banner's Retry is a TextButton).
  FilledButton submitButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byType(FilledButton).first);

  void verifyNoPrescribeCall() {
    verifyNever(() => repo.createPrescription(
          encounterId: any(named: 'encounterId'),
          system: any(named: 'system'),
          code: any(named: 'code'),
          display: any(named: 'display'),
          doseQuantity: any(named: 'doseQuantity'),
          doseUnit: any(named: 'doseUnit'),
          route: any(named: 'route'),
          frequency: any(named: 'frequency'),
          durationDays: any(named: 'durationDays'),
          dispenseQuantity: any(named: 'dispenseQuantity'),
          refillsAllowed: any(named: 'refillsAllowed'),
          instructions: any(named: 'instructions'),
          priorPrescriptionId: any(named: 'priorPrescriptionId'),
          allergyOverride: any(named: 'allergyOverride'),
          allergyOverrideReason: any(named: 'allergyOverrideReason'),
        ));
  }

  void stubSummaryError() {
    when(() => recordRepo.loadSummary(
          any(),
          correlationId: any(named: 'correlationId'),
          errorMessage: any(named: 'errorMessage'),
        )).thenThrow(const ClinicianRecordException('load failed'));
  }

  void stubSummaryLoading() {
    when(() => recordRepo.loadSummary(
          any(),
          correlationId: any(named: 'correlationId'),
          errorMessage: any(named: 'errorMessage'),
        )).thenAnswer((_) => Completer<ClinicianSummary>().future);
  }

  testWidgets('the passive allergies banner always shows the patient allergies '
      'while prescribing', (tester) async {
    stubSummary(['Penicillin', 'Sulfa']);
    final c = makeContainer();
    await pumpScreen(tester, c);

    expect(find.textContaining('Allergies on file'), findsOneWidget);
    expect(find.textContaining('Penicillin'), findsWidgets);
    // No drug picked yet → no active red match alert.
    expect(find.textContaining('Allergy risk'), findsNothing);
  });

  testWidgets('a picked medication whose ingredient matches a patient allergen '
      'raises the ACTIVE (red) warning and DISABLES Prescribe', (tester) async {
    stubSummary(['Penicillin']);
    final c = makeContainer();
    await pumpScreen(tester, c);

    // Pick amoxicillin + fill the required dosage (so only the allergy gate blocks).
    final n = c.read(prescribeProvider(args).notifier)
      ..selectMedication(_amoxicillin)
      ..setDoseQuantity('500')
      ..setDoseUnit('mg');
    await tester.pumpAndSettle();
    expect(n, isNotNull);

    // The active red alert appears (color + icon + TEXT — never color-only).
    expect(find.textContaining('Allergy risk'), findsOneWidget);
    // Prescribe stays DISABLED until the override is recorded (composition ⑧).
    expect(prescribeButton(tester).onPressed, isNull);
  });

  testWidgets('prescribing over a match requires the gated "Prescribe anyway?" '
      'override and RECORDS it (flag + reason reach the RPC)', (tester) async {
    stubSummary(['Penicillin']);
    stubPrescribeOk();
    final c = makeContainer();
    await pumpScreen(tester, c);

    c.read(prescribeProvider(args).notifier)
      ..selectMedication(_amoxicillin)
      ..setDoseQuantity('500')
      ..setDoseUnit('mg');
    await tester.pumpAndSettle();

    // Gated: disabled before the override.
    expect(prescribeButton(tester).onPressed, isNull);

    // Check the recorded-override box (composition ⑧ inline gate).
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();

    // Now enabled → prescribe.
    expect(prescribeButton(tester).onPressed, isNotNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Prescribe'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // The RECORDED override (flag + a non-null reason) reached the RPC.
    final captured = verify(() => repo.createPrescription(
          encounterId: any(named: 'encounterId'),
          system: any(named: 'system'),
          code: any(named: 'code'),
          display: any(named: 'display'),
          doseQuantity: any(named: 'doseQuantity'),
          doseUnit: any(named: 'doseUnit'),
          route: any(named: 'route'),
          frequency: any(named: 'frequency'),
          durationDays: any(named: 'durationDays'),
          dispenseQuantity: any(named: 'dispenseQuantity'),
          refillsAllowed: any(named: 'refillsAllowed'),
          instructions: any(named: 'instructions'),
          priorPrescriptionId: any(named: 'priorPrescriptionId'),
          allergyOverride: captureAny(named: 'allergyOverride'),
          allergyOverrideReason: captureAny(named: 'allergyOverrideReason'),
        )).captured;
    expect(captured[0], isTrue, reason: 'allergy_override must be true');
    expect(captured[1], isNotNull, reason: 'the override reason must be recorded');
    expect(captured[1], contains('Penicillin'));
  });

  testWidgets('a doctor with NO allergy match can prescribe without an override',
      (tester) async {
    stubSummary(const []); // no allergies on file
    stubPrescribeOk();
    final c = makeContainer();
    await pumpScreen(tester, c);

    c.read(prescribeProvider(args).notifier)
      ..selectMedication(_amoxicillin)
      ..setDoseQuantity('500')
      ..setDoseUnit('mg');
    await tester.pumpAndSettle();

    // No allergies → no banner, no gate → Prescribe enabled immediately.
    expect(find.textContaining('Allergy risk'), findsNothing);
    expect(prescribeButton(tester).onPressed, isNotNull);
  });

  // ── (3) The fail-open SAFETY gate (D4-26) — the DB does NOT enforce the allergy
  //    match, so this screen is the sole enforcement point. A summary that is still
  //    LOADING or has ERRORED must NEVER collapse to "no allergies on file" (which
  //    would let a doctor prescribe past an unknown allergy). Prescribe fails CLOSED.
  //    These tests FAIL against the pre-fix `maybeWhen(orElse: () => const [])` code
  //    (which enabled the CTA and let the RPC fire on loading/error). ──────────────
  testWidgets('while the allergy summary is LOADING the Prescribe CTA is disabled '
      '(shows "Checking allergies…") and the RPC is never called', (tester) async {
    stubPrescribeOk();
    stubSummaryLoading();
    final c = makeContainer();
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(c));
    await tester.pump(); // the summary never resolves → stays loading

    // Pick a medicine + fill the required dosage so the ONLY thing blocking is the
    // still-loading allergy check (not a missing dose).
    c.read(prescribeProvider(args).notifier)
      ..selectMedication(_amoxicillin)
      ..setDoseQuantity('500')
      ..setDoseUnit('mg');
    await tester.pump();

    // The CTA shows the "checking…" affordance and is DISABLED (fail closed).
    expect(find.text('Checking allergies…'), findsOneWidget);
    expect(submitButton(tester).onPressed, isNull);
    // The banner is the honest "checking…" caution, NOT "Allergies on file".
    expect(find.textContaining('Allergies on file'), findsNothing);

    // Defense-in-depth: the notifier itself refuses while the state is unresolved.
    final ok = await c
        .read(prescribeProvider(args).notifier)
        .prescribe(allergiesResolved: false);
    expect(ok, isFalse, reason: 'prescribe must refuse while allergies are unresolved');
    verifyNoPrescribeCall();
  });

  testWidgets('when the allergy summary ERRORS the Prescribe CTA is disabled, a '
      'blocking "couldn\'t check" retry banner shows, and the RPC is never called',
      (tester) async {
    stubPrescribeOk();
    stubSummaryError();
    final c = makeContainer();
    await pumpScreen(tester, c);

    c.read(prescribeProvider(args).notifier)
      ..selectMedication(_amoxicillin)
      ..setDoseQuantity('500')
      ..setDoseUnit('mg');
    await tester.pumpAndSettle();

    // A blocking error banner with Retry — never "no known allergies" / "Allergies on file".
    expect(find.textContaining("Couldn't load this patient's allergies"),
        findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
    expect(find.textContaining('Allergies on file'), findsNothing);

    // Prescribe stays DISABLED (fail closed) — even though a drug + dosage are set.
    expect(prescribeButton(tester).onPressed, isNull);

    // Defense-in-depth: the notifier refuses to submit with an unknown allergy state.
    final ok = await c
        .read(prescribeProvider(args).notifier)
        .prescribe(allergiesResolved: false);
    expect(ok, isFalse);
    verifyNoPrescribeCall();
  });
}
