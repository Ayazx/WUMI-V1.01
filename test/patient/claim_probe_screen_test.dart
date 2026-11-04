import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/patient/data/claim_repository.dart';
import 'package:wumi_health/features/patient/domain/claim_match.dart';
import 'package:wumi_health/features/patient/presentation/claim_probe_screen.dart';
import 'package:wumi_health/features/patient/providers/claim_flow_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 02-09 Task 3 — proves the §A4c masked "Is this your account?" probe screen: the
// masked-only match display (incl. the L4 XXXXX-•••••••-• masked CNIC), the code-entry reveal
// after "Yes, this is me", one wrong code showing an inline retry, the SECOND wrong code
// rendering the audited ADMIN-REVIEW terminal (never a silent merge), an offline attempt
// surfacing the offline state (M6), and — critically — that the full CNIC is NEVER rendered
// anywhere on this screen.
//
// The repository is mocked (mocktail) so no live Supabase/network call is made — mirrors the
// established identity_capture_screen_test.dart pattern.

class _MockClaimRepository extends Mock implements ClaimRepository {}

void main() {
  late _MockClaimRepository repo;

  setUp(() {
    repo = _MockClaimRepository();
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        claimRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const ClaimProbeScreen(),
      ),
    );
  }

  const fullCnic = '3330011112223';
  const match = ClaimMatch(
    patientId: 'patient-id-abc',
    givenNameInitial: 'C.',
    familyNameInitial: 'T.',
    birthYear: 1985,
    cnicMasked: '33300-•••••••-•',
  );

  group('ClaimProbeScreen — §A4c masked probe (Plan 09 Task 3)', () {
    testWidgets(
        'shows ONLY the masked CNIC (33300-•••••••-•) and NEVER the full CNIC',
        (tester) async {
      when(
        () => repo.probeUnclaimedRecord(
          cnic: any(named: 'cnic'),
          errorMessage: any(named: 'errorMessage'),
          rateLimitedMessage: any(named: 'rateLimitedMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ),
      ).thenAnswer((_) async => match);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'CNIC'),
        fullCnic,
      );
      await tester.tap(find.byKey(const Key('claimProbe_probeSubmit')));
      await tester.pumpAndSettle();

      expect(find.text('33300-•••••••-•'), findsOneWidget);
      expect(find.textContaining(fullCnic), findsNothing,
          reason: 'The A4c probe screen must NEVER render the full 13-digit CNIC (T-02-38)');
    });

    testWidgets('"Yes, this is me" reveals the claim-code entry field',
        (tester) async {
      when(
        () => repo.probeUnclaimedRecord(
          cnic: any(named: 'cnic'),
          errorMessage: any(named: 'errorMessage'),
          rateLimitedMessage: any(named: 'rateLimitedMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ),
      ).thenAnswer((_) async => match);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'CNIC'), fullCnic);
      await tester.tap(find.byKey(const Key('claimProbe_probeSubmit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('claimProbe_yesThisIsMe')), findsOneWidget);
      expect(find.byKey(const Key('claimProbe_notMine')), findsOneWidget);

      await tester.tap(find.byKey(const Key('claimProbe_yesThisIsMe')));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsWidgets); // the hidden OtpCodeField input
      expect(find.text('Enter your claim code'), findsWidgets);
    });

    testWidgets('one wrong code shows the inline retry message',
        (tester) async {
      when(
        () => repo.probeUnclaimedRecord(
          cnic: any(named: 'cnic'),
          errorMessage: any(named: 'errorMessage'),
          rateLimitedMessage: any(named: 'rateLimitedMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ),
      ).thenAnswer((_) async => match);
      when(
        () => repo.claimWithCode(
          patientId: any(named: 'patientId'),
          code: any(named: 'code'),
          pendingConsent: any(named: 'pendingConsent'),
          invalidCodeMessage: any(named: 'invalidCodeMessage'),
          adminReviewMessage: any(named: 'adminReviewMessage'),
          alreadyClaimedMessage: any(named: 'alreadyClaimedMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ),
      ).thenThrow(const ClaimException("That code didn't match. Try again."));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'CNIC'), fullCnic);
      await tester.tap(find.byKey(const Key('claimProbe_probeSubmit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('claimProbe_yesThisIsMe')));
      await tester.pumpAndSettle();

      // OtpCodeField's public API is backed by ONE hidden TextField (otp_code_field.dart);
      // enterText on it fires the single onCompleted/onChanged pair.
      await tester.enterText(find.byType(TextField).last, '123456');
      await tester.pump();
      await tester.tap(find.byKey(const Key('claimProbe_claimSubmit')));
      await tester.pumpAndSettle();

      expect(find.text("That code didn't match. Try again."), findsOneWidget);
    });

    testWidgets(
        'the SECOND wrong code renders the audited ADMIN-REVIEW terminal (no further code field)',
        (tester) async {
      when(
        () => repo.probeUnclaimedRecord(
          cnic: any(named: 'cnic'),
          errorMessage: any(named: 'errorMessage'),
          rateLimitedMessage: any(named: 'rateLimitedMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ),
      ).thenAnswer((_) async => match);
      when(
        () => repo.claimWithCode(
          patientId: any(named: 'patientId'),
          code: any(named: 'code'),
          pendingConsent: any(named: 'pendingConsent'),
          invalidCodeMessage: any(named: 'invalidCodeMessage'),
          adminReviewMessage: any(named: 'adminReviewMessage'),
          alreadyClaimedMessage: any(named: 'alreadyClaimedMessage'),
          errorMessage: any(named: 'errorMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ),
      ).thenThrow(const ClaimException(
        "We couldn't verify this. For your security, this needs an admin review before it can be linked — we've flagged it.",
        adminReview: true,
      ));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'CNIC'), fullCnic);
      await tester.tap(find.byKey(const Key('claimProbe_probeSubmit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('claimProbe_yesThisIsMe')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, '000000');
      await tester.pump();
      await tester.tap(find.byKey(const Key('claimProbe_claimSubmit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('claimProbe_adminReviewTerminal')), findsOneWidget);
      expect(find.byKey(const Key('claimProbe_claimSubmit')), findsNothing,
          reason: 'The ADMIN-REVIEW terminal must offer no further code field (T-02-40/41)');
      expect(find.textContaining(fullCnic), findsNothing);
    });

    testWidgets('an offline probe attempt surfaces the offline state (M6)',
        (tester) async {
      when(
        () => repo.probeUnclaimedRecord(
          cnic: any(named: 'cnic'),
          errorMessage: any(named: 'errorMessage'),
          rateLimitedMessage: any(named: 'rateLimitedMessage'),
          offlineMessage: any(named: 'offlineMessage'),
        ),
      ).thenThrow(const ClaimException("You're offline — try again when connected.",
          offline: true));

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'CNIC'), fullCnic);
      await tester.tap(find.byKey(const Key('claimProbe_probeSubmit')));
      await tester.pumpAndSettle();

      expect(find.text("You're offline — try again when connected."), findsOneWidget);
    });
  });
}
