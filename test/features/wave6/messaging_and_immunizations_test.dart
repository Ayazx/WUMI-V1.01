import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';
import 'package:wumi_health/core/widgets/wumi_logo.dart';
import 'package:wumi_health/features/immunizations/immunization_models.dart';
import 'package:wumi_health/features/immunizations/immunization_providers.dart';
import 'package:wumi_health/features/immunizations/immunization_repository.dart';
import 'package:wumi_health/features/immunizations/widgets/immunization_passport_card.dart';
import 'package:wumi_health/features/messaging/care_message_models.dart';
import 'package:wumi_health/features/messaging/care_message_providers.dart';
import 'package:wumi_health/features/messaging/care_message_repository.dart';
import 'package:wumi_health/features/messaging/widgets/care_messages_thread_card.dart';

class _MockCareMessageRepository extends Mock implements CareMessageRepository {}

class _MockImmunizationRepository extends Mock
    implements ImmunizationRepository {}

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

Map<String, dynamic> _careMessageJson({
  String id = 'msg-1',
  String patientId = 'pat-1',
  String facilityId = 'fac-1',
  String? facilityName = 'Wumi Dev Clinic',
  String senderUserId = 'usr-doc-1',
  String? senderName = 'Dr. Amina Khan',
  String senderRole = 'clinician',
  String category = 'follow_up',
  String body = 'Your latest HbA1c looks great. Continue current dose.',
  String? replyToId,
  String? readByPatientAt,
  String? readByFacilityAt = '2026-12-01T09:00:00Z',
  bool isMine = false,
  String createdAt = '2026-12-01T09:00:00Z',
}) =>
    <String, dynamic>{
      'id': id,
      'patient_id': patientId,
      'facility_id': facilityId,
      'facility_name': facilityName,
      'sender_user_id': senderUserId,
      'sender_name': senderName,
      'sender_role': senderRole,
      'category': category,
      'body': body,
      'reply_to_id': replyToId,
      'read_by_patient_at': readByPatientAt,
      'read_by_facility_at': readByFacilityAt,
      'is_mine': isMine,
      'created_at': createdAt,
    };

Map<String, dynamic> _immunizationJson({
  String id = 'imm-1',
  String patientId = 'pat-1',
  String facilityId = 'fac-1',
  String? facilityName = 'Wumi Dev Clinic',
  String? recordedByName = 'Dr. Amina Khan',
  String vaccineCode = 'CVX-141',
  String vaccineName = 'Seasonal Influenza',
  int doseNumber = 1,
  String administeredOn = '2026-11-15',
  String? lotNumber = 'FLU-2026-A',
  String? site = 'left_deltoid',
  String? nextDueDate = '2026-12-16',
  String? notes = 'Tolerated well without local reaction.',
  String status = 'completed',
  bool isDueSoon = true,
  bool isOverdue = false,
  String createdAt = '2026-11-15T10:00:00Z',
}) =>
    <String, dynamic>{
      'id': id,
      'patient_id': patientId,
      'facility_id': facilityId,
      'facility_name': facilityName,
      'recorded_by_name': recordedByName,
      'vaccine_code': vaccineCode,
      'vaccine_name': vaccineName,
      'dose_number': doseNumber,
      'administered_on': administeredOn,
      'lot_number': lotNumber,
      'site': site,
      'next_due_date': nextDueDate,
      'notes': notes,
      'status': status,
      'is_due_soon': isDueSoon,
      'is_overdue': isOverdue,
      'created_at': createdAt,
    };

void main() {
  setUpAll(() {
    registerFallbackValue(CareMessageCategory.general);
    registerFallbackValue(ImmunizationSite.leftDeltoid);
    registerFallbackValue(DateTime(2026, 12, 1));
  });

  group('CareMessage JSON parsing & domain helpers', () {
    test('parses complete 0218 care message JSON accurately', () {
      final msg = CareMessage.fromJson(_careMessageJson());

      expect(msg.id, 'msg-1');
      expect(msg.patientId, 'pat-1');
      expect(msg.facilityId, 'fac-1');
      expect(msg.facilityName, 'Wumi Dev Clinic');
      expect(msg.senderName, 'Dr. Amina Khan');
      expect(msg.senderRole, CareMessageSenderRole.clinician);
      expect(msg.category, CareMessageCategory.followUp);
      expect(msg.category.label, 'Follow-up');
      expect(msg.isMine, isFalse);
      expect(msg.isUnreadFor(viewerIsPatient: true), isTrue);
      expect(msg.isReadByCounterpart, isFalse);
    });

    test('handles omitted fields and unknown enum wire values gracefully', () {
      final msg = CareMessage.fromJson(<String, dynamic>{
        'id': 'msg-2',
        'patient_id': 'pat-1',
        'facility_id': 'fac-1',
        'sender_user_id': 'usr-pat-1',
        'sender_role': 'patient',
        'category': 'unknown_future_cat',
        'body': 'Thank you doctor!',
        'read_by_facility_at': '2026-12-01T10:15:00Z',
        'is_mine': true,
      });

      expect(msg.senderRole, CareMessageSenderRole.patient);
      expect(msg.category, CareMessageCategory.general);
      expect(msg.displaySenderName, 'Patient');
      expect(msg.displayFacilityName, 'Care team');
      expect(msg.isReadByCounterpart, isTrue);
      expect(msg.isUnreadFor(viewerIsPatient: true), isFalse);
    });
  });

  group('PatientImmunization JSON parsing & WHO/EPI presets', () {
    test('parses complete 0218 immunization JSON accurately', () {
      final item = PatientImmunization.fromJson(_immunizationJson());

      expect(item.id, 'imm-1');
      expect(item.vaccineCode, 'CVX-141');
      expect(item.vaccineName, 'Seasonal Influenza');
      expect(item.doseNumber, 1);
      expect(item.administeredOn, DateTime(2026, 11, 15));
      expect(item.site, ImmunizationSite.leftDeltoid);
      expect(item.lotNumber, 'FLU-2026-A');
      expect(item.isDueSoon, isTrue);
      expect(item.isOverdue, isFalse);
    });

    test('handles null optional fields and invalid site safely', () {
      final item = PatientImmunization.fromJson(<String, dynamic>{
        'id': 'imm-2',
        'patient_id': 'pat-1',
        'facility_id': 'fac-1',
        'vaccine_code': 'CVX-08',
        'vaccine_name': 'Hepatitis B',
        'dose_number': 3,
        'administered_on': '2025-06-10',
        'site': 'unknown_site',
        'is_due_soon': false,
        'is_overdue': true,
      });

      expect(item.site, isNull);
      expect(item.lotNumber, isNull);
      expect(item.nextDueDate, isNull);
      expect(item.displayFacilityName, 'Verified facility');
      expect(item.isOverdue, isTrue);
    });

    test('kWhoEpiVaccinePresets includes all 7 locked WHO/EPI CVX codes', () {
      final codes = kWhoEpiVaccinePresets.map((p) => p.code).toList();
      expect(
        codes,
        containsAll(<String>[
          'CVX-08',
          'CVX-19',
          'CVX-03',
          'CVX-190',
          'CVX-141',
          'CVX-115',
          'CVX-208',
        ]),
      );
      expect(kWhoEpiVaccinePresets.length, 7);
    });
  });

  group('CareMessagesThreadCard widget tests (360x640 light & dark)', () {
    late _MockCareMessageRepository mockRepo;
    late List<CareMessage> sampleMessages;

    setUp(() {
      mockRepo = _MockCareMessageRepository();
      sampleMessages = <CareMessage>[
        CareMessage.fromJson(_careMessageJson()),
        CareMessage.fromJson(
          _careMessageJson(
            id: 'msg-2',
            senderUserId: 'usr-pat-1',
            senderName: 'Tariq Jamil',
            senderRole: 'patient',
            category: 'medication',
            body: 'Should I take metformin before or after breakfast?',
            readByPatientAt: '2026-12-01T09:10:00Z',
            readByFacilityAt: '2026-12-01T09:15:00Z',
            isMine: true,
            createdAt: '2026-12-01T09:10:00Z',
          ),
        ),
      ];
      when(
        () => mockRepo.listMessages(
          patientId: any(named: 'patientId'),
          facilityId: any(named: 'facilityId'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer((_) async => sampleMessages);
      when(
        () => mockRepo.markMessagesRead(
          patientId: any(named: 'patientId'),
          facilityId: any(named: 'facilityId'),
        ),
      ).thenAnswer((_) async => 1);
      when(
        () => mockRepo.sendMessage(
          patientId: any(named: 'patientId'),
          facilityId: any(named: 'facilityId'),
          body: any(named: 'body'),
          category: any(named: 'category'),
          replyToId: any(named: 'replyToId'),
        ),
      ).thenAnswer((_) async => 'msg-new');
    });

    testWidgets('renders bubbles, chips, and read tick cleanly in light theme',
        (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            careMessageRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: CareMessagesThreadCard(
                  patientId: 'pat-1',
                  facilityId: 'fac-1',
                  facilityName: 'Wumi Dev Clinic',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Care messages'), findsOneWidget);
      expect(find.text('Dr. Amina Khan'), findsOneWidget);
      expect(find.text('Follow-up'), findsOneWidget);
      expect(find.text('Read'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('aggregate conversations require a selected facility and explicitly requested read receipt', (tester) async {
      final other = CareMessage.fromJson(_careMessageJson(
        id: 'msg-another', facilityId: 'fac-2', facilityName: 'Other clinic',
        body: 'Other thread only',
      ));
      when(() => mockRepo.listMessages(patientId: null, facilityId: null, limit: 50))
          .thenAnswer((_) async => [sampleMessages.first, other]);
      when(() => mockRepo.listMessages(patientId: 'pat-1', facilityId: 'fac-2', limit: 50))
          .thenAnswer((_) async => [other]);
      await tester.pumpWidget(ProviderScope(
        overrides: [careMessageRepositoryProvider.overrideWithValue(mockRepo)],
        child: MaterialApp(theme: _testTheme(Brightness.light), home: const Scaffold(
          body: SingleChildScrollView(child: CareMessagesThreadCard()),
        )),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Other thread only'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Other clinic'));
      await tester.pumpAndSettle();
      expect(find.text('Other thread only'), findsOneWidget);
      expect(find.text(sampleMessages.first.body), findsNothing);
      verifyNever(() => mockRepo.markMessagesRead(
        patientId: any(named: 'patientId'), facilityId: any(named: 'facilityId'),
      ));
      final read = find.text('Mark conversation as read');
      await tester.ensureVisible(read);
      await tester.tap(read);
      await tester.pumpAndSettle();
      verify(() => mockRepo.markMessagesRead(patientId: 'pat-1', facilityId: 'fac-2')).called(1);
    });

    testWidgets('renders cleanly at 360x640 in dark theme with zero overflow',
        (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            careMessageRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.dark),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: CareMessagesThreadCard(
                  patientId: 'pat-1',
                  facilityId: 'fac-1',
                  facilityName: 'Wumi Dev Clinic',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Care messages'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('collapses quietly when silentOnError is true and RPC fails',
        (tester) async {
      _setMobileViewport(tester);
      when(
        () => mockRepo.listMessages(
          patientId: any(named: 'patientId'),
          facilityId: any(named: 'facilityId'),
          limit: any(named: 'limit'),
        ),
      ).thenThrow(Exception('network_down'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            careMessageRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: CareMessagesThreadCard(
                patientId: 'pat-1',
                facilityId: 'fac-1',
                silentOnError: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Care messages'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('validates message length before sending', (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            careMessageRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: CareMessagesThreadCard(
                  patientId: 'pat-1',
                  facilityId: 'fac-1',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('care_message_composer_input')),
        'A',
      );
      await tester.ensureVisible(
        find.byKey(const Key('care_message_send_button')),
      );
      await tester.tap(find.byKey(const Key('care_message_send_button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Enter at least 2 characters before sending.'),
        findsOneWidget,
      );
      verifyNever(
        () => mockRepo.sendMessage(
          patientId: any(named: 'patientId'),
          facilityId: any(named: 'facilityId'),
          body: any(named: 'body'),
          category: any(named: 'category'),
          replyToId: any(named: 'replyToId'),
        ),
      );
    });

    testWidgets('sends valid care message and clears input', (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            careMessageRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: CareMessagesThreadCard(
                  patientId: 'pat-1',
                  facilityId: 'fac-1',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('care_message_composer_input')),
        'Can I reschedule my Thursday lab draw?',
      );
      await tester.ensureVisible(
        find.byKey(const Key('care_message_send_button')),
      );
      await tester.tap(find.byKey(const Key('care_message_send_button')));
      await tester.pumpAndSettle();

      verify(
        () => mockRepo.sendMessage(
          patientId: 'pat-1',
          facilityId: 'fac-1',
          body: 'Can I reschedule my Thursday lab draw?',
          category: CareMessageCategory.general,
          replyToId: null,
        ),
      ).called(1);
      expect(tester.takeException(), isNull);
    });
  });

  group('PatientImmunizationPassportCard widget tests (360x640 light & dark)',
      () {
    late _MockImmunizationRepository mockRepo;
    late List<PatientImmunization> sampleItems;

    setUp(() {
      mockRepo = _MockImmunizationRepository();
      sampleItems = <PatientImmunization>[
        PatientImmunization.fromJson(_immunizationJson()),
        PatientImmunization.fromJson(
          _immunizationJson(
            id: 'imm-2',
            vaccineCode: 'CVX-08',
            vaccineName: 'Hepatitis B',
            doseNumber: 3,
            administeredOn: '2025-10-01',
            nextDueDate: '2026-10-01',
            isDueSoon: false,
            isOverdue: true,
          ),
        ),
      ];
      when(
        () => mockRepo.listPatientImmunizations(
          patientId: any(named: 'patientId'),
        ),
      ).thenAnswer((_) async => sampleItems);
    });

    testWidgets(
        'renders WumiLogo.mark, dose badges, Due soon & Overdue in light theme',
        (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            immunizationRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: PatientImmunizationPassportCard(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(WumiLogo), findsOneWidget);
      expect(find.text('Immunization Passport'), findsOneWidget);
      expect(find.text('Seasonal Influenza'), findsOneWidget);
      expect(find.text('Dose 1'), findsOneWidget);
      expect(find.text('CVX-141'), findsOneWidget);
      expect(find.text('Due soon'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders cleanly at 360x640 in dark theme with zero overflow',
        (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            immunizationRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.dark),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: PatientImmunizationPassportCard(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Immunization Passport'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('collapses quietly when silentOnError is true and empty',
        (tester) async {
      _setMobileViewport(tester);
      when(
        () => mockRepo.listPatientImmunizations(
          patientId: any(named: 'patientId'),
        ),
      ).thenAnswer((_) async => const <PatientImmunization>[]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            immunizationRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: PatientImmunizationPassportCard(silentOnError: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Immunization Passport'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('RecordImmunizationSheet validation & submission (360x640)', () {
    testWidgets('renders cleanly in light & dark themes with zero overflow',
        (tester) async {
      _setMobileViewport(tester);

      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: _testTheme(brightness),
              home: const Scaffold(
                body: RecordImmunizationSheet(
                  patientId: 'pat-1',
                  facilityId: 'fac-1',
                  patientName: 'Tariq Jamil',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Record immunization'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('auto-fills code and name when selecting WHO/EPI preset',
        (tester) async {
      _setMobileViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: const Scaffold(
              body: RecordImmunizationSheet(
                patientId: 'pat-1',
                facilityId: 'fac-1',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('immunization_preset_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Typhoid TCV (CVX-190)').last);
      await tester.pumpAndSettle();

      final codeField = tester.widget<TextField>(
        find.byKey(const Key('immunization_code_input')),
      );
      final nameField = tester.widget<TextField>(
        find.byKey(const Key('immunization_name_input')),
      );
      expect(codeField.controller?.text, 'CVX-190');
      expect(nameField.controller?.text, 'Typhoid TCV');
    });

    testWidgets('rejects dose number outside 1..10', (tester) async {
      _setMobileViewport(tester);
      var called = false;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: Scaffold(
              body: RecordImmunizationSheet(
                patientId: 'pat-1',
                facilityId: 'fac-1',
                onRecord: (_) async {
                  called = true;
                  return 'imm-x';
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('immunization_dose_input')),
        '12',
      );
      await tester.ensureVisible(
        find.byKey(const Key('immunization_submit_button')),
      );
      await tester.tap(find.byKey(const Key('immunization_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('Dose number must be between 1 and 10.'), findsOneWidget);
      expect(called, isFalse);
    });

    testWidgets('submits valid immunization payload and invokes onRecorded',
        (tester) async {
      _setMobileViewport(tester);
      RecordImmunizationPayload? captured;
      String? recordedId;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: Scaffold(
              body: RecordImmunizationSheet(
                patientId: 'pat-1',
                facilityId: 'fac-1',
                onRecord: (payload) async {
                  captured = payload;
                  return 'imm-created-1';
                },
                onRecorded: (id) => recordedId = id,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('immunization_submit_button')),
      );
      await tester.tap(find.byKey(const Key('immunization_submit_button')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured!.patientId, 'pat-1');
      expect(captured!.facilityId, 'fac-1');
      expect(captured!.vaccineCode, 'CVX-08');
      expect(captured!.vaccineName, 'Hepatitis B');
      expect(captured!.doseNumber, 1);
      expect(recordedId, 'imm-created-1');
      expect(tester.takeException(), isNull);
    });
  });
}
