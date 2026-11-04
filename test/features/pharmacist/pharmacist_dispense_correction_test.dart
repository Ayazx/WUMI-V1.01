import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/core/widgets/status_pill.dart';
import 'package:wumi_health/features/pharmacist/data/pharmacy_dispense_repository.dart';
import 'package:wumi_health/features/pharmacist/domain/medication_safety.dart';
import 'package:wumi_health/features/pharmacist/domain/pharmacy_prescription_detail.dart';
import 'package:wumi_health/features/pharmacist/presentation/pharmacist_dispense_screen.dart';
import 'package:wumi_health/features/pharmacist/providers/pharmacy_dispense_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 06-13 gap-closure — the D6-17 "Correct a dispense → entered-in-error" affordance
// (required by 06-11-PLAN + 06-UI-SPEC §3, called 0× in lib/ before this — M-045). The
// dispense screen renders the fill history from api_get_dispense_draft's `dispenses`
// array: a `completed` fill shows a destructive "Correct a dispense" affordance and an
// `entered-in-error` fill renders the corrected state (no affordance). Confirming the
// sheet REACHES api_mark_dispense_entered_in_error via the keepAlive repository — the
// property whose ABSENCE was the shipped defect (a server-tested RPC no UI called).

class _MockRepo extends Mock implements PharmacyDispenseRepository {}

PharmacyPrescriptionDetail _detail() =>
    PharmacyPrescriptionDetail.fromJson(const <String, dynamic>{
      'id': 'rx1',
      'accepted': true,
      'patient_app_id': 'WMH-7001',
      'medication_code_display': 'Amoxicillin 500 mg',
      'dispense_quantity': 30,
      'refills_allowed': 0,
      'priority': 'routine',
    });

// Two fills: one live (completed → correctable) and one already corrected.
DispenseFillState _fillState() =>
    DispenseFillState.fromJson(const <String, dynamic>{
      'prescription_status': 'active',
      'dispense_quantity': 30,
      'dispense_unit': 'tablet',
      'fills_authorized': 1,
      'fill_number_next': 1,
      'balance_this_fill': 20,
      'dispensed_total': 10,
      'dispense_count': 1,
      'refills_remaining': 0,
      'dispenses': <Map<String, dynamic>>[
        {
          'id': 'disp-completed',
          'status': 'completed',
          'quantity_value': 10,
          'quantity_unit': 'tablet',
          'fill_number': 1,
          'handed_over_at': '2026-07-14T09:20:00Z',
        },
        {
          'id': 'disp-corrected',
          'status': 'entered-in-error',
          'quantity_value': 5,
          'quantity_unit': 'tablet',
          'fill_number': 1,
          'handed_over_at': '2026-07-13T09:20:00Z',
        },
      ],
    });

MedicationSafetyResult _allClear() =>
    MedicationSafetyResult.fromJson(const <String, dynamic>{
      'all_clear': true,
      'checked': {'allergies': 0, 'active_meds': 0},
      'coverage': {
        'record_access': 'granted',
        'allergy_access': 'granted',
        'active_meds_in_union': 0,
      },
      'findings': [],
      'result_digest': 'digest0',
    });

void main() {
  setUpAll(() {
    // The dispense stub matches interactionAck with any(); mocktail needs a fallback
    // for this non-nullable collection type (primitives like num/String are built-in).
    registerFallbackValue(<Map<String, String>>[]);
  });

  Widget host(PharmacyDispenseRepository repo) => ProviderScope(
        overrides: [
          pharmacyDispenseRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: const [Locale('en'), Locale('ur')],
          home: const PharmacistDispenseScreen(prescriptionId: 'rx1'),
        ),
      );

  void stubBootstrap(_MockRepo repo) {
    when(() => repo.openDetail(any())).thenAnswer((_) async => _detail());
    when(() => repo.loadFillState(any())).thenAnswer((_) async => _fillState());
    when(() => repo.previewSafety(any(),
            dispensedIngredientRxcuis:
                any(named: 'dispensedIngredientRxcuis')))
        .thenAnswer((_) async => _allClear());
  }

  // A tall viewport so the whole single-scroll form (header + safety panel + the three
  // sections, the fill history LAST) is laid out and its elements are built — a ListView
  // does not build off-screen children, so a short default surface would leave the fill
  // section unbuilt and unfindable.
  Future<void> pump(WidgetTester tester, PharmacyDispenseRepository repo) async {
    tester.view.physicalSize = const Size(1200, 5000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(host(repo));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'renders fill history: a completed fill offers "Correct a dispense", a corrected fill does not',
      (tester) async {
    final repo = _MockRepo();
    stubBootstrap(repo);

    await pump(tester, repo);

    // The section header + both fills' status chips render.
    expect(find.text('Dispense history'), findsOneWidget);
    expect(
      find.descendant(
          of: find.byType(StatusPill), matching: find.text('Dispensed')),
      findsOneWidget,
    );
    expect(
      find.descendant(
          of: find.byType(StatusPill), matching: find.text('Corrected')),
      findsOneWidget,
    );

    // The correction affordance appears EXACTLY once — on the completed fill only
    // (the corrected fill carries no affordance, UI-SPEC §3).
    expect(find.text('Correct a dispense'), findsOneWidget);
  });

  testWidgets(
      'confirming the correction sheet reaches api_mark_dispense_entered_in_error with the fill id',
      (tester) async {
    final repo = _MockRepo();
    stubBootstrap(repo);
    when(() => repo.markDispenseEnteredInError(any(),
        reason: any(named: 'reason'))).thenAnswer((_) async {});

    await pump(tester, repo);

    await tester.ensureVisible(find.text('Correct a dispense'));
    await tester.tap(find.text('Correct a dispense'));
    await tester.pumpAndSettle();

    // The sheet copy is verbatim UI-SPEC §3.
    expect(find.text('Correct this dispense?'), findsOneWidget);
    expect(find.text('Correct dispense'), findsOneWidget);
    expect(find.text('Keep it'), findsOneWidget);

    // Confirm → the RPC is reached with the completed fill's id.
    await tester.tap(find.text('Correct dispense'));
    await tester.pumpAndSettle();

    verify(() => repo.markDispenseEnteredInError('disp-completed',
        reason: any(named: 'reason'))).called(1);
  });

  testWidgets('"Keep it" dismisses without calling the correction RPC',
      (tester) async {
    final repo = _MockRepo();
    stubBootstrap(repo);
    when(() => repo.markDispenseEnteredInError(any(),
        reason: any(named: 'reason'))).thenAnswer((_) async {});

    await pump(tester, repo);

    await tester.ensureVisible(find.text('Correct a dispense'));
    await tester.tap(find.text('Correct a dispense'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();

    verifyNever(() => repo.markDispenseEnteredInError(any(),
        reason: any(named: 'reason')));
  });

  // Stale-state regression (on-device UAT, 2026-07-21): a successful dispense must
  // hard-RELOAD the keepAlive draft so the next open reflects the new fill (the
  // "Dispensed n×" counter, the Dispense history incl. this fill + its D6-17
  // correction, the reopened balance) — otherwise the keepAlive build() state
  // survives the pop and the next open shows "Dispensed 0×" / no history until an app
  // restart. The fix mirrors correctFill's M-032 ordering: POP first, THEN reload.
  //
  // Proven via the fill-state read count: build() calls loadFillState once at
  // bootstrap; the post-success reload re-runs build() → a SECOND loadFillState.
  // mocktail's verify() consumes prior invocations, so the second called(1) counts
  // ONLY the reload — which is 0 (a FAILING assertion) without the fix.
  testWidgets(
      'a successful dispense reloads the keepAlive draft (pop-before-reload, M-032)',
      (tester) async {
    final repo = _MockRepo();
    stubBootstrap(repo);
    when(() => repo.dispense(
          medicationRequestId: any(named: 'medicationRequestId'),
          quantityValue: any(named: 'quantityValue'),
          quantityUnit: any(named: 'quantityUnit'),
          dispensedBrandText: any(named: 'dispensedBrandText'),
          dispensedIngredientRxcuis: any(named: 'dispensedIngredientRxcuis'),
          interactionAck: any(named: 'interactionAck'),
          interactionOverrideNote: any(named: 'interactionOverrideNote'),
          expectedResultDigest: any(named: 'expectedResultDigest'),
          idempotencyKey: any(named: 'idempotencyKey'),
          stepupPassword: any(named: 'stepupPassword'),
        )).thenAnswer(
        (_) async => const DispenseResult(dispensed: true, fillComplete: false));

    await pump(tester, repo);

    // Bootstrap loaded the fill state exactly once (consume that invocation).
    verify(() => repo.loadFillState(any())).called(1);

    // Dispense: tap the CTA, then confirm the server-verified re-auth sheet.
    await tester.tap(find.text('Dispense medication'));
    await tester.pumpAndSettle();
    expect(find.text('Dispense this medication?'), findsOneWidget); // re-auth sheet

    await tester.enterText(
        find.widgetWithText(TextField, 'Confirm your password'), 'hunter2');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Dispense'));
    await tester.pumpAndSettle();

    // The write landed exactly once (idempotency/re-auth path untouched)...
    verify(() => repo.dispense(
          medicationRequestId: any(named: 'medicationRequestId'),
          quantityValue: any(named: 'quantityValue'),
          quantityUnit: any(named: 'quantityUnit'),
          dispensedBrandText: any(named: 'dispensedBrandText'),
          dispensedIngredientRxcuis: any(named: 'dispensedIngredientRxcuis'),
          interactionAck: any(named: 'interactionAck'),
          interactionOverrideNote: any(named: 'interactionOverrideNote'),
          expectedResultDigest: any(named: 'expectedResultDigest'),
          idempotencyKey: any(named: 'idempotencyKey'),
          stepupPassword: any(named: 'stepupPassword'),
        )).called(1);

    // ...and the FIX: the keepAlive draft hard-reloaded post-pop → a SECOND
    // loadFillState. Without the reload this is 0 and the assertion FAILS.
    verify(() => repo.loadFillState(any())).called(1);
  });
}
