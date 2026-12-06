import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/features/dental/dental_parity_models_and_repository.dart';
import 'package:wumi_health/features/dental/dental_stages_card.dart';
import 'package:wumi_health/features/inpatient/inpatient_board_card.dart';
import 'package:wumi_health/features/inpatient/inpatient_models_and_repository.dart';
import 'package:wumi_health/features/rehabilitation/rehabilitation_models_and_repository.dart';
import 'package:wumi_health/features/rehabilitation/rehabilitation_workspace_card.dart';
import 'package:wumi_health/features/rooming/rooming_models_and_repository.dart';
import 'package:wumi_health/features/rooming/rooming_vitals_card.dart';

void main() {
  group('Wave 10 Native Parity — Models & Validation', () {
    test('RoomingMeasurements validates BP pair, ordering, and SpO2 bounds', () {
      expect(const RoomingMeasurements().validate(), isNotNull);
      expect(const RoomingMeasurements(systolic: 120).validate(), isNotNull);
      expect(const RoomingMeasurements(systolic: 80, diastolic: 120).validate(), isNotNull);
      expect(const RoomingMeasurements(oxygenSaturation: 105).validate(), isNotNull);
      expect(
        const RoomingMeasurements(systolic: 122, diastolic: 78, pulse: 72, oxygenSaturation: 98)
            .validate(),
        isNull,
      );
    });

    test('AppointmentRoomingContext parses batches and provenance', () {
      final ctx = AppointmentRoomingContext.fromJson(<String, dynamic>{
        'found': true,
        'patient_id': 'p-1',
        'patient_label': 'Amina Patient',
        'appointment_id': 'a-1',
        'can_record': true,
        'batches': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'b-1',
            'method': 'device',
            'measured_at': '2026-12-06T10:00:00Z',
            'recorded_at': '2026-12-06T10:01:00Z',
            'actor_role': 'nurse',
            'actor_label': 'Nurse Sara',
            'measurements': <String, dynamic>{'systolic': 118, 'diastolic': 76, 'pulse': 70},
          },
        ],
      });
      expect(ctx.found, isTrue);
      expect(ctx.batches.length, 1);
      expect(ctx.batches.first.method, RoomingMethod.device);
      expect(ctx.batches.first.measurements.systolic, 118);
    });

    test('RehabilitationWorkspace parses plan and append-only journal', () {
      final ws = RehabilitationWorkspace.fromJson(<String, dynamic>{
        'editable': true,
        'plans': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'rp-1',
            'title': 'Post-ACL knee mobilization',
            'status': 'active',
            'target_metric': 'Knee flexion',
            'target_value': '120 deg',
            'current_value': '95 deg',
            'care_instructions': 'Daily gentle ROM exercises',
            'version': 2,
            'journal': <Map<String, dynamic>>[
              <String, dynamic>{
                'sequence': 1,
                'encounter_id': 'enc-1',
                'kind': 'baseline',
                'recorded_at': '2026-12-01T09:00:00Z',
                'content': <String, dynamic>{'baseline': '75 deg'},
              },
            ],
          },
        ],
      });
      expect(ws.editable, isTrue);
      expect(ws.plans.single.version, 2);
      expect(ws.plans.single.journal.single.kind, RehabEventKind.baseline);
    });

    test('PatientDentalStage and InpatientBoard parse cleanly', () {
      final stage = PatientDentalStage.fromJson(<String, dynamic>{
        'id': 'st-1',
        'organization_id': 'org-1',
        'organization_name': 'Wumi Demo Dental',
        'service_name': 'Zirconia Crown Fitting',
        'tooth_code': '16',
        'price': 35000,
        'currency': 'PKR',
        'estimate_can_acknowledge': true,
      });
      expect(stage.isCompleted, isFalse);
      expect(stage.isEstimateAcknowledged, isFalse);

      final board = InpatientBoard.fromJson(<String, dynamic>{
        'configure': true,
        'operate': true,
        'beds': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'bed-1',
            'ward': 'Ward A',
            'label': 'A-01',
            'active': true,
            'occupied': false,
          },
          <String, dynamic>{
            'id': 'bed-2',
            'ward': 'Ward A',
            'label': 'A-02',
            'active': true,
            'occupied': true,
            'stay': <String, dynamic>{
              'id': 'stay-1',
              'patient_id': 'p-1',
              'patient_app_id': 'WM-0001',
              'encounter_id': 'enc-2',
              'admitted_at': '2026-12-06T08:00:00Z',
              'version': 1,
              'encounter_status': 'in-progress',
            },
          },
        ],
      });
      expect(board.availableCount, 1);
      expect(board.occupiedCount, 1);
    });
  });

  group('Wave 10 Native Parity — 360x640 Responsive Widget Tests', () {
    testWidgets('All 4 native parity cards render cleanly at 360x640 without overflow',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      var acknowledged = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(12),
              children: <Widget>[
                RoomingVitalsCard(
                  contextData: AppointmentRoomingContext(
                    found: true,
                    patientLabel: 'Amina Patient',
                    canRecord: true,
                    batches: <RoomingBatch>[
                      RoomingBatch(
                        id: 'b-1',
                        measurements: const RoomingMeasurements(
                          systolic: 120,
                          diastolic: 80,
                          pulse: 72,
                        ),
                        method: RoomingMethod.manual,
                        measuredAt: DateTime.utc(2026, 12, 6, 10),
                        recordedAt: DateTime.utc(2026, 12, 6, 10, 1),
                        actorRole: 'nurse',
                      ),
                    ],
                  ),
                ),
                const RehabilitationWorkspaceCard(
                  workspace: RehabilitationWorkspace(
                    editable: true,
                    plans: <RehabilitationPlan>[
                      RehabilitationPlan(
                        id: 'rp-1',
                        title: 'Shoulder Mobility',
                        status: 'active',
                        targetMetric: 'Abduction',
                        targetValue: '160 deg',
                        currentValue: '110 deg',
                        careInstructions: 'Pendulum exercises twice daily.',
                        version: 1,
                      ),
                    ],
                  ),
                ),
                DentalStagesCard(
                  stages: const <PatientDentalStage>[
                    PatientDentalStage(
                      id: 'st-1',
                      organizationId: 'org-1',
                      organizationName: 'Wumi Demo Dental',
                      serviceName: 'Crown Fitting',
                      toothCode: '16',
                      price: 35000,
                      currency: 'PKR',
                      estimateCanAcknowledge: true,
                    ),
                  ],
                  onAcknowledgeEstimate: (_) => acknowledged = true,
                ),
                const InpatientBoardCard(
                  board: InpatientBoard(
                    configure: false,
                    operate: true,
                    beds: <InpatientBedItem>[
                      InpatientBedItem(
                        id: 'bed-1',
                        ward: 'Med-1',
                        label: 'B-01',
                        active: true,
                        occupied: false,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Amina Patient'), findsOneWidget);
      expect(find.text('Shoulder Mobility'), findsOneWidget);
      expect(find.text('Crown Fitting · Tooth 16'), findsOneWidget);
      expect(find.text('Med-1 · B-01'), findsOneWidget);

      await tester.tap(find.text('Acknowledge estimate'));
      await tester.pump();
      expect(acknowledged, isTrue);
    });
  });
}
