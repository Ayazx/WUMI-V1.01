import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wumi_health/core/theme/app_color_tokens.dart';
import 'package:wumi_health/core/theme/app_theme_extension.dart';
import 'package:wumi_health/core/widgets/wumi_logo.dart';
import 'package:wumi_health/features/certificates/certificate_models.dart';
import 'package:wumi_health/features/certificates/certificate_providers.dart';
import 'package:wumi_health/features/certificates/certificate_repository.dart';
import 'package:wumi_health/features/certificates/widgets/certificates_wallet_card.dart';

class _MockCertificateRepository extends Mock
    implements CertificateRepository {}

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

Map<String, dynamic> _certificateJson({
  String id = 'cert-1',
  String verificationCode = 'WMC-A1B2C3D4',
  String patientId = 'pat-1',
  String facilityId = 'fac-1',
  String? facilityName = 'Wumi Dev Clinic',
  String? encounterId = 'enc-1',
  String? issuedByName = 'Dr. Amina Khan',
  String certificateType = 'medical_fitness',
  String title = 'Medical Fitness Certificate',
  String summaryText =
      'Patient examined and found medically fit to resume regular duties.',
  String? clinicalNotes = 'BP 118/76 mmHg, normal cardiopulmonary exam.',
  String validFrom = '2026-12-01',
  String? validUntil = '2026-12-31',
  String status = 'issued',
  String issuedAt = '2026-12-01T10:30:00Z',
  String? revokedAt,
  String? revocationReason,
  bool isExpired = false,
}) =>
    <String, dynamic>{
      'id': id,
      'verification_code': verificationCode,
      'patient_id': patientId,
      'facility_id': facilityId,
      'facility_name': facilityName,
      'encounter_id': encounterId,
      'issued_by_name': issuedByName,
      'certificate_type': certificateType,
      'title': title,
      'summary_text': summaryText,
      'clinical_notes': clinicalNotes,
      'valid_from': validFrom,
      'valid_until': validUntil,
      'status': status,
      'issued_at': issuedAt,
      'revoked_at': revokedAt,
      'revocation_reason': revocationReason,
      'is_expired': isExpired,
    };

void main() {
  setUpAll(() {
    registerFallbackValue(CertificateType.medicalFitness);
    registerFallbackValue(DateTime(2026, 12, 1));
  });

  group('MedicalCertificate & verification JSON parsing', () {
    test('parses complete 0219 certificate JSON accurately', () {
      final cert = MedicalCertificate.fromJson(_certificateJson());

      expect(cert.id, 'cert-1');
      expect(cert.verificationCode, 'WMC-A1B2C3D4');
      expect(cert.patientId, 'pat-1');
      expect(cert.facilityId, 'fac-1');
      expect(cert.facilityName, 'Wumi Dev Clinic');
      expect(cert.encounterId, 'enc-1');
      expect(cert.issuedByName, 'Dr. Amina Khan');
      expect(cert.certificateType, CertificateType.medicalFitness);
      expect(cert.certificateType.label, 'Medical fitness');
      expect(cert.title, 'Medical Fitness Certificate');
      expect(cert.validFrom, DateTime(2026, 12, 1));
      expect(cert.validUntil, DateTime(2026, 12, 31));
      expect(cert.status, CertificateStatus.issued);
      expect(cert.validityAt(DateTime.utc(2026, 12, 2)),
          CertificateValidity.active);
      expect(cert.isRevoked, isFalse);
      expect(cert.isExpired, isFalse);
      expect(
        cert.verificationQrPayload,
        'https://app.wumihealth.com/verify?code=WMC-A1B2C3D4',
      );
    });

    test('handles null optional fields and unknown enum values safely', () {
      final cert = MedicalCertificate.fromJson(<String, dynamic>{
        'id': 'cert-2',
        'verification_code': 'WMC-99887766',
        'patient_id': 'pat-1',
        'facility_id': 'fac-1',
        'certificate_type': 'unknown_type',
        'title': 'Sick Leave Note',
        'summary_text': 'Advised 3 days of medical rest following fever.',
        'valid_from': '2026-11-01',
        'status': 'revoked',
        'issued_at': '2026-11-01T08:00:00Z',
        'revocation_reason': 'Issued with incorrect dates.',
        'is_expired': true,
      });

      expect(cert.certificateType, CertificateType.medicalFitness);
      expect(cert.status, CertificateStatus.revoked);
      expect(cert.isRevoked, isTrue);
      expect(cert.isActive, isFalse);
      expect(cert.displayFacilityName, 'Verified facility');
      expect(cert.displayIssuedBy, 'Attending clinician');
      expect(cert.validUntil, isNull);
    });

    test('validity covers the full clinic date and respects revocation', () {
      final oneDay = MedicalCertificate.fromJson(_certificateJson(
        validFrom: '2026-12-02', validUntil: '2026-12-02',
      ));
      expect(oneDay.validityAt(DateTime.utc(2026, 12, 1, 18, 59, 59)),
          CertificateValidity.upcoming);
      expect(oneDay.validityAt(DateTime.utc(2026, 12, 1, 19)),
          CertificateValidity.active);
      expect(oneDay.validityAt(DateTime.utc(2026, 12, 2, 18, 59, 59)),
          CertificateValidity.active);
      expect(oneDay.validityAt(DateTime.utc(2026, 12, 2, 19)),
          CertificateValidity.expired);
      final revoked = MedicalCertificate.fromJson(_certificateJson(status: 'revoked'));
      expect(revoked.validityAt(DateTime.utc(2026, 7, 1)),
          CertificateValidity.revoked);
    });

    test(
      'parses IssuedCertificateReceipt from api_issue_medical_certificate',
      () {
        final receipt = IssuedCertificateReceipt.fromJson(<String, dynamic>{
          'id': 'cert-new-1',
          'verification_code': 'WMC-DEADBEEF',
          'status': 'issued',
          'issued_at': '2026-12-02T09:15:00Z',
        });

        expect(receipt.id, 'cert-new-1');
        expect(receipt.verificationCode, 'WMC-DEADBEEF');
        expect(receipt.status, CertificateStatus.issued);
        expect(receipt.issuedAt, DateTime.utc(2026, 12, 2, 9, 15));
      },
    );

    test('parses zero-PHI valid CertificateVerificationResult accurately', () {
      final result = CertificateVerificationResult.fromJson(<String, dynamic>{
        'found': true,
        'valid': true,
        'verification_code': 'WMC-A1B2C3D4',
        'status': 'issued',
        'certificate_type': 'sick_leave',
        'facility_name': 'Wumi Dev Clinic',
        'issued_at': '2026-12-01T10:30:00Z',
        'valid_from': '2026-12-01',
        'valid_until': '2026-12-04',
        'is_expired': false,
      });

      expect(result.found, isTrue);
      expect(result.valid, isTrue);
      expect(result.verificationCode, 'WMC-A1B2C3D4');
      expect(result.status, CertificateStatus.issued);
      expect(result.certificateType, CertificateType.sickLeave);
      expect(result.facilityName, 'Wumi Dev Clinic');
      expect(result.isExpired, isFalse);
    });

    test('parses not-found CertificateVerificationResult safely', () {
      final result = CertificateVerificationResult.fromJson(<String, dynamic>{
        'found': false,
        'valid': false,
      });

      expect(result.found, isFalse);
      expect(result.valid, isFalse);
      expect(result.verificationCode, isNull);
      expect(result.facilityName, isNull);
    });

    test(
      'parses revoked and expired CertificateVerificationResult as invalid',
      () {
        final result = CertificateVerificationResult.fromJson(<String, dynamic>{
          'found': true,
          'valid': false,
          'verification_code': 'WMC-11223344',
          'status': 'revoked',
          'certificate_type': 'discharge_summary',
          'facility_name': 'Wumi Dev Clinic',
          'is_expired': true,
        });

        expect(result.found, isTrue);
        expect(result.valid, isFalse);
        expect(result.status, CertificateStatus.revoked);
        expect(result.isExpired, isTrue);
      },
    );
  });

  group('PatientCertificatesWalletCard widget tests (360x640 light & dark)', () {
    late _MockCertificateRepository mockRepo;
    late List<MedicalCertificate> sampleCerts;

    setUp(() {
      mockRepo = _MockCertificateRepository();
      sampleCerts = <MedicalCertificate>[
        MedicalCertificate.fromJson(_certificateJson(
          validFrom: '2000-01-01', validUntil: null,
        )),
        MedicalCertificate.fromJson(
          _certificateJson(
            id: 'cert-2',
            verificationCode: 'WMC-55667788',
            certificateType: 'sick_leave',
            title: '3-Day Medical Rest Certificate',
            summaryText:
                'Patient examined and advised 3 days of medical rest.',
            validFrom: '2026-11-10',
            validUntil: '2026-11-13',
            status: 'issued',
            isExpired: true,
          ),
        ),
        MedicalCertificate.fromJson(
          _certificateJson(
            id: 'cert-3',
            verificationCode: 'WMC-00112233',
            certificateType: 'referral_letter',
            title: 'Specialist Referral Letter',
            status: 'revoked',
            revocationReason: 'Replaced with updated referral dates.',
            isExpired: false,
          ),
        ),
      ];
      when(
        () => mockRepo.listPatientCertificates(
          patientId: any(named: 'patientId'),
          facilityId: any(named: 'facilityId'),
        ),
      ).thenAnswer((_) async => sampleCerts);
    });

    testWidgets(
      'renders WumiLogo, WMC code chip, and badges cleanly in light theme',
      (tester) async {
        _setMobileViewport(tester);
        final future = DateTime.now().toUtc().add(const Duration(days: 30));
        sampleCerts.add(MedicalCertificate.fromJson(_certificateJson(
          id: 'future-cert', verificationCode: 'WMC-55660000',
          validFrom: future.toIso8601String().split('T').first, validUntil: null,
        )));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              certificateRepositoryProvider.overrideWithValue(mockRepo),
            ],
            child: MaterialApp(
              theme: _testTheme(Brightness.light),
              home: const Scaffold(
                body: SingleChildScrollView(
                  padding: EdgeInsets.all(12),
                  child: PatientCertificatesWalletCard(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(WumiLogo), findsOneWidget);
        expect(find.text('Medical Certificates'), findsOneWidget);
        expect(find.text('WMC-A1B2C3D4'), findsOneWidget);
        expect(find.text('Verified'), findsOneWidget);
        expect(find.text('Not yet valid'), findsOneWidget);
        expect(find.text('1 active · 4 total'), findsOneWidget);
        expect(find.text('Expired'), findsOneWidget);
        expect(find.text('Revoked'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders cleanly at 360x640 in dark theme with zero overflow',
      (tester) async {
        _setMobileViewport(tester);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              certificateRepositoryProvider.overrideWithValue(mockRepo),
            ],
            child: MaterialApp(
              theme: _testTheme(Brightness.dark),
              home: const Scaffold(
                body: SingleChildScrollView(
                  padding: EdgeInsets.all(12),
                  child: PatientCertificatesWalletCard(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Medical Certificates'), findsOneWidget);
        expect(find.text('WMC-A1B2C3D4'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'expands QrImageView on tap in light & dark themes',
      (tester) async {
        _setMobileViewport(tester);

        for (final brightness in Brightness.values) {
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey<Brightness>(brightness),
              overrides: [
                certificateRepositoryProvider.overrideWithValue(mockRepo),
              ],
              child: MaterialApp(
                theme: _testTheme(brightness),
                home: const Scaffold(
                  body: SingleChildScrollView(
                    padding: EdgeInsets.all(12),
                    child: PatientCertificatesWalletCard(),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(QrImageView), findsNothing);
          await tester.tap(find.byKey(const Key('cert_toggle_qr_cert-1')));
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('cert_qr_view_cert-1')), findsOneWidget);
          expect(find.text('Hide QR'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'collapses quietly when silentOnError is true and RPC fails',
      (tester) async {
        _setMobileViewport(tester);
        when(
          () => mockRepo.listPatientCertificates(
            patientId: any(named: 'patientId'),
            facilityId: any(named: 'facilityId'),
          ),
        ).thenThrow(Exception('offline'));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              certificateRepositoryProvider.overrideWithValue(mockRepo),
            ],
            child: MaterialApp(
              theme: _testTheme(Brightness.light),
              home: const Scaffold(
                body: PatientCertificatesWalletCard(silentOnError: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Medical Certificates'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'collapses quietly when silentOnError is true and list empty',
      (tester) async {
        _setMobileViewport(tester);
        when(
          () => mockRepo.listPatientCertificates(
            patientId: any(named: 'patientId'),
            facilityId: any(named: 'facilityId'),
          ),
        ).thenAnswer((_) async => const <MedicalCertificate>[]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              certificateRepositoryProvider.overrideWithValue(mockRepo),
            ],
            child: MaterialApp(
              theme: _testTheme(Brightness.light),
              home: const Scaffold(
                body: PatientCertificatesWalletCard(silentOnError: true),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Medical Certificates'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('IssueCertificateSheet validation & submission (360x640)', () {
    testWidgets(
      'renders cleanly in light & dark themes with zero overflow',
      (tester) async {
        _setMobileViewport(tester);

        for (final brightness in Brightness.values) {
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey<Brightness>(brightness),
              child: MaterialApp(
                theme: _testTheme(brightness),
                home: const Scaffold(
                  body: IssueCertificateSheet(
                    patientId: 'pat-1',
                    facilityId: 'fac-1',
                    patientName: 'Tariq Jamil',
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Issue medical certificate'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('rejects title shorter than 4 characters', (tester) async {
      _setMobileViewport(tester);
      var called = false;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: _testTheme(Brightness.light),
            home: Scaffold(
              body: IssueCertificateSheet(
                patientId: 'pat-1',
                facilityId: 'fac-1',
                onIssue: (_) async {
                  called = true;
                  return const IssuedCertificateReceipt(
                    id: 'c1',
                    verificationCode: 'WMC-12345678',
                    status: CertificateStatus.issued,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('certificate_title_input')),
        'Fit',
      );
      await tester.enterText(
        find.byKey(const Key('certificate_summary_input')),
        'Patient is medically fit to return to work.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('certificate_submit_button')),
      );
      await tester.tap(find.byKey(const Key('certificate_submit_button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Title must be between 4 and 160 characters.'),
        findsOneWidget,
      );
      expect(called, isFalse);
    });

    testWidgets(
      'rejects attestation summary shorter than 10 characters',
      (tester) async {
        _setMobileViewport(tester);
        var called = false;

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: _testTheme(Brightness.light),
              home: Scaffold(
                body: IssueCertificateSheet(
                  patientId: 'pat-1',
                  facilityId: 'fac-1',
                  onIssue: (_) async {
                    called = true;
                    return const IssuedCertificateReceipt(
                      id: 'c1',
                      verificationCode: 'WMC-12345678',
                      status: CertificateStatus.issued,
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('certificate_title_input')),
          'Medical Fitness Certificate',
        );
        await tester.enterText(
          find.byKey(const Key('certificate_summary_input')),
          'Too short',
        );
        await tester.ensureVisible(
          find.byKey(const Key('certificate_submit_button')),
        );
        await tester.tap(find.byKey(const Key('certificate_submit_button')));
        await tester.pumpAndSettle();

        expect(
          find.text('Certificate attestation must be at least 10 characters.'),
          findsOneWidget,
        );
        expect(called, isFalse);
      },
    );

    testWidgets(
      'submits valid certificate payload and invokes onIssued',
      (tester) async {
        _setMobileViewport(tester);
        IssueCertificatePayload? captured;
        IssuedCertificateReceipt? issuedReceipt;

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: _testTheme(Brightness.light),
              home: Scaffold(
                body: IssueCertificateSheet(
                  patientId: 'pat-1',
                  facilityId: 'fac-1',
                  encounterId: 'enc-42',
                  onIssue: (payload) async {
                    captured = payload;
                    return const IssuedCertificateReceipt(
                      id: 'cert-issued-1',
                      verificationCode: 'WMC-CAFEBABE',
                      status: CertificateStatus.issued,
                    );
                  },
                  onIssued: (receipt) => issuedReceipt = receipt,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('certificate_type_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sick leave').last);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('certificate_title_input')),
          '3-Day Sick Leave Certificate',
        );
        await tester.enterText(
          find.byKey(const Key('certificate_summary_input')),
          'Patient examined and advised 3 days of complete medical rest.',
        );
        await tester.enterText(
          find.byKey(const Key('certificate_notes_input')),
          'Viral upper respiratory infection; afebrile at review.',
        );
        await tester.ensureVisible(
          find.byKey(const Key('certificate_submit_button')),
        );
        await tester.tap(find.byKey(const Key('certificate_submit_button')));
        await tester.pumpAndSettle();

        expect(captured, isNotNull);
        expect(captured!.patientId, 'pat-1');
        expect(captured!.facilityId, 'fac-1');
        expect(captured!.encounterId, 'enc-42');
        expect(captured!.certificateType, CertificateType.sickLeave);
        expect(captured!.title, '3-Day Sick Leave Certificate');
        expect(
          captured!.summaryText,
          'Patient examined and advised 3 days of complete medical rest.',
        );
        expect(
          captured!.clinicalNotes,
          'Viral upper respiratory infection; afebrile at review.',
        );
        expect(issuedReceipt?.verificationCode, 'WMC-CAFEBABE');
        expect(tester.takeException(), isNull);
      },
    );
  });
}
