import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/referrals/referral_models.dart';
import 'package:wumi_health/features/referrals/referral_providers.dart';
import 'package:wumi_health/features/referrals/referral_repository.dart';
import 'package:wumi_health/features/referrals/widgets/referrals_panel.dart';

class _MockReferralRepository extends Mock implements ReferralRepository {}

Map<String, dynamic> _facilityReferralJson({
  String id = 'ref-1',
  String patientId = 'pat-1',
  String? appId = 'WMI-0042',
  String? fullName = 'Ayesha Siddiqui',
  String fromFacilityId = 'fac-from',
  String? fromFacilityName = 'Shifa Primary Care Clinic',
  String? toFacilityId = 'fac-to',
  String? toFacilityName = 'National Heart Institute',
  String? referringClinicianName = 'Dr. Sana Tariq',
  String targetSpecialty = 'Cardiology',
  String priority = 'stat',
  String status = 'pending',
  String reasonText = 'Exertional chest pain with ST depression on ECG',
  String? clinicalNotes = 'Aspirin 300mg given in clinic; troponin pending',
  String? responseNote,
  String direction = 'incoming',
  String createdAt = '2026-12-01T08:30:00Z',
  String? respondedAt,
}) =>
    <String, dynamic>{
      'id': id,
      'patient_id': patientId,
      'encounter_id': 'enc-1',
      'app_id': appId,
      'full_name': fullName,
      'from_facility_id': fromFacilityId,
      'from_facility_name': fromFacilityName,
      'to_facility_id': toFacilityId,
      'to_facility_name': toFacilityName,
      'referring_user_id': 'usr-doc-1',
      'referring_clinician_name': referringClinicianName,
      'target_specialty': targetSpecialty,
      'priority': priority,
      'status': status,
      'reason_text': reasonText,
      'clinical_notes': clinicalNotes,
      'response_note': responseNote,
      'responded_by': null,
      'direction': direction,
      'created_at': createdAt,
      'responded_at': respondedAt,
      'updated_at': createdAt,
    };

Map<String, dynamic> _myReferralJson({
  String id = 'ref-my-1',
  String targetSpecialty = 'Endocrinology',
  String priority = 'urgent',
  String status = 'accepted',
  String? toFacilityId,
  String? toFacilityName,
  String reasonText = 'Uncontrolled HbA1c 9.8% despite dual oral therapy',
  String? responseNote = 'Appointment scheduled with Dr. Kamran next Tuesday',
  String? respondedAt = '2026-12-01T11:15:00Z',
}) =>
    <String, dynamic>{
      'id': id,
      'patient_id': 'pat-1',
      'encounter_id': null,
      'from_facility_id': 'fac-from',
      'from_facility_name': 'City Medical Center',
      'to_facility_id': toFacilityId,
      'to_facility_name': toFacilityName,
      'referring_clinician_name': 'Dr. Omar Farooq',
      'target_specialty': targetSpecialty,
      'priority': priority,
      'status': status,
      'reason_text': reasonText,
      'clinical_notes': null,
      'response_note': responseNote,
      'created_at': '2026-12-01T09:00:00Z',
      'responded_at': respondedAt,
      'updated_at': '2026-12-01T11:15:00Z',
    };

void _setMobileViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUpAll(() {
    registerFallbackValue(ReferralStatus.accepted);
    registerFallbackValue(ReferralPriority.routine);
  });

  group('ClinicalReferral JSON parsing & domain helpers', () {
    test('parses api_list_facility_referrals JSON accurately', () {
      final referral = ClinicalReferral.fromJson(_facilityReferralJson());

      expect(referral.id, 'ref-1');
      expect(referral.patientId, 'pat-1');
      expect(referral.encounterId, 'enc-1');
      expect(referral.patientAppId, 'WMI-0042');
      expect(referral.patientName, 'Ayesha Siddiqui');
      expect(referral.fromFacilityId, 'fac-from');
      expect(referral.fromFacilityName, 'Shifa Primary Care Clinic');
      expect(referral.toFacilityId, 'fac-to');
      expect(referral.toFacilityName, 'National Heart Institute');
      expect(referral.referringClinicianName, 'Dr. Sana Tariq');
      expect(referral.targetSpecialty, 'Cardiology');
      expect(referral.priority, ReferralPriority.stat);
      expect(referral.priority.chipLabel, 'STAT');
      expect(referral.status, ReferralStatus.pending);
      expect(referral.status.label, 'Pending');
      expect(referral.reasonText,
          'Exertional chest pain with ST depression on ECG');
      expect(referral.clinicalNotes,
          'Aspirin 300mg given in clinic; troponin pending');
      expect(referral.responseNote, isNull);
      expect(referral.direction, 'incoming');
      expect(referral.isIncoming, isTrue);
      expect(referral.isOutgoing, isFalse);
      expect(referral.isActive, isTrue);
      expect(referral.isTerminal, isFalse);
      expect(referral.createdAt, DateTime.utc(2026, 12, 1, 8, 30));
      expect(referral.respondedAt, isNull);
    });

    test('parses api_list_my_referrals JSON shape with omitted/null fields', () {
      final referral = ClinicalReferral.fromJson(_myReferralJson());

      expect(referral.id, 'ref-my-1');
      expect(referral.patientAppId, isNull);
      expect(referral.patientName, isNull);
      expect(referral.direction, isNull);
      expect(referral.toFacilityId, isNull);
      expect(referral.toFacilityName, isNull);
      expect(referral.destinationLabel, 'Open specialty referral');
      expect(referral.originLabel, 'City Medical Center');
      expect(referral.priority, ReferralPriority.urgent);
      expect(referral.priority.chipLabel, 'URGENT');
      expect(referral.status, ReferralStatus.accepted);
      expect(referral.responseNote,
          'Appointment scheduled with Dr. Kamran next Tuesday');
      expect(referral.respondedAt, DateTime.utc(2026, 12, 1, 11, 15));
    });

    test('handles empty/null JSON safely without throwing', () {
      final referral = ClinicalReferral.fromJson(const <String, dynamic>{});

      expect(referral.id, '');
      expect(referral.patientId, '');
      expect(referral.fromFacilityId, '');
      expect(referral.targetSpecialty, '');
      expect(referral.reasonText, '');
      expect(referral.priority, ReferralPriority.routine);
      expect(referral.priority.chipLabel, 'ROUTINE');
      expect(referral.status, ReferralStatus.pending);
      expect(referral.createdAt, isNull);
      expect(referral.respondedAt, isNull);
    });

    test('enforces 0216 facility transition authority rules', () {
      final targeted = ClinicalReferral.fromJson(
        _facilityReferralJson(
          fromFacilityId: 'fac-from',
          toFacilityId: 'fac-to',
          status: 'pending',
        ),
      );
      expect(targeted.canRespondFrom('fac-to'), isTrue);
      expect(targeted.canCancelFrom('fac-to'), isFalse);
      expect(targeted.canRespondFrom('fac-from'), isFalse);
      expect(targeted.canCancelFrom('fac-from'), isTrue);

      final openReferral = ClinicalReferral.fromJson(
        _facilityReferralJson(
          fromFacilityId: 'fac-from',
          toFacilityId: null,
          toFacilityName: null,
          status: 'pending',
          direction: 'outgoing',
        ),
      );
      expect(openReferral.canRespondFrom('fac-from'), isTrue);
      expect(openReferral.canCancelFrom('fac-from'), isTrue);

      final completed = ClinicalReferral.fromJson(
        _facilityReferralJson(status: 'completed'),
      );
      expect(completed.isTerminal, isTrue);
      expect(completed.canRespondFrom('fac-to'), isFalse);
      expect(completed.canCancelFrom('fac-from'), isFalse);
    });
  });

  group('PatientReferralsCard at 360x640 (light & dark, zero overflow)', () {
    for (final mode in const <String>['light', 'dark']) {
      testWidgets(
        'renders active & completed referrals cleanly — $mode',
        (tester) async {
          _setMobileViewport(tester);
          final theme = mode == 'light' ? AppTheme.light : AppTheme.dark;

          final referrals = <ClinicalReferral>[
            ClinicalReferral.fromJson(
              _myReferralJson(
                id: 'r-stat',
                targetSpecialty: 'Cardiology',
                priority: 'stat',
                status: 'pending',
                toFacilityId: 'fac-heart',
                toFacilityName: 'National Heart Institute',
                reasonText: 'Acute chest tightness requiring rapid cardiology review',
                responseNote: null,
                respondedAt: null,
              ),
            ),
            ClinicalReferral.fromJson(
              _myReferralJson(
                id: 'r-urgent',
                targetSpecialty: 'Endocrinology',
                priority: 'urgent',
                status: 'accepted',
              ),
            ),
            ClinicalReferral.fromJson(
              _myReferralJson(
                id: 'r-routine',
                targetSpecialty: 'Dermatology',
                priority: 'routine',
                status: 'completed',
                toFacilityId: 'fac-derm',
                toFacilityName: 'Karachi Skin Clinic',
                reasonText: 'Follow-up evaluation of persistent contact dermatitis',
                responseNote: 'Topical corticosteroid regimen completed',
              ),
            ),
          ];

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                myReferralsProvider.overrideWith((ref) async => referrals),
              ],
              child: MaterialApp(
                theme: theme,
                home: const Scaffold(
                  body: SingleChildScrollView(
                    padding: EdgeInsets.all(12),
                    child: PatientReferralsCard(),
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();

          expect(find.text('Specialist referrals'), findsOneWidget);
          expect(find.text('2 active · 1 completed'), findsOneWidget);
          expect(find.text('Cardiology'), findsOneWidget);
          expect(find.text('Endocrinology'), findsOneWidget);
          expect(find.text('Dermatology'), findsOneWidget);
          expect(find.text('STAT'), findsOneWidget);
          expect(find.text('URGENT'), findsOneWidget);
          expect(find.text('ROUTINE'), findsOneWidget);
          expect(find.text('Pending'), findsOneWidget);
          expect(find.text('Accepted'), findsOneWidget);
          expect(find.text('Completed'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'silentOnError suppresses provider failure cleanly for isolated home tests',
      (tester) async {
        _setMobileViewport(tester);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              myReferralsProvider.overrideWith(
                (ref) async => throw StateError('uninitialized supabase'),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                body: PatientReferralsCard(silentOnError: true),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('Specialist referrals'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('FacilityReferralsPanel at 360x640 (light & dark, zero overflow)', () {
    for (final mode in const <String>['light', 'dark']) {
      testWidgets(
        'renders incoming/outgoing referrals & 1-tap transitions — $mode',
        (tester) async {
          _setMobileViewport(tester);
          final theme = mode == 'light' ? AppTheme.light : AppTheme.dark;

          final repo = _MockReferralRepository();
          final updated = ClinicalReferral.fromJson(
            _facilityReferralJson(id: 'ref-in', status: 'accepted'),
          );
          when(
            () => repo.updateReferralStatus(
              referralId: any(named: 'referralId'),
              facilityId: any(named: 'facilityId'),
              status: any(named: 'status'),
              responseNote: any(named: 'responseNote'),
            ),
          ).thenAnswer((_) async => updated);

          final referrals = <ClinicalReferral>[
            ClinicalReferral.fromJson(
              _facilityReferralJson(
                id: 'ref-in',
                fromFacilityId: 'fac-other',
                toFacilityId: 'fac-1',
                toFacilityName: 'Wumi Medical Center',
                status: 'pending',
                priority: 'stat',
                direction: 'incoming',
              ),
            ),
            ClinicalReferral.fromJson(
              _facilityReferralJson(
                id: 'ref-out',
                fullName: 'Bilal Ahmed',
                appId: 'WMI-0099',
                fromFacilityId: 'fac-1',
                fromFacilityName: 'Wumi Medical Center',
                toFacilityId: 'fac-neuro',
                toFacilityName: 'Lahore Neuro Center',
                targetSpecialty: 'Neurology',
                status: 'pending',
                priority: 'urgent',
                direction: 'outgoing',
                reasonText: 'Recurrent migraine with visual aura requiring EEG',
              ),
            ),
          ];

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                referralRepositoryProvider.overrideWithValue(repo),
                facilityReferralsProvider
                    .overrideWith((ref, query) async => referrals),
              ],
              child: MaterialApp(
                theme: theme,
                home: const Scaffold(
                  body: SingleChildScrollView(
                    padding: EdgeInsets.all(12),
                    child: FacilityReferralsPanel(facilityId: 'fac-1'),
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();

          expect(find.text('Clinical referrals'), findsOneWidget);
          expect(find.text('New Referral'), findsOneWidget);
          expect(find.text('Ayesha Siddiqui'), findsOneWidget);
          expect(find.text('Bilal Ahmed'), findsOneWidget);
          expect(find.text('Accept'), findsOneWidget);
          expect(find.text('Complete'), findsOneWidget);
          expect(find.text('Decline'), findsOneWidget);
          expect(find.text('Cancel'), findsOneWidget);

          await tester.ensureVisible(find.text('Accept'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Accept'));
          await tester.pumpAndSettle();

          verify(
            () => repo.updateReferralStatus(
              referralId: 'ref-in',
              facilityId: 'fac-1',
              status: ReferralStatus.accepted,
            ),
          ).called(1);

          await tester.ensureVisible(find.text('Cancel'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();

          verify(
            () => repo.updateReferralStatus(
              referralId: 'ref-out',
              facilityId: 'fac-1',
              status: ReferralStatus.cancelled,
            ),
          ).called(1);

          // Open CreateReferralSheet via "New Referral" button cleanly.
          await tester.ensureVisible(find.text('New Referral'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('New Referral'));
          await tester.pumpAndSettle();
          expect(find.text('New clinical referral'), findsOneWidget);

          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('CreateReferralSheet at 360x640 (light & dark, zero overflow)', () {
    for (final mode in const <String>['light', 'dark']) {
      testWidgets(
        'validates >=10 char reason, selects priority, submits cleanly — $mode',
        (tester) async {
          _setMobileViewport(tester);
          final theme = mode == 'light' ? AppTheme.light : AppTheme.dark;

          CreateReferralPayload? captured;

          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: CreateReferralSheet(
                    fromFacilityId: 'fac-1',
                    initialPatientId: 'pat-1',
                    initialPatientName: 'Ayesha Siddiqui',
                    onSubmit: (payload) async {
                      captured = payload;
                    },
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();

          expect(find.text('New clinical referral'), findsOneWidget);
          expect(find.text('Ayesha Siddiqui'), findsOneWidget);
          expect(find.text('Routine'), findsOneWidget);
          expect(find.text('Urgent'), findsOneWidget);
          expect(find.text('STAT'), findsOneWidget);

          // Too-short reason should be rejected by form validation.
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Clinical reason'),
            'Short',
          );
          await tester.ensureVisible(find.text('Send referral'));
          await tester.tap(find.text('Send referral'));
          await tester.pumpAndSettle();

          expect(
            find.text('Clinical reason must be at least 10 characters.'),
            findsOneWidget,
          );
          expect(captured, isNull);

          // Select STAT priority and enter valid clinical reason + notes.
          await tester.ensureVisible(find.text('STAT'));
          await tester.tap(find.text('STAT'));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.widgetWithText(TextFormField, 'Clinical reason'),
            'New onset atrial fibrillation with rapid ventricular response',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Clinical notes (optional)'),
            'Baseline ECG attached in longitudinal record',
          );

          await tester.ensureVisible(find.text('Send referral'));
          await tester.tap(find.text('Send referral'));
          await tester.pumpAndSettle();

          expect(captured, isNotNull);
          expect(captured!.patientId, 'pat-1');
          expect(captured!.fromFacilityId, 'fac-1');
          expect(captured!.targetSpecialty, 'Cardiology');
          expect(captured!.priority, ReferralPriority.stat);
          expect(
            captured!.reasonText,
            'New onset atrial fibrillation with rapid ventricular response',
          );
          expect(
            captured!.clinicalNotes,
            'Baseline ECG attached in longitudinal record',
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
