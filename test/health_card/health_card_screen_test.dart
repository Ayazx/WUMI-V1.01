import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/health_card/presentation/health_card_screen.dart';
import 'package:wumi_health/features/patient/data/patient_repository.dart';
import 'package:wumi_health/features/patient/domain/patient_identity.dart';
import 'package:wumi_health/features/patient/providers/patient_identity_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 06 Task 2 — proves the real Glass-Sky "boarding pass" health card (§A2)
// replacing the Phase-1 placeholder: the QR encodes ONLY the opaque
// card_token (REC-04 — never PHI), the empty state hosts the soft prompt when
// no identity exists, and "Regenerate card" shows a destructive confirm and
// swaps the rendered QR on success.
//
// The repository is mocked (mocktail) so no live Supabase/network call is
// made — mirrors identity_capture_screen_test.dart's established pattern.

class _MockPatientRepository extends Mock implements PatientRepository {}

const _identity = PatientIdentity(
  id: 'patient-id-123',
  appId: 'WMH-0000000O',
  cardToken: 'opaque-card-token-abc123',
  identifiers: [],
  givenName: 'Ayesha',
  familyName: 'Khan',
  gender: 'female',
);

void main() {
  late _MockPatientRepository repo;

  setUp(() {
    repo = _MockPatientRepository();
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
        home: const HealthCardScreen(),
      ),
    );
  }

  group('HealthCardScreen (REC-04, §A2 boarding pass) — Plan 06 Task 2', () {
    testWidgets(
      'renders the health card with the patient App ID and demographics',
      (tester) async {
        when(() => repo.getMyIdentity()).thenAnswer((_) async => _identity);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Ayesha Khan'), findsOneWidget);
        expect(find.text('WMH-0000000O'), findsOneWidget);
        expect(find.byType(QrImageView), findsOneWidget);
      },
    );

    testWidgets(
      'the rendered QR code payload equals card_token exactly — contains '
      'NO CNIC, name, or other PHI (the AUDIT-04/REC-04 security proof)',
      (tester) async {
        when(() => repo.getMyIdentity()).thenAnswer((_) async => _identity);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // HealthCardQrPayload is a test-visible seam: the screen tags its
        // QrImageView with `HealthCardQrPayload(cardToken).key` so the
        // rendered payload is assertable without a public `data` getter on
        // qr_flutter's QrImageView (upstream keeps `_data` private).
        final qr = tester.widget<QrImageView>(find.byType(QrImageView));
        final payload = (qr.key! as ValueKey<String>).value;
        expect(payload, equals(_identity.cardToken));
        expect(payload, isNot(contains('Ayesha')));
        expect(payload, isNot(contains('Khan')));
        expect(payload, isNot(equals(_identity.appId)));
      },
    );

    testWidgets(
      'shows the empty state hosting the soft prompt before identity is set',
      (tester) async {
        when(() => repo.getMyIdentity()).thenAnswer((_) async => null);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Your health card is almost ready'), findsOneWidget);
        expect(find.text('Finish setting up your record'), findsOneWidget);
        expect(find.byType(QrImageView), findsNothing);
      },
    );

    testWidgets(
      '"Regenerate card" shows a destructive confirm and updates the QR on confirm',
      (tester) async {
        when(() => repo.getMyIdentity()).thenAnswer((_) async => _identity);
        when(() => repo.regenerateCardToken(errorMessage: any(named: 'errorMessage')))
            .thenAnswer((_) async => 'brand-new-token-xyz789');

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Regenerate card'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Regenerate card'));
        await tester.pumpAndSettle();

        // Destructive confirm dialog appears with the locked copy.
        expect(find.text('Regenerate your card?'), findsOneWidget);
        expect(
          find.text(
            'Your current QR code will stop working — reprint or reshare it after.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Regenerate card').last);
        await tester.pumpAndSettle();

        verify(
          () => repo.regenerateCardToken(errorMessage: any(named: 'errorMessage')),
        ).called(1);

        final qr = tester.widget<QrImageView>(find.byType(QrImageView));
        final payload = (qr.key! as ValueKey<String>).value;
        expect(payload, equals('brand-new-token-xyz789'));
      },
    );

    testWidgets(
      'a successful regenerate AFTER a failed one shows the success message, '
      'never the stale prior error (WR-02 regression, 02-REVIEW.md)',
      (tester) async {
        when(() => repo.getMyIdentity()).thenAnswer((_) async => _identity);
        var calls = 0;
        when(() => repo.regenerateCardToken(
            errorMessage: any(named: 'errorMessage'))).thenAnswer((invocation) {
          calls += 1;
          if (calls == 1) {
            // First attempt fails exactly like the real repository does —
            // PatientIdentityException carrying the localized error message.
            throw PatientIdentityException(
              invocation.namedArguments[#errorMessage] as String,
            );
          }
          return Future.value('token-after-recovery-456');
        });

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        // Attempt 1 — fails; the error SnackBar is expected.
        await tester.ensureVisible(find.text('Regenerate card'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Regenerate card'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Regenerate card').last);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Something went wrong regenerating your card. Please try again.',
          ),
          findsOneWidget,
        );

        // Let the error SnackBar's 4s display timer expire so it cannot
        // intercept the next tap on the Regenerate button.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Attempt 2 — succeeds; without clearSaveError the stale error from
        // attempt 1 leaked into the success state and was toasted again.
        await tester.tap(find.text('Regenerate card'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Regenerate card').last);
        await tester.pumpAndSettle();

        expect(
          find.text('New card ready. Your old QR code no longer works.'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Something went wrong regenerating your card. Please try again.',
          ),
          findsNothing,
        );

        // And the QR did swap to the new token.
        final qr = tester.widget<QrImageView>(find.byType(QrImageView));
        expect((qr.key! as ValueKey<String>).value,
            equals('token-after-recovery-456'));
      },
    );

    testWidgets('no photo widget and no print/PDF button are present (DF-41/DF-42)',
        (tester) async {
      when(() => repo.getMyIdentity()).thenAnswer((_) async => _identity);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.print), findsNothing);
      expect(find.textContaining('photo', findRichText: true), findsNothing);
      expect(find.textContaining('Print', findRichText: true), findsNothing);
    });
  });
}
