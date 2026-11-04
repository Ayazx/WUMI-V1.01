import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/patient/data/patient_repository.dart';
import 'package:wumi_health/features/patient/domain/patient_identity.dart';
import 'package:wumi_health/features/patient/presentation/identity_capture_screen.dart';
import 'package:wumi_health/features/patient/providers/patient_identity_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 05 Task 2 — proves the §A1 identity-capture screen (compact
// one-screen locked composition): the segmented ID-type picker, CNIC
// format-on-blur + inline error, "None yet" does NOT block Save, the honest
// e-KYC "Verification pending" chip (never "Verified"), the shared
// complete_missing_info_form composition, and the save call + the
// cnic-matches-existing-record claim-probe routing.
//
// The repository is mocked (mocktail) so no live Supabase/network call is
// made — mirrors the established biometric_provider_test.dart pattern.

class _MockPatientRepository extends Mock implements PatientRepository {}

void main() {
  late _MockPatientRepository repo;

  setUpAll(() {
    registerFallbackValue(DateTime(2000));
  });

  setUp(() {
    repo = _MockPatientRepository();
    when(() => repo.getMyIdentity()).thenAnswer((_) async => null);
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        patientRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const IdentityCaptureScreen(),
      ),
    );
  }

  group('IdentityCaptureScreen — §A1 compact one-screen (Plan 05 Task 2)', () {
    testWidgets('renders the segmented ID-type picker with all 4 segments',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.byWidgetPredicate((w) => w is SegmentedButton),
          findsOneWidget);
      expect(find.text('CNIC'), findsWidgets);
      expect(find.text('B-Form'), findsOneWidget);
      expect(find.text('Passport'), findsOneWidget);
      expect(find.text('None yet'), findsOneWidget);
    });

    testWidgets(
        'CNIC field display-formats to XXXXX-XXXXXXX-X on blur and shows '
        'the honest e-KYC "Verification pending" chip', (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // CNIC segment selected by default; enter a valid raw-13 CNIC.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'CNIC'),
        '1234512345671',
      );
      // Blur the field to trigger format-on-blur. A bare `Text` tap (e.g.
      // the AppBar title) does NOT hit-test through to steal focus from the
      // CNIC field's TapRegion, so unfocus explicitly — this is what "the
      // field lost focus" means from the FocusNode listener's perspective.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      expect(find.text('12345-1234567-1'), findsOneWidget,
          reason: 'CNIC must display-format to XXXXX-XXXXXXX-X on blur');

      // The honest e-KYC chip — "Verification pending", never "Verified".
      expect(find.text('Verification pending'), findsOneWidget);
      expect(find.text('Verified'), findsNothing,
          reason:
              'There must be no UI path rendering a fake "Verified" state '
              '(ENGINEERING.md §2.1, D2-06)');
    });

    testWidgets('a short CNIC shows the inline "must be 13 digits" error',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'CNIC'),
        '12345',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      expect(find.text('CNIC must be 13 digits.'), findsOneWidget);
    });

    testWidgets(
        '"None yet" hides the identifier field and does NOT block Save '
        '(soft prompt, not a hard gate)', (tester) async {
      when(
        () => repo.saveIdentity(
          identifierType: any(named: 'identifierType'),
          cnic: any(named: 'cnic'),
          bform: any(named: 'bform'),
          passport: any(named: 'passport'),
          givenName: any(named: 'givenName'),
          familyName: any(named: 'familyName'),
          gender: any(named: 'gender'),
          birthDate: any(named: 'birthDate'),
          errorMessage: any(named: 'errorMessage'),
          cnicMatchesExistingRecordMessage:
              any(named: 'cnicMatchesExistingRecordMessage'),
        ),
      ).thenAnswer((_) async => 'patient-id-123');
      when(() => repo.getMyIdentity()).thenAnswer(
        (_) async => const PatientIdentity(
          id: 'patient-id-123',
          appId: 'WMH-0000000O',
          cardToken: 'token',
          identifiers: [],
        ),
      );

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('None yet'));
      await tester.pumpAndSettle();

      // The identifier field (CNIC input) and its e-KYC chip are gone; the
      // calm "add later" note is shown instead.
      expect(find.widgetWithText(TextFormField, 'CNIC'), findsNothing);
      expect(find.text('No ID yet? You can add one later.'), findsOneWidget);

      // Save is NOT blocked by the missing identifier.
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save identity'));
      await tester.pumpAndSettle();

      verify(
        () => repo.saveIdentity(
          identifierType: null,
          cnic: null,
          bform: null,
          passport: null,
          givenName: any(named: 'givenName'),
          familyName: any(named: 'familyName'),
          gender: any(named: 'gender'),
          birthDate: any(named: 'birthDate'),
          errorMessage: any(named: 'errorMessage'),
          cnicMatchesExistingRecordMessage:
              any(named: 'cnicMatchesExistingRecordMessage'),
        ),
      ).called(1);
      expect(find.text('Identity saved.'), findsOneWidget);
    });

    testWidgets('composes the shared complete_missing_info_form fields',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // The shared form's DoB + Gender fields are present (paired on one row).
      expect(find.text('Date of birth'), findsOneWidget);
      expect(find.text('Gender'), findsOneWidget);
    });

    testWidgets(
        'a cnicMatchesExistingRecord save result surfaces the claim-probe '
        'affordance instead of a generic error', (tester) async {
      when(
        () => repo.saveIdentity(
          identifierType: any(named: 'identifierType'),
          cnic: any(named: 'cnic'),
          bform: any(named: 'bform'),
          passport: any(named: 'passport'),
          givenName: any(named: 'givenName'),
          familyName: any(named: 'familyName'),
          gender: any(named: 'gender'),
          birthDate: any(named: 'birthDate'),
          errorMessage: any(named: 'errorMessage'),
          cnicMatchesExistingRecordMessage:
              any(named: 'cnicMatchesExistingRecordMessage'),
        ),
      ).thenThrow(
        const PatientIdentityException(
          'That CNIC is already on file. If this is you, you can claim that record.',
          isCnicMatchesExistingRecord: true,
        ),
      );

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'CNIC'),
        '1234512345671',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save identity'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'That CNIC is already on file. If this is you, you can claim that record.',
        ),
        findsOneWidget,
        reason:
            'A duplicate CNIC must route to the "is this your record?" claim '
            'affordance, not a dead-end generic error',
      );

      // S11 -- this test was NAMED "surfaces the claim-probe affordance" and
      // its reason said "not a dead-end generic error", while asserting only
      // that the TEXT appeared. The text WAS the dead end: no affordance
      // existed and none had ever been built, so this row stayed green for
      // months over exactly the defect it claims to guard. Asserting the copy
      // is not asserting the action (M-010).
      expect(
        find.widgetWithText(TextButton, 'Claim that record'),
        findsOneWidget,
        reason: 'the copy promises "you can claim that record" -- the action '
            'that makes that true must be on screen',
      );
    });

    testWidgets(
        'tapping "Claim that record" actually opens the A4c claim probe '
        '(S11 -- the probe had NO production entry point on either rail)',
        (tester) async {
      when(
        () => repo.saveIdentity(
          identifierType: any(named: 'identifierType'),
          cnic: any(named: 'cnic'),
          bform: any(named: 'bform'),
          passport: any(named: 'passport'),
          givenName: any(named: 'givenName'),
          familyName: any(named: 'familyName'),
          gender: any(named: 'gender'),
          birthDate: any(named: 'birthDate'),
          errorMessage: any(named: 'errorMessage'),
          cnicMatchesExistingRecordMessage:
              any(named: 'cnicMatchesExistingRecordMessage'),
        ),
      ).thenThrow(
        const PatientIdentityException(
          'That CNIC is already on file. If this is you, you can claim that record.',
          isCnicMatchesExistingRecord: true,
        ),
      );

      // A real router, because the defect was NAVIGATION: the widget rendered
      // perfectly and simply went nowhere.
      final router = GoRouter(
        initialLocation: RouteNames.identityCapture,
        routes: [
          GoRoute(
            path: RouteNames.identityCapture,
            builder: (_, __) => const IdentityCaptureScreen(),
          ),
          GoRoute(
            path: RouteNames.claimProbe,
            builder: (_, __) =>
                const Scaffold(body: Text('A4C CLAIM PROBE')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [patientRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp.router(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('en'), Locale('ur')],
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'CNIC'),
        '1234512345671',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save identity'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Claim that record'));
      await tester.pumpAndSettle();

      expect(find.text('A4C CLAIM PROBE'), findsOneWidget);
    });

    testWidgets(
        'an empty B-Form value shows the inline required-field error and '
        'does NOT call saveIdentity (WR-01, 02-REVIEW.md)', (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('B-Form'));
      await tester.pumpAndSettle();

      // Leave the B-Form field blank and try to Save.
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save identity'));
      await tester.pumpAndSettle();

      expect(find.text('This field is required.'), findsOneWidget);
      verifyNever(
        () => repo.saveIdentity(
          identifierType: any(named: 'identifierType'),
          cnic: any(named: 'cnic'),
          bform: any(named: 'bform'),
          passport: any(named: 'passport'),
          givenName: any(named: 'givenName'),
          familyName: any(named: 'familyName'),
          gender: any(named: 'gender'),
          birthDate: any(named: 'birthDate'),
          errorMessage: any(named: 'errorMessage'),
          cnicMatchesExistingRecordMessage:
              any(named: 'cnicMatchesExistingRecordMessage'),
        ),
      );
    });

    testWidgets(
        'an empty Passport value shows the inline required-field error and '
        'does NOT call saveIdentity (WR-01, 02-REVIEW.md)', (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Passport'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save identity'));
      await tester.pumpAndSettle();

      expect(find.text('This field is required.'), findsOneWidget);
      verifyNever(
        () => repo.saveIdentity(
          identifierType: any(named: 'identifierType'),
          cnic: any(named: 'cnic'),
          bform: any(named: 'bform'),
          passport: any(named: 'passport'),
          givenName: any(named: 'givenName'),
          familyName: any(named: 'familyName'),
          gender: any(named: 'gender'),
          birthDate: any(named: 'birthDate'),
          errorMessage: any(named: 'errorMessage'),
          cnicMatchesExistingRecordMessage:
              any(named: 'cnicMatchesExistingRecordMessage'),
        ),
      );
    });

    testWidgets(
        'a non-empty B-Form value passes validation and saveIdentity is '
        'called with the trimmed value', (tester) async {
      when(
        () => repo.saveIdentity(
          identifierType: any(named: 'identifierType'),
          cnic: any(named: 'cnic'),
          bform: any(named: 'bform'),
          passport: any(named: 'passport'),
          givenName: any(named: 'givenName'),
          familyName: any(named: 'familyName'),
          gender: any(named: 'gender'),
          birthDate: any(named: 'birthDate'),
          errorMessage: any(named: 'errorMessage'),
          cnicMatchesExistingRecordMessage:
              any(named: 'cnicMatchesExistingRecordMessage'),
        ),
      ).thenAnswer((_) async => 'patient-id-123');
      when(() => repo.getMyIdentity()).thenAnswer(
        (_) async => const PatientIdentity(
          id: 'patient-id-123',
          appId: 'WMH-0000000O',
          cardToken: 'token',
          identifiers: [],
        ),
      );

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('B-Form'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'B-Form number'),
        'BF-12345',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save identity'));
      await tester.pumpAndSettle();

      verify(
        () => repo.saveIdentity(
          identifierType: 'bform',
          cnic: null,
          bform: 'BF-12345',
          passport: null,
          givenName: any(named: 'givenName'),
          familyName: any(named: 'familyName'),
          gender: any(named: 'gender'),
          birthDate: any(named: 'birthDate'),
          errorMessage: any(named: 'errorMessage'),
          cnicMatchesExistingRecordMessage:
              any(named: 'cnicMatchesExistingRecordMessage'),
        ),
      ).called(1);
    });
  });
}
