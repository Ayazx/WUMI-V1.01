import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/auth/domain/app_user.dart';
import 'package:wumi_health/features/auth/providers/auth_state_provider.dart';
import 'package:wumi_health/features/shell/presentation/role_profile_screen.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// DF-134 / M-053 — the SHARED staff profile, at the tap layer.
//
// This screen is the Profile tab for the EIGHT non-patient roles. Every row on
// it is a `context.push`, and the router's cross-role gate (`_redirect` case f)
// bounces any of those roles off a `/patient/*` path back to their own home. So
// a row pointing into `/patient/*` is not a cosmetic mistake here — it is a dead
// tap that silently throws the user out of the screen they were on.
//
// The "Appearance" row did exactly that: it pushed `RouteNames.patientSettings`
// under a comment claiming "every role's Profile reaches it here". No test
// existed on this screen at all, which is why the claim was never contradicted.
//
// The host below deliberately stubs the WRONG destination as well as the right
// ones. Without that, a regression would merely fail to find a route and die
// with a generic error; with it, the test can say precisely "this row went back
// into the patient prefix", which is the actual defect.

class _StubAuthState extends AuthState {
  _StubAuthState(this._initial);
  final AppUser? _initial;
  @override
  Future<AppUser?> build() async => _initial;
}

const _doctor = AppUser(
  id: 'uid-doctor',
  email: 'doctor@wumihealth.dev',
  role: 'doctor',
  status: 'active',
  permVersion: 1,
  requiresMfa: true,
  hasMfaVerified: true,
);

void main() {
  const profilePath = '/doctor/profile';

  Widget host() {
    final router = GoRouter(
      initialLocation: profilePath,
      routes: [
        GoRoute(
          path: profilePath,
          builder: (_, __) =>
              const RoleProfileScreen(roleLabel: 'Doctor', showProviderBadge: true),
        ),
        GoRoute(
          path: RouteNames.clinicianBadge,
          builder: (_, __) => const Scaffold(body: Text('DEST:BADGE')),
        ),
        GoRoute(
          path: RouteNames.accountSecurity,
          builder: (_, __) => const Scaffold(body: Text('DEST:SECURITY')),
        ),
        GoRoute(
          path: RouteNames.accountAppearance,
          builder: (_, __) => const Scaffold(body: Text('DEST:APPEARANCE')),
        ),
        // The WRONG destination, stubbed on purpose (see the header note). In
        // the real app this path is not reachable by a doctor at all — the
        // redirect rewrites it — so reaching it here means the row still aims
        // at the patient prefix.
        GoRoute(
          path: RouteNames.patientSettings,
          builder: (_, __) => const Scaffold(body: Text('DEST:PATIENT-PREFIX')),
        ),
      ],
    );
    return ProviderScope(
      overrides: [authStateProvider.overrideWith(() => _StubAuthState(_doctor))],
      child: MaterialApp.router(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
  }

  testWidgets('DF-134 Appearance opens the picker on an ACCOUNT-shared path',
      (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();

    expect(find.text('DEST:APPEARANCE'), findsOneWidget);
    // The regression this file exists for: a row on the STAFF profile must
    // never aim into the patient-owned prefix.
    expect(find.text('DEST:PATIENT-PREFIX'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Security still opens the account-shared security screen',
      (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Security'));
    await tester.pumpAndSettle();

    expect(find.text('DEST:SECURITY'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My provider badge still opens the clinician badge',
      (tester) async {
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    await tester.tap(find.text('My provider badge'));
    await tester.pumpAndSettle();

    expect(find.text('DEST:BADGE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('every destination this shared staff profile offers is role-neutral', () {
    // M-053 as a standing invariant rather than a one-off: the screen is shared
    // by eight roles, so none of its targets may sit under a prefix that only
    // one role owns. `/clinician/*` is deliberately NOT a role-owned prefix in
    // app_router's map (doctor and nurse share those surfaces), which is why
    // the badge row has always worked.
    const destinations = <String>[
      RouteNames.clinicianBadge,
      RouteNames.accountSecurity,
      RouteNames.accountAppearance,
    ];
    const roleOwnedPrefixes = <String>[
      '/patient',
      '/doctor',
      '/nurse',
      '/lab',
      '/pharmacist',
      '/admin',
      '/super-admin',
    ];
    for (final destination in destinations) {
      for (final prefix in roleOwnedPrefixes) {
        expect(
          destination == prefix || destination.startsWith('$prefix/'),
          isFalse,
          reason: '$destination sits under the role-owned prefix $prefix, so '
              'the cross-role redirect will bounce most of the eight roles '
              'that share this screen',
        );
      }
    }
  });
}
