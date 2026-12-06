import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/features/ed_mar/ed_mar_cards.dart';
import 'package:wumi_health/features/ed_mar/ed_mar_models_and_repository.dart';
import 'package:wumi_health/features/patient_access/patient_access_models_and_repository.dart';
import 'package:wumi_health/features/patient_access/patient_access_screens.dart';
import 'package:wumi_health/features/shell/presentation/wave11_parity_routes.dart';

void main() {
  group('Wave 11 Mobile Parity — Models & Route Constants', () {
    test('RouteNames exposes all Wave 10/11 parity routes', () {
      expect(RouteNames.patientSymptomCheck, '/patient/symptom-check');
      expect(RouteNames.patientFeedback, '/patient/feedback');
      expect(RouteNames.clinicianRooming, '/clinician/rooming');
      expect(RouteNames.clinicianRehabilitation, '/clinician/rehabilitation');
      expect(RouteNames.clinicianDental, '/clinician/dental');
      expect(RouteNames.clinicianInpatient, '/clinician/inpatient');
      expect(RouteNames.clinicianEdMar, '/clinician/ed-mar');
    });

    test('EdTriageBoard and StayMarBoard parse JSON payloads cleanly', () {
      final triage = EdTriageBoard.fromJson(<String, dynamic>{
        'can_transfer': true,
        'cases': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'ed-1',
            'patient_id': 'p-1',
            'patient_app_id': 'WM-0011',
            'acuity_level': 'urgent',
            'status': 'triaged',
            'chief_complaint': 'Acute abdominal pain',
            'arrived_at': '2026-12-06T12:00:00Z',
          },
        ],
      });
      expect(triage.canTransfer, isTrue);
      expect(triage.cases.single.acuityLevel, 'urgent');

      final mar = StayMarBoard.fromJson(<String, dynamic>{
        'can_mar': true,
        'operate': true,
        'can_transfer': false,
        'slots': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'slot-1',
            'medication_name': 'Ceftriaxone',
            'dose_label': '1g',
            'route': 'IV',
            'status': 'due',
          },
        ],
      });
      expect(mar.canMar, isTrue);
      expect(mar.slots.single.medicationName, 'Ceftriaxone');
    });

    test('PatientAccess models parse atomic revocation, fail-closed routing & feedback',
        () {
      final rev = AtomicConsentRevocationResult.fromJson(<String, dynamic>{
        'ok': true,
        'consent_id': 'c-1',
        'status': 'revoked',
        'fenced': true,
        'idempotent': false,
        'revoked_at': '2026-12-06T12:30:00Z',
      });
      expect(rev.fenced, isTrue);
      expect(rev.status, 'revoked');

      final eval = SymptomRoutingEvaluation.fromJson(<String, dynamic>{
        'status': 'protocol_not_approved',
        'staffed_route_available': false,
        'red_flag_detected': true,
        'emergency_instructions': 'Go to ED immediately.',
        'emergency_red_flags': <String>['chest_pain'],
      });
      expect(eval.isFailClosed, isTrue);
      expect(eval.redFlagDetected, isTrue);

      final fb = PatientFeedbackReceipt.fromJson(<String, dynamic>{
        'ok': true,
        'feedback_id': 'fb-1',
        'assisted_support': true,
        'status': 'open',
      });
      expect(fb.assistedSupport, isTrue);
    });
  });

  group('Wave 11 Mobile Parity — 360x640 Responsive Widget Tests', () {
    testWidgets('EdTriageBoardCard and StayMarCard render cleanly at 360x640',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      var verified5r = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(12),
              children: <Widget>[
                const EdTriageBoardCard(
                  board: EdTriageBoard(
                    canTransfer: true,
                    cases: <EdTriageCaseItem>[
                      EdTriageCaseItem(
                        id: 'ed-1',
                        patientId: 'p-1',
                        patientAppId: 'WM-0011',
                        acuityLevel: 'emergent',
                        status: 'triaged',
                        chiefComplaint: 'Chest tightness',
                        arrivedAt: null,
                      ),
                    ],
                  ),
                ),
                StayMarCard(
                  board: const StayMarBoard(
                    canMar: true,
                    operate: true,
                    canTransfer: false,
                    slots: <MarSlotItem>[
                      MarSlotItem(
                        id: 'slot-1',
                        medicationName: 'Amoxicillin',
                        doseLabel: '500mg',
                        route: 'PO',
                        status: 'due',
                        scheduledAt: null,
                      ),
                    ],
                  ),
                  onAdministerSlot: (_) => verified5r = true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('WM-0011 · Chest tightness'), findsOneWidget);
      expect(find.text('Amoxicillin · 500mg'), findsOneWidget);
      await tester.tap(find.text('Verify 5R'));
      await tester.pump();
      expect(verified5r, isTrue);
    });

    testWidgets(
        'PatientSymptomCheckScreen fails closed with emergency guidance at 360x640',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(
          home: PatientSymptomCheckScreen(),
        ),
      );

      expect(find.text('Emergency guidance (always active)'), findsOneWidget);
      await tester.tap(find.text('Chest pain or pressure'));
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Check navigation'), 100);
      await tester.tap(find.text('Check navigation'));
      await tester.pump();

      expect(
        find.textContaining('Automated specialty routing is not approved'),
        findsOneWidget,
      );
    });

    testWidgets('PatientFeedbackScreen submits feedback cleanly at 360x640',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      var submittedText = '';
      await tester.pumpWidget(
        MaterialApp(
          home: PatientFeedbackScreen(
            onSubmit: (rating, text, assisted) async {
              submittedText = text;
            },
          ),
        ),
      );

      await tester.enterText(
        find.byType(TextField),
        'Quick reception check-in and clear instructions.',
      );
      await tester.tap(find.text('Submit feedback'));
      await tester.pump();

      expect(
        submittedText,
        'Quick reception check-in and clear instructions.',
      );
      expect(find.textContaining('Encrypted feedback recorded'), findsOneWidget);
    });

    testWidgets('All 5 Wave 11 hub screens render cleanly at 360x640',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      for (final screen in const <Widget>[
        RoomingHubScreen(),
        RehabilitationHubScreen(),
        DentalStagesHubScreen(),
        InpatientBoardHubScreen(),
        EdMarHubScreen(),
      ]) {
        await tester.pumpWidget(MaterialApp(home: screen));
        expect(find.byType(Scaffold), findsOneWidget);
      }
    });
  });
}
