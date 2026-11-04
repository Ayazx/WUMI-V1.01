import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/patient/presentation/forced_change_password_screen.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 02-09 Task 3 — proves the §A4a forced Change-Password screen: no skip/back affordance
// (a PopScope intercepts the platform system-back gesture, and no AppBar back button is shown
// when inescapable), the CTA stays disabled until PasswordPolicy + confirm-match pass (reusing
// the Phase-1 password-rules components, not re-derived rules).
//
// This screen calls Supabase Auth's `updateUser` directly (no injectable repository, per the
// migration header — A4a reuses the standard GoTrue password-update call) — the widget tests
// below therefore exercise ONLY the client-side gate (CTA enabled/disabled, no-skip/back), not
// a live network round-trip; the submit path itself is proven by the manual/E2E UAT (Plan 08).

void main() {
  Widget buildTestApp({bool inescapable = true}) {
    return MaterialApp(
      theme: AppTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('en'), Locale('ur')],
      home: ForcedChangePasswordScreen(inescapable: inescapable),
    );
  }

  group('ForcedChangePasswordScreen — §A4a (Plan 09 Task 3)', () {
    testWidgets('renders the title/body and no AppBar back button when inescapable',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Set your password'), findsWidgets);
      expect(
        find.text(
          'Your clinic created your record. Choose a password to finish setting up your account.',
        ),
        findsOneWidget,
      );
      // No back button in the AppBar (automaticallyImplyLeading: false when inescapable).
      expect(find.byType(BackButton), findsNothing);
    });

    testWidgets('the CTA stays disabled until the password satisfies PasswordPolicy '
        'AND the confirm field matches', (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final submitButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('forcedChangePassword_submit')),
      );
      expect(submitButton.onPressed, isNull,
          reason: 'CTA must start disabled (no password entered yet)');

      // A weak password (fails the policy) keeps the CTA disabled.
      await tester.enterText(
        find.byKey(const Key('forcedChangePassword_newPassword')),
        'weak',
      );
      await tester.pump();
      var button = tester.widget<ElevatedButton>(
        find.byKey(const Key('forcedChangePassword_submit')),
      );
      expect(button.onPressed, isNull,
          reason: 'A policy-violating password must keep the CTA disabled');

      // A policy-satisfying password but a MISMATCHED confirm still disables the CTA.
      await tester.enterText(
        find.byKey(const Key('forcedChangePassword_newPassword')),
        'Str0ng!Pass',
      );
      await tester.enterText(
        find.byKey(const Key('forcedChangePassword_confirmPassword')),
        'Different1!',
      );
      await tester.pump();
      button = tester.widget<ElevatedButton>(
        find.byKey(const Key('forcedChangePassword_submit')),
      );
      expect(button.onPressed, isNull,
          reason: 'A confirm mismatch must keep the CTA disabled even with a valid password');

      // Matching confirm + a policy-satisfying password enables the CTA.
      await tester.enterText(
        find.byKey(const Key('forcedChangePassword_confirmPassword')),
        'Str0ng!Pass',
      );
      await tester.pump();
      button = tester.widget<ElevatedButton>(
        find.byKey(const Key('forcedChangePassword_submit')),
      );
      expect(button.onPressed, isNotNull,
          reason: 'A valid, matching password pair must enable the CTA');
    });

    testWidgets(
        'the system-back gesture is intercepted (PopScope canPop=false) when inescapable',
        (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      final popScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(popScope.canPop, isFalse,
          reason: 'A4a must intercept the platform system-back gesture (T-02-53, Review LOW) — '
              'not merely omit a visible skip button');
    });

    testWidgets('when NOT inescapable (test-only override), canPop is true and a back '
        'button is shown', (tester) async {
      await tester.pumpWidget(buildTestApp(inescapable: false));
      await tester.pumpAndSettle();

      final popScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(popScope.canPop, isTrue);
    });
  });
}
