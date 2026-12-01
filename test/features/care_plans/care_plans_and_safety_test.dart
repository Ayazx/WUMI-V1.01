import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/care_plans/care_plan_models.dart';
import 'package:wumi_health/features/care_plans/care_plan_providers.dart';
import 'package:wumi_health/features/care_plans/widgets/care_plans_card.dart';
import 'package:wumi_health/features/clinician/data/prescription_safety_checker.dart';

Map<String, dynamic> _carePlanJson({
  String id = 'plan-1',
  String patientId = 'pat-1',
  String facilityId = 'fac-1',
  String? facilityName = 'Wumi Dev Clinic',
  String? authoredByName = 'Dr. Sana Tariq',
  String title = 'Type 2 Diabetes Glycaemic Control',
  String? conditionCode = 'E11.9',
  String category = 'diabetes',
  String status = 'active',
  String targetMetric = 'HbA1c',
  String targetValue = '< 7.0 %',
  String? currentValue = '6.7 %',
  int reviewIntervalDays = 90,
  String nextReviewDate = '2027-01-15',
  String careInstructions =
      'Continue Metformin 500mg twice daily with meals and repeat HbA1c every 3 months.',
  bool isOverdue = false,
  String createdAt = '2026-11-20T09:15:00Z',
  String updatedAt = '2026-12-01T10:30:00Z',
}) =>
    <String, dynamic>{
      'id': id,
      'patient_id': patientId,
      'facility_id': facilityId,
      'facility_name': facilityName,
      'authored_by_name': authoredByName,
      'title': title,
      'condition_code': conditionCode,
      'category': category,
      'status': status,
      'target_metric': targetMetric,
      'target_value': targetValue,
      'current_value': currentValue,
      'review_interval_days': reviewIntervalDays,
      'next_review_date': nextReviewDate,
      'care_instructions': careInstructions,
      'is_overdue': isOverdue,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };

void _setMobileViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('ClinicalCarePlan JSON parsing & domain helpers', () {
    test('parses complete 0217 JSONB envelope accurately', () {
      final plan = ClinicalCarePlan.fromJson(_carePlanJson());

      expect(plan.id, 'plan-1');
      expect(plan.patientId, 'pat-1');
      expect(plan.facilityId, 'fac-1');
      expect(plan.facilityName, 'Wumi Dev Clinic');
      expect(plan.authoredByName, 'Dr. Sana Tariq');
      expect(plan.title, 'Type 2 Diabetes Glycaemic Control');
      expect(plan.conditionCode, 'E11.9');
      expect(plan.category, CarePlanCategory.diabetes);
      expect(plan.status, CarePlanStatus.active);
      expect(plan.targetMetric, 'HbA1c');
      expect(plan.targetValue, '< 7.0 %');
      expect(plan.currentValue, '6.7 %');
      expect(plan.hasCurrentValue, isTrue);
      expect(plan.reviewIntervalDays, 90);
      expect(plan.nextReviewDate, DateTime(2027, 1, 15));
      expect(
        plan.careInstructions,
        'Continue Metformin 500mg twice daily with meals and repeat HbA1c every 3 months.',
      );
      expect(plan.isOverdue, isFalse);
      expect(plan.isActive, isTrue);
      expect(plan.isTerminal, isFalse);
      expect(plan.createdAt, DateTime.utc(2026, 11, 20, 9, 15));
      expect(plan.updatedAt, DateTime.utc(2026, 12, 1, 10, 30));
    });

    test('parses all 7 CarePlanCategory and 4 CarePlanStatus wire values', () {
      for (final category in CarePlanCategory.values) {
        expect(CarePlanCategory.fromWire(category.wireValue), category);
      }
      expect(CarePlanCategory.fromWire('unknown_domain'), CarePlanCategory.general);

      for (final status in CarePlanStatus.values) {
        expect(CarePlanStatus.fromWire(status.wireValue), status);
      }
      expect(CarePlanStatus.onHold.isActive, isFalse);
      expect(CarePlanStatus.onHold.isTerminal, isFalse);
      expect(CarePlanStatus.completed.isTerminal, isTrue);
      expect(CarePlanStatus.cancelled.isTerminal, isTrue);
    });

    test('handles empty/null JSON safely without throwing', () {
      final plan = ClinicalCarePlan.fromJson(const <String, dynamic>{});

      expect(plan.id, '');
      expect(plan.patientId, '');
      expect(plan.facilityId, '');
      expect(plan.facilityLabel, 'Care clinic');
      expect(plan.authorLabel, 'Clinician');
      expect(plan.conditionCode, isNull);
      expect(plan.currentValue, isNull);
      expect(plan.hasCurrentValue, isFalse);
      expect(plan.category, CarePlanCategory.general);
      expect(plan.status, CarePlanStatus.active);
      expect(plan.reviewIntervalDays, 30);
      expect(plan.nextReviewDate, isNull);
      expect(plan.isOverdue, isFalse);
      expect(plan.createdAt, isNull);
      expect(plan.updatedAt, isNull);
    });
  });

  group('PatientCarePlansCard at 360x640 (light & dark, zero overflow)', () {
    for (final mode in const <String>['light', 'dark']) {
      testWidgets(
        'renders target vs current goal badges & overdue badge cleanly — $mode',
        (tester) async {
          _setMobileViewport(tester);
          final theme = mode == 'light' ? AppTheme.light : AppTheme.dark;

          final plans = <ClinicalCarePlan>[
            ClinicalCarePlan.fromJson(_carePlanJson(id: 'plan-dm')),
            ClinicalCarePlan.fromJson(
              _carePlanJson(
                id: 'plan-htn',
                title: 'Essential Hypertension Blood Pressure Control',
                conditionCode: 'I10',
                category: 'hypertension',
                targetMetric: 'Blood pressure',
                targetValue: '< 130/80 mmHg',
                currentValue: '124/79 mmHg',
                reviewIntervalDays: 30,
                nextReviewDate: '2026-11-10',
                isOverdue: true,
                careInstructions:
                    'Maintain daily morning antihypertensive regimen and log home BP 3x weekly.',
              ),
            ),
            ClinicalCarePlan.fromJson(
              _carePlanJson(
                id: 'plan-resp',
                title: 'Asthma Peak Flow Monitoring',
                conditionCode: 'J45.909',
                category: 'respiratory',
                status: 'on_hold',
                targetMetric: 'Peak expiratory flow',
                targetValue: '> 420 L/min',
                currentValue: null,
                reviewIntervalDays: 60,
                nextReviewDate: '2027-02-01',
                isOverdue: false,
                careInstructions:
                    'Record morning peak flow before bronchodilator and avoid dust triggers.',
              ),
            ),
          ];

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                myCarePlansProvider.overrideWith((ref) async => plans),
              ],
              child: MaterialApp(
                theme: theme,
                home: const Scaffold(
                  body: SingleChildScrollView(
                    padding: EdgeInsets.all(12),
                    child: PatientCarePlansCard(),
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();

          expect(find.text('Chronic care plans'), findsOneWidget);
          expect(find.text('2 active · 1 overdue'), findsOneWidget);
          expect(find.text('Type 2 Diabetes Glycaemic Control'), findsOneWidget);
          expect(
            find.text('Essential Hypertension Blood Pressure Control'),
            findsOneWidget,
          );
          expect(find.text('Target: < 7.0 %'), findsOneWidget);
          expect(find.text('Current: 6.7 %'), findsOneWidget);
          expect(find.text('Target: < 130/80 mmHg'), findsOneWidget);
          expect(find.text('Current: 124/79 mmHg'), findsOneWidget);
          expect(find.text('Current: Pending'), findsOneWidget);
          expect(find.text('Overdue review'), findsOneWidget);
          expect(find.text('Diabetes'), findsOneWidget);
          expect(find.text('Hypertension'), findsOneWidget);
          expect(find.text('On hold'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'silentOnError collapses cleanly on error or empty list',
      (tester) async {
        _setMobileViewport(tester);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              myCarePlansProvider.overrideWith(
                (ref) async => throw StateError('uninitialized supabase'),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                body: PatientCarePlansCard(silentOnError: true),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('Chronic care plans'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'shows calm error card with Retry when silentOnError is false',
      (tester) async {
        _setMobileViewport(tester);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              myCarePlansProvider.overrideWith(
                (ref) async => throw StateError('network offline'),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark,
              home: const Scaffold(
                body: PatientCarePlansCard(silentOnError: false),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('Chronic care plans'), findsOneWidget);
        expect(find.text('Care plans unavailable right now.'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'expands and collapses list when plan count exceeds maxVisible',
      (tester) async {
        _setMobileViewport(tester);
        final plans = List<ClinicalCarePlan>.generate(
          4,
          (i) => ClinicalCarePlan.fromJson(
            _carePlanJson(
              id: 'plan-$i',
              title: 'Care Plan Number ${i + 1}',
            ),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              myCarePlansProvider.overrideWith((ref) async => plans),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                body: SingleChildScrollView(
                  padding: EdgeInsets.all(12),
                  child: PatientCarePlansCard(maxVisible: 2),
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('Care Plan Number 1'), findsOneWidget);
        expect(find.text('Care Plan Number 3'), findsNothing);
        expect(find.text('Show all (4)'), findsOneWidget);

        await tester.ensureVisible(find.text('Show all (4)'));
        await tester.tap(find.text('Show all (4)'));
        await tester.pumpAndSettle();

        expect(find.text('Care Plan Number 4'), findsOneWidget);
        expect(find.text('Show fewer'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('CreateCarePlanSheet at 360x640 (light & dark, zero overflow)', () {
    for (final mode in const <String>['light', 'dark']) {
      testWidgets(
        'validates constraints and submits payload cleanly — $mode',
        (tester) async {
          _setMobileViewport(tester);
          final theme = mode == 'light' ? AppTheme.light : AppTheme.dark;

          CreateCarePlanPayload? captured;

          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: CreateCarePlanSheet(
                    facilityId: 'fac-1',
                    initialPatientId: 'pat-1',
                    initialPatientName: 'Dev Patient',
                    onSubmit: (payload) async {
                      captured = payload;
                    },
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();

          expect(find.text('New chronic care plan'), findsOneWidget);
          expect(find.text('Dev Patient'), findsOneWidget);

          // Invalid short instructions & out-of-range interval must be rejected.
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Plan title'),
            'Hypertension BP Control',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Target metric'),
            'Blood pressure',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Target value'),
            '< 130/80 mmHg',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Review interval (days)'),
            '3',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Care instructions'),
            'Too short',
          );

          await tester.ensureVisible(find.text('Save care plan'));
          await tester.tap(find.text('Save care plan'));
          await tester.pumpAndSettle();

          expect(
            find.text('Enter an interval between 7 and 365 days.'),
            findsOneWidget,
          );
          expect(
            find.text('Care instructions must be at least 10 characters.'),
            findsOneWidget,
          );
          expect(captured, isNull);

          // Fix interval & instructions and supply optional fields.
          await tester.enterText(
            find.widgetWithText(TextFormField, 'ICD-10 code (optional)'),
            'I10',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Current value'),
            '124/79 mmHg',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Review interval (days)'),
            '30',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Care instructions'),
            'Check home blood pressure three times weekly and maintain low sodium intake.',
          );

          await tester.ensureVisible(find.text('Save care plan'));
          await tester.tap(find.text('Save care plan'));
          await tester.pumpAndSettle();

          expect(captured, isNotNull);
          expect(captured!.patientId, 'pat-1');
          expect(captured!.facilityId, 'fac-1');
          expect(captured!.title, 'Hypertension BP Control');
          expect(captured!.conditionCode, 'I10');
          expect(captured!.targetMetric, 'Blood pressure');
          expect(captured!.targetValue, '< 130/80 mmHg');
          expect(captured!.currentValue, '124/79 mmHg');
          expect(captured!.reviewIntervalDays, 30);
          expect(
            captured!.careInstructions,
            'Check home blood pressure three times weekly and maintain low sodium intake.',
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('PrescriptionSafetyChecker — allergies, cross-reactivity & duplicates', () {
    test('extractGenericRoots strips dosage strengths and pharmaceutical forms', () {
      expect(
        PrescriptionSafetyChecker.genericRoots(
          'Amoxicillin/clavulanate 625mg tablet',
        ),
        <String>['amoxicillin', 'clavulanate'],
      );
      expect(
        extractGenericRoots('Metformin hydrochloride 500mg extended release'),
        <String>['metformin'],
      );
    });

    test('detects direct allergy match accurately', () {
      final result = PrescriptionSafetyChecker.evaluate(
        draftMedication: 'Ibuprofen 400mg tablet',
        allergies: const <String>['Ibuprofen'],
        currentMedications: const <String>[],
      );

      expect(result.hasAllergyAlerts, isTrue);
      expect(result.allergyAlerts, hasLength(1));
      expect(result.allergyAlerts.first.kind, AllergyMatchKind.direct);
      expect(result.allergyAlerts.first.recordedAllergy, 'Ibuprofen');
      expect(result.allergyAlerts.first.drugClass, isNull);
      expect(result.allergyAlerts.first.matchedTerm, 'ibuprofen');
    });

    test('Class 1: detects β-lactam / Penicillin cross-reactivity', () {
      final result = evaluatePrescriptionSafety(
        draftMedication: 'Augmentin 625mg tablet',
        allergies: const <String>['Penicillin'],
        currentMedications: const <String>[],
      );

      expect(result.allergyAlerts, hasLength(1));
      expect(result.allergyAlerts.first.kind, AllergyMatchKind.crossReactivity);
      expect(result.allergyAlerts.first.drugClass, 'β-lactam / Penicillin');
      expect(result.allergyAlerts.first.matchedTerm, 'augmentin');
    });

    test('Class 2: detects Sulfa / Sulfonamide cross-reactivity', () {
      final result = evaluatePrescriptionSafety(
        draftMedication: 'Septran DS 960mg tablet',
        allergies: const <String>['Sulfa drugs'],
        currentMedications: const <String>[],
      );

      expect(result.allergyAlerts, hasLength(1));
      expect(result.allergyAlerts.first.kind, AllergyMatchKind.crossReactivity);
      expect(result.allergyAlerts.first.drugClass, 'Sulfa / Sulfonamide');
      expect(result.allergyAlerts.first.matchedTerm, 'septran');
    });

    test('Class 3: detects NSAID / Aspirin cross-reactivity', () {
      final result = evaluatePrescriptionSafety(
        draftMedication: 'Diclofenac sodium 50mg tablet',
        allergies: const <String>['Aspirin'],
        currentMedications: const <String>[],
      );

      expect(result.allergyAlerts, hasLength(1));
      expect(result.allergyAlerts.first.kind, AllergyMatchKind.crossReactivity);
      expect(result.allergyAlerts.first.drugClass, 'NSAID / Aspirin');
      expect(result.allergyAlerts.first.matchedTerm, 'diclofenac');
    });

    test('Class 4: detects Cephalosporin cross-reactivity', () {
      final result = evaluatePrescriptionSafety(
        draftMedication: 'Ceftriaxone 1g IV injection',
        allergies: const <String>['Cephalosporin'],
        currentMedications: const <String>[],
      );

      expect(result.allergyAlerts, hasLength(1));
      expect(result.allergyAlerts.first.kind, AllergyMatchKind.crossReactivity);
      expect(result.allergyAlerts.first.drugClass, 'Cephalosporin');
      expect(result.allergyAlerts.first.matchedTerm, 'ceftriaxone');
    });

    test('Class 5: detects Macrolide cross-reactivity', () {
      final result = evaluatePrescriptionSafety(
        draftMedication: 'Azithromycin 500mg capsule',
        allergies: const <String>['Erythromycin'],
        currentMedications: const <String>[],
      );

      expect(result.allergyAlerts, hasLength(1));
      expect(result.allergyAlerts.first.kind, AllergyMatchKind.crossReactivity);
      expect(result.allergyAlerts.first.drugClass, 'Macrolide');
      expect(result.allergyAlerts.first.matchedTerm, 'azithromycin');
    });

    test('detects duplicate generic active therapy across dosages', () {
      final result = evaluatePrescriptionSafety(
        draftMedication: 'Metformin 850mg SR tablet',
        allergies: const <String>[],
        currentMedications: const <String>[
          'Metformin 500mg tablet',
          'Amlodipine 5mg tablet',
        ],
      );

      expect(result.hasAllergyAlerts, isFalse);
      expect(result.hasDuplicateAlerts, isTrue);
      expect(result.duplicateAlerts, hasLength(1));
      expect(
        result.duplicateAlerts.first.existingMedication,
        'Metformin 500mg tablet',
      );
      expect(result.duplicateAlerts.first.genericRoot, 'metformin');
    });

    test('returns zero alerts for safe medication or too-short draft', () {
      final safe = evaluatePrescriptionSafety(
        draftMedication: 'Paracetamol 500mg tablet',
        allergies: const <String>['Penicillin', 'Sulfa'],
        currentMedications: const <String>['Metformin 500mg tablet'],
      );
      expect(safe.hasAnyAlerts, isFalse);
      expect(safe.allergyAlerts, isEmpty);
      expect(safe.duplicateAlerts, isEmpty);

      final shortDraft = evaluatePrescriptionSafety(
        draftMedication: 'Am',
        allergies: const <String>['Amoxicillin'],
        currentMedications: const <String>['Amoxicillin 500mg'],
      );
      expect(shortDraft.hasAnyAlerts, isFalse);
    });
  });
}
