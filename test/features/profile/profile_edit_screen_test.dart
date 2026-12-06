import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/profile/data/profile_repository.dart';
import 'package:wumi_health/features/profile/domain/patient_profile.dart';
import 'package:wumi_health/features/profile/presentation/email_phone_change_sheet.dart';
import 'package:wumi_health/features/profile/presentation/profile_edit_screen.dart';
import 'package:wumi_health/features/profile/providers/profile_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 03-08 Task 2 — proves the tiered profile-edit form (UI-SPEC §7, PAT-02 /
// D3-13): the FREE emergency-contact fields are editable + validate; the email /
// phone rows open the OTP change sheet (updateUser); the name/DoB/gender/address/
// blood-group rows are READ-ONLY with the verbatim deferred-verification line
// (DF-47); the CNIC row is read-only + formatted with NO edit control; a wrong
// OTP shows the specific mismatch copy. The repository is mocked (mocktail) so no
// live Supabase/network call is made — mirrors medical_info_screen_test.dart.

class _MockProfileRepository extends Mock implements ProfileRepository {}

PatientProfile _profile() => const PatientProfile(
      appId: 'WMH-DBST5QD',
      givenName: 'Dev',
      familyName: 'Patient',
      email: 'dev@wumihealth.dev',
      gender: 'male',
      cnic: '3520112223334',
      phone: '+923001234567',
      emergencyContactName: 'Next Kin',
      emergencyContactPhone: '03009998877',
    ).copyWith(birthDate: DateTime(1990, 4, 12));

void main() {
  late _MockProfileRepository repo;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = _MockProfileRepository();
    when(() => repo.loadProfile(errorMessage: any(named: 'errorMessage')))
        .thenAnswer((_) async => _profile());
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        profileRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const ProfileEditScreen(),
      ),
    );
  }

  group('ProfileEditScreen — UI-SPEC §7 (Plan 03-08 Task 2)', () {
    testWidgets('the emergency-contact fields are editable and pre-filled',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Pre-filled from the loaded profile.
      expect(find.text('Next Kin'), findsOneWidget);
      // The Save changes CTA is present (FREE tier).
      expect(find.text('Save changes'), findsOneWidget);

      // The name field accepts input.
      await tester.enterText(find.widgetWithText(TextField, 'Next Kin'), 'New Kin');
      await tester.pump();
      expect(find.text('New Kin'), findsOneWidget);
    });

    testWidgets('a phone without a name fails validation (free-tier validate)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Clear the name, keep a valid phone → the name-required validation fires.
      await tester.enterText(find.widgetWithText(TextField, 'Next Kin'), '');
      await tester.pump();
      await tester.tap(find.text('Save changes'));
      await tester.pump();

      expect(
        find.text('Add a name for this contact, or clear the phone number.'),
        findsOneWidget,
      );
      // The save never reached the repository.
      verifyNever(() => repo.updateEmergencyContact(
            name: any(named: 'name'),
            phone: any(named: 'phone'),
            errorMessage: any(named: 'errorMessage'),
          ));
    });

    testWidgets('the email row opens the OTP change sheet', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // The email value is shown with a Change affordance.
      expect(find.text('dev@wumihealth.dev'), findsOneWidget);
      // Two Change rows (email + phone) → tap the first.
      expect(find.text('Change'), findsNWidgets(2));
      await tester.tap(find.text('Change').first);
      await tester.pumpAndSettle();

      expect(find.byType(EmailPhoneChangeSheet), findsOneWidget);
      expect(find.text('Change your email'), findsOneWidget);
      expect(find.text('New email'), findsOneWidget);
    });

    testWidgets(
      'the name/DoB/gender/address/blood-group rows are read-only with the '
      'verbatim deferred-verification line',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 2200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // The five deferred rows are present (labels).
        expect(find.text('Full name'), findsOneWidget);
        expect(find.text('Date of birth'), findsOneWidget);
        expect(find.text('Gender'), findsOneWidget);
        expect(find.text('Address'), findsOneWidget);
        expect(find.text('Blood group'), findsOneWidget);

        // The DoB is formatted for display.
        expect(find.text('12 Apr 1990'), findsOneWidget);

        // The verbatim deferred-verification line appears on EVERY deferred row
        // (5 rows) — an honest read-only affordance, NOT a fake editor.
        expect(
          find.text(
              'Changing this needs document verification — coming in a later update.'),
          findsNWidgets(5),
        );
      },
    );

    testWidgets(
      'the CNIC row is read-only, formatted XXXXX-XXXXXXX-X, with no edit control',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 2200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // Formatted for display (raw 3520112223334 → 35201-1222333-4).
        expect(find.text('35201-1222333-4'), findsOneWidget);
        // The call/request note is shown; there is exactly ONE CNIC label and no
        // CNIC-specific "Change" affordance beyond the two contact-method rows.
        expect(find.text('CNIC'), findsOneWidget);
        expect(find.text('Change'), findsNWidgets(2)); // email + phone only
      },
    );

    testWidgets('mailbox link completion requires the confirmed account email', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const target = 'new@example.test';
      when(() => repo.startEmailChange(email: target, errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async {});
      when(() => repo.hasConfirmedEmail(target)).thenAnswer((_) async => false);
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'New email'), target);
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check email change'));
      await tester.pumpAndSettle();
      expect(find.text('Email updated.'), findsNothing);
      when(() => repo.hasConfirmedEmail(target)).thenAnswer((_) async => true);
      await tester.tap(find.text('Check email change'));
      await tester.pumpAndSettle();
      expect(find.text('Email updated.'), findsOneWidget);
    });

    testWidgets('a wrong OTP shows the specific mismatch copy', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // startEmailChange succeeds (code sent); confirmEmailChange throws with the
      // specific mismatch message the repo is handed.
      when(() => repo.startEmailChange(
            email: any(named: 'email'),
            errorMessage: any(named: 'errorMessage'),
          )).thenAnswer((_) async {});
      when(() => repo.confirmEmailChange(
            email: any(named: 'email'),
            code: any(named: 'code'),
            errorMessage: any(named: 'errorMessage'),
          )).thenAnswer((invocation) async {
        throw ProfileException(
          invocation.namedArguments[#errorMessage] as String,
        );
      });

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Open the email change sheet.
      await tester.tap(find.text('Change').first);
      await tester.pumpAndSettle();

      // Enter a new email + send the code.
      await tester.enterText(
          find.widgetWithText(TextField, 'New email'), 'new@wumihealth.dev');
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();

      // Enter a (wrong) 6-digit code → auto-verify on completion.
      await tester.enterText(find.byType(TextField).last, '000000');
      await tester.pumpAndSettle();

      // The SPECIFIC mismatch copy (with the target email interpolated).
      expect(
        find.textContaining("That code didn't match. Check the code we sent to"),
        findsOneWidget,
      );
      expect(find.textContaining('new@wumihealth.dev'), findsWidgets);
    });
  });
}
