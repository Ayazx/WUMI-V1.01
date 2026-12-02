import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';
import 'package:wumi_health/features/refills/refill_models.dart';
import 'package:wumi_health/features/refills/refill_providers.dart';
import 'package:wumi_health/features/refills/refill_repository.dart';
import 'package:wumi_health/features/refills/widgets/adherence_and_refills_card.dart';

class _MockRefillRepository extends Mock implements RefillRepository {}

ThemeData _testTheme(Brightness brightness) {
  final base = brightness == Brightness.dark
      ? ThemeData.dark(useMaterial3: true)
      : ThemeData.light(useMaterial3: true);
  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[
      WumiColors.fromVariant(ThemeVariant.skyClinical, brightness),
    ],
  );
}

void _setMobileViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Map<String, dynamic> _refillJson({
  String id = 'refill-1',
  String medicationRequestId = 'mr-1',
  String patientId = 'pat-1',
  String? patientName = 'Dev Patient',
  String facilityId = 'fac-1',
  String? facilityName = 'Wumi Dev Clinic',
  String medicationName = 'Metformin 500 mg',
  String? doseSummary = '500 mg · Twice daily',
  int? refillsAllowed = 2,
  String status = 'requested',
  String? patientNote = '3 days remaining before next follow-up',
  String? decisionNote,
  String? reviewedAt,
}) =>
    <String, dynamic>{
      'id': id,
      'medication_request_id': medicationRequestId,
      'patient_id': patientId,
      'patient_name': patientName,
      'facility_id': facilityId,
      'facility_name': facilityName,
      'medication_name': medicationName,
      'dose_summary': doseSummary,
      'refills_allowed': refillsAllowed,
      'status': status,
      'patient_note': patientNote,
      'decision_note': decisionNote,
      'requested_by': 'usr-pat-1',
      'requested_by_name': 'Dev Patient',
      'reviewed_by': null,
      'reviewed_by_name': null,
      'reviewed_at': reviewedAt,
      'created_at': '2026-12-02T08:00:00Z',
      'updated_at': '2026-12-02T08:00:00Z',
    };

Map<String, dynamic> _summaryJson({
  int totalLogs = 6,
  int takenCount = 5,
  int skippedCount = 0,
  int delayedCount = 1,
  int adherenceRatePct = 83,
  int currentStreakDays = 4,
}) =>
    <String, dynamic>{
      'patient_id': 'pat-1',
      'window_days': 30,
      'total_logs': totalLogs,
      'taken_count': takenCount,
      'skipped_count': skippedCount,
      'delayed_count': delayedCount,
      'adherence_rate_pct': adherenceRatePct,
      'current_streak_days': currentStreakDays,
      'per_medication': <Map<String, dynamic>>[
        <String, dynamic>{
          'medication_request_id': 'mr-1',
          'medication_name': 'Metformin 500 mg',
          'total_logs': 4,
          'taken_count': 4,
          'skipped_count': 0,
          'delayed_count': 0,
          'adherence_rate_pct': 100,
          'last_logged_at': '2026-12-02T07:30:00Z',
          'last_status': 'taken',
        },
        <String, dynamic>{
          'medication_request_id': 'mr-2',
          'medication_name': 'Amlodipine 5 mg',
          'total_logs': 2,
          'taken_count': 1,
          'skipped_count': 0,
          'delayed_count': 1,
          'adherence_rate_pct': 50,
          'last_logged_at': '2026-12-01T21:00:00Z',
          'last_status': 'delayed',
        },
      ],
      'recent_logs': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'log-1',
          'medication_request_id': 'mr-1',
          'medication_name': 'Metformin 500 mg',
          'status': 'taken',
          'taken_at': '2026-12-02T07:30:00Z',
          'note': 'With breakfast',
        },
      ],
    };

MedicationAdherenceSummary _emptySummary() =>
    const MedicationAdherenceSummary(
      patientId: 'pat-1',
      windowDays: 30,
      totalLogs: 0,
      takenCount: 0,
      skippedCount: 0,
      delayedCount: 0,
      adherenceRatePct: 0,
      currentStreakDays: 0,
    );

void main() {
  setUpAll(() {
    registerFallbackValue(AdherenceStatus.taken);
    registerFallbackValue(RefillStatus.requested);
  });

  group('Wave 9 Refill & Adherence JSON parsing', () {
    test('parses complete PrescriptionRefill JSON accurately', () {
      final refill = PrescriptionRefill.fromJson(_refillJson());

      expect(refill.id, 'refill-1');
      expect(refill.medicationRequestId, 'mr-1');
      expect(refill.patientId, 'pat-1');
      expect(refill.patientName, 'Dev Patient');
      expect(refill.facilityName, 'Wumi Dev Clinic');
      expect(refill.medicationName, 'Metformin 500 mg');
      expect(refill.doseSummary, '500 mg · Twice daily');
      expect(refill.refillsAllowed, 2);
      expect(refill.status, RefillStatus.requested);
      expect(refill.canCancel, isTrue);
      expect(refill.patientNote, '3 days remaining before next follow-up');
      expect(refill.decisionNote, isNull);
    });

    test('handles terminal refill statuses and unknown wire fallbacks', () {
      final approved = PrescriptionRefill.fromJson(
        _refillJson(
          status: 'approved',
          decisionNote: 'Approved for 30 more days.',
          facilityName: null,
        ),
      );
      expect(approved.status, RefillStatus.approved);
      expect(approved.canCancel, isFalse);
      expect(approved.displayFacilityName, 'Prescribing clinic');
      expect(approved.decisionNote, 'Approved for 30 more days.');

      final unknown = PrescriptionRefill.fromJson(
        _refillJson(status: 'future_state'),
      );
      expect(unknown.status, RefillStatus.requested);
    });

    test('parses MedicationAdherenceSummary with per_medication & recent_logs',
        () {
      final summary = MedicationAdherenceSummary.fromJson(_summaryJson());

      expect(summary.patientId, 'pat-1');
      expect(summary.windowDays, 30);
      expect(summary.totalLogs, 6);
      expect(summary.takenCount, 5);
      expect(summary.delayedCount, 1);
      expect(summary.skippedCount, 0);
      expect(summary.adherenceRatePct, 83);
      expect(summary.adherenceLabel, '83%');
      expect(summary.currentStreakDays, 4);
      expect(summary.streakLabel, '4-day streak');
      expect(summary.hasActivity, isTrue);
      expect(summary.perMedication.length, 2);
      expect(summary.perMedication.first.lastStatus, AdherenceStatus.taken);
      expect(summary.recentLogs.length, 1);
      expect(summary.recentLogs.first.note, 'With breakfast');
    });

    test('formats 1-day streak singularly and parses AdherenceLogEntry', () {
      final summary = MedicationAdherenceSummary.fromJson(
        _summaryJson(currentStreakDays: 1),
      );
      expect(summary.streakLabel, '1-day streak');

      final log = AdherenceLogEntry.fromJson(<String, dynamic>{
        'id': 'log-9',
        'medication_request_id': 'mr-2',
        'patient_id': 'pat-1',
        'status': 'skipped',
        'taken_at': '2026-12-02T09:00:00Z',
        'note': 'Forgot evening dose',
      });
      expect(log.id, 'log-9');
      expect(log.status, AdherenceStatus.skipped);
      expect(log.note, 'Forgot evening dose');
    });
  });

  group('AdherenceAndRefillsCard widget tests (360x640 Dark & Light)', () {
    late _MockRefillRepository mockRepo;
    late MedicationAdherenceSummary sampleSummary;
    late List<PrescriptionRefill> sampleRefills;

    setUp(() {
      mockRepo = _MockRefillRepository();
      sampleSummary = MedicationAdherenceSummary.fromJson(_summaryJson());
      sampleRefills = <PrescriptionRefill>[
        PrescriptionRefill.fromJson(_refillJson()),
        PrescriptionRefill.fromJson(
          _refillJson(
            id: 'refill-2',
            medicationRequestId: 'mr-3',
            medicationName: 'Atorvastatin 20 mg',
            status: 'approved',
            decisionNote: 'Refill added to prescription.',
          ),
        ),
      ];
      when(
        () => mockRepo.getAdherenceSummary(
          patientId: any(named: 'patientId'),
          days: any(named: 'days'),
        ),
      ).thenAnswer((_) async => sampleSummary);
      when(
        () => mockRepo.listRefills(
          patientId: any(named: 'patientId'),
          facilityId: any(named: 'facilityId'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async => sampleRefills);
      when(
        () => mockRepo.logAdherence(
          medicationRequestId: any(named: 'medicationRequestId'),
          status: any(named: 'status'),
          takenAt: any(named: 'takenAt'),
          note: any(named: 'note'),
        ),
      ).thenAnswer(
        (_) async => AdherenceLogEntry(
          id: 'log-new',
          medicationRequestId: 'mr-1',
          status: AdherenceStatus.taken,
          takenAt: DateTime.utc(2026, 12, 2, 10, 0),
        ),
      );
      when(() => mockRepo.cancelRefill(any())).thenAnswer(
        (_) async => PrescriptionRefill.fromJson(
          _refillJson(status: 'cancelled'),
        ),
      );
    });

    testWidgets(
        'renders adherence %, streak, check-in buttons & refills at 360x640 in Dark & Light themes',
        (tester) async {
      _setMobileViewport(tester);

      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey<Brightness>(brightness),
            overrides: [
              refillRepositoryProvider.overrideWithValue(mockRepo),
            ],
            child: MaterialApp(
              theme: _testTheme(brightness),
              home: const Scaffold(
                body: SingleChildScrollView(
                  padding: EdgeInsets.all(12),
                  child: AdherenceAndRefillsCard(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Adherence & Refills'), findsOneWidget);
        expect(find.text('83% (30d)'), findsOneWidget);
        expect(find.text('4-day streak'), findsOneWidget);
        expect(find.text('Metformin 500 mg'), findsAtLeastNWidgets(1));
        expect(find.text('Requested'), findsOneWidget);
        expect(find.text('Approved'), findsOneWidget);
        expect(find.byKey(const Key('refill_cancel_refill-1')), findsOneWidget);
        expect(find.byKey(const Key('refill_cancel_refill-2')), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('renders empty state cleanly when silentOnError is false',
        (tester) async {
      _setMobileViewport(tester);
      when(
        () => mockRepo.getAdherenceSummary(
          patientId: any(named: 'patientId'),
          days: any(named: 'days'),
        ),
      ).thenAnswer((_) async => _emptySummary());
      when(
        () => mockRepo.listRefills(
          patientId: any(named: 'patientId'),
          facilityId: any(named: 'facilityId'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async => const <PrescriptionRefill>[]);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<Brightness>(Brightness.light),
          overrides: [
            refillRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: AdherenceAndRefillsCard(silentOnError: false),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('No medication check-ins or refill requests yet.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('collapses quietly when silentOnError is true and RPC fails',
        (tester) async {
      _setMobileViewport(tester);
      when(
        () => mockRepo.getAdherenceSummary(
          patientId: any(named: 'patientId'),
          days: any(named: 'days'),
        ),
      ).thenThrow(Exception('offline'));

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<Brightness>(Brightness.dark),
          overrides: [
            refillRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.dark),
            home: const Scaffold(
              body: AdherenceAndRefillsCard(silentOnError: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Adherence & Refills'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('collapses quietly when silentOnError is true and empty',
        (tester) async {
      _setMobileViewport(tester);
      when(
        () => mockRepo.getAdherenceSummary(
          patientId: any(named: 'patientId'),
          days: any(named: 'days'),
        ),
      ).thenAnswer((_) async => _emptySummary());
      when(
        () => mockRepo.listRefills(
          patientId: any(named: 'patientId'),
          facilityId: any(named: 'facilityId'),
          status: any(named: 'status'),
        ),
      ).thenAnswer((_) async => const <PrescriptionRefill>[]);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<Brightness>(Brightness.light),
          overrides: [
            refillRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: AdherenceAndRefillsCard(silentOnError: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Adherence & Refills'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('triggers 1-tap Taken check-in and shows feedback banner',
        (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<Brightness>(Brightness.light),
          overrides: [
            refillRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: AdherenceAndRefillsCard(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('checkin_taken_mr-1')),
      );
      await tester.tap(find.byKey(const Key('checkin_taken_mr-1')));
      await tester.pumpAndSettle();

      verify(
        () => mockRepo.logAdherence(
          medicationRequestId: 'mr-1',
          status: AdherenceStatus.taken,
          takenAt: any(named: 'takenAt'),
          note: any(named: 'note'),
        ),
      ).called(1);
      expect(find.text('Dose logged as taken.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('triggers 1-tap Delayed and Skipped check-in callbacks',
        (tester) async {
      _setMobileViewport(tester);
      final recorded = <(String, AdherenceStatus)>[];

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<Brightness>(Brightness.light),
          overrides: [
            refillRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: AdherenceAndRefillsCard(
                  onLogAdherence: (medId, status) async {
                    recorded.add((medId, status));
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('checkin_delayed_mr-2')),
      );
      await tester.tap(find.byKey(const Key('checkin_delayed_mr-2')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('checkin_skipped_mr-2')),
      );
      await tester.tap(find.byKey(const Key('checkin_skipped_mr-2')));
      await tester.pumpAndSettle();

      expect(
        recorded,
        <(String, AdherenceStatus)>[
          ('mr-2', AdherenceStatus.delayed),
          ('mr-2', AdherenceStatus.skipped),
        ],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancels open requested refill via repository', (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<Brightness>(Brightness.light),
          overrides: [
            refillRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: AdherenceAndRefillsCard(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('refill_cancel_refill-1')),
      );
      await tester.tap(find.byKey(const Key('refill_cancel_refill-1')));
      await tester.pumpAndSettle();

      verify(() => mockRepo.cancelRefill('refill-1')).called(1);
      expect(find.text('Refill request cancelled.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('RequestRefillSheet validation & submission (360x640 Dark & Light)',
      () {
    const options = <RefillableMedicationOption>[
      RefillableMedicationOption(
        medicationRequestId: 'mr-2',
        medicationName: 'Amlodipine 5 mg',
        doseSummary: '5 mg · Once daily',
      ),
      RefillableMedicationOption(
        medicationRequestId: 'mr-3',
        medicationName: 'Atorvastatin 20 mg',
      ),
    ];

    testWidgets('renders cleanly at 360x640 in Dark & Light themes',
        (tester) async {
      _setMobileViewport(tester);

      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey<Brightness>(brightness),
            child: MaterialApp(
              theme: _testTheme(brightness),
              home: const Scaffold(
                body: RequestRefillSheet(medications: options),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Request prescription refill'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('rejects patient note longer than 500 characters',
        (tester) async {
      _setMobileViewport(tester);
      var called = false;

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<Brightness>(Brightness.light),
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: Scaffold(
              body: RequestRefillSheet(
                medications: options,
                onSubmit: (_) async {
                  called = true;
                  return PrescriptionRefill.fromJson(_refillJson());
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('refill_note_input')),
        'x' * 501,
      );
      await tester.ensureVisible(
        find.byKey(const Key('refill_submit_button')),
      );
      await tester.tap(find.byKey(const Key('refill_submit_button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Note must be 500 characters or fewer.'),
        findsOneWidget,
      );
      expect(called, isFalse);
    });

    testWidgets('submits valid refill request and invokes onSubmitted',
        (tester) async {
      _setMobileViewport(tester);
      RequestRefillPayload? captured;
      PrescriptionRefill? submitted;

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<Brightness>(Brightness.light),
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: Scaffold(
              body: RequestRefillSheet(
                medications: options,
                onSubmit: (payload) async {
                  captured = payload;
                  return PrescriptionRefill.fromJson(
                    _refillJson(
                      id: 'refill-new-1',
                      medicationRequestId: payload.medicationRequestId,
                      medicationName: 'Atorvastatin 20 mg',
                      patientNote: payload.patientNote,
                    ),
                  );
                },
                onSubmitted: (refill) => submitted = refill,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('refill_medication_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Atorvastatin 20 mg').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('refill_note_input')),
        'Running low, 2 doses left.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('refill_submit_button')),
      );
      await tester.tap(find.byKey(const Key('refill_submit_button')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured!.medicationRequestId, 'mr-3');
      expect(captured!.patientNote, 'Running low, 2 doses left.');
      expect(submitted?.id, 'refill-new-1');
      expect(tester.takeException(), isNull);
    });
  });
}
