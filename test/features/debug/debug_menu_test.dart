import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/debug/debug_menu_screen.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// ignore_for_file: directives_ordering

// NOTE: kDebugMode is always true in `flutter test` runs (tests run in debug
// mode). No special mocking needed for the debug guard — DebugMenuScreen is
// always reachable during test execution, which is the correct behaviour.

/// Pumps [DebugMenuScreen] with the minimum required context:
/// - [ProviderScope] for Riverpod
/// - [MaterialApp.router] with AppTheme.light + AppLocalizations delegates
///   (required because DebugMenuScreen calls context.wumiColors and l10n.*)
/// - A [GoRouter] that includes the /debug route
Widget _buildTestApp() {
  final router = GoRouter(
    initialLocation: RouteNames.debugMenu,
    routes: [
      GoRoute(
        path: RouteNames.debugMenu,
        builder: (_, __) => const DebugMenuScreen(),
      ),
      // Stub routes for the role-shell destinations + patient sub-screens —
      // needed so context.go() does not throw a NotFoundException. Plan 01-07
      // repointed the debug jump entries from the bare /patient … skeleton
      // routes to the /<role>/home shell routes + the patient sub-screens.
      GoRoute(
        path: RouteNames.patientHome,
        builder: (_, __) => const Scaffold(body: Text('patient-home')),
      ),
      GoRoute(
        path: RouteNames.doctorHome,
        builder: (_, __) => const Scaffold(body: Text('doctor-home')),
      ),
      GoRoute(
        path: RouteNames.nurseHome,
        builder: (_, __) => const Scaffold(body: Text('nurse-home')),
      ),
      GoRoute(
        path: RouteNames.labHome,
        builder: (_, __) => const Scaffold(body: Text('lab-home')),
      ),
      GoRoute(
        path: RouteNames.pharmacistHome,
        builder: (_, __) => const Scaffold(body: Text('pharmacist-home')),
      ),
      GoRoute(
        path: RouteNames.adminHome,
        builder: (_, __) => const Scaffold(body: Text('admin-home')),
      ),
      GoRoute(
        path: RouteNames.superAdminHome,
        builder: (_, __) => const Scaffold(body: Text('super-admin-home')),
      ),
      GoRoute(
        path: RouteNames.healthCard,
        builder: (_, __) => const Scaffold(body: Text('health-card')),
      ),
      GoRoute(
        path: RouteNames.patientRecords,
        builder: (_, __) => const Scaffold(body: Text('patient-records')),
      ),
      GoRoute(
        path: RouteNames.patientProfile,
        builder: (_, __) => const Scaffold(body: Text('patient-profile')),
      ),
    ],
  );

  return ProviderScope(
    child: MaterialApp.router(
      theme: AppTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('en'), Locale('ur')],
      routerConfig: router,
    ),
  );
}

void main() {
  group('DebugMenuScreen — widget tests (FND-06)', () {
    testWidgets(
        'DebugMenuScreen renders without throwing in a debug build',
        (tester) async {
      await tester.pumpWidget(_buildTestApp());
      // pumpAndSettle allows all animations + async futures to complete.
      await tester.pumpAndSettle();
      // If rendering threw, the test would fail above. Check that at least
      // one widget is visible.
      expect(find.byType(Scaffold), findsWidgets);
    });

    testWidgets(
        'DebugMenuScreen contains a ListTile for each of the 7 roles',
        (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // The DebugMenuScreen renders one ListTile per role in the roles list.
      // 7 roles: patient, doctor, nurse, lab, pharmacist, admin, super admin.
      expect(find.byType(ListTile), findsAtLeastNWidgets(7),
          reason: 'DebugMenuScreen must render at least 7 role ListTiles');
    });

    testWidgets(
        'DebugMenuScreen contains a jump entry for every role home',
        (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Plan 01-07: the role jump entries now use the "<Role> Home" labels and
      // target the /<role>/home shells. Verified English values from
      // app_localizations_en.dart (debugScreen*Home).
      for (final roleHomeLabel in [
        'Patient Home',
        'Doctor Home',
        'Nurse Home',
        'Lab Home',
        'Pharmacist Home',
        'Admin Home',
        'Super Admin Home',
      ]) {
        expect(
          find.text(roleHomeLabel),
          findsAtLeastNWidgets(1),
          reason:
              'DebugMenuScreen must contain a jump entry for: $roleHomeLabel',
        );
      }

      // The patient sub-screen placeholders are also present (Plan 01-07). They
      // sit lower in the lazy ListView, so scroll each into view before
      // asserting (off-screen list items aren't built).
      for (final extra in const [
        'Health Card (Placeholder)',
        // The Records tab is the REAL medical timeline as of Plan 03-03
        // (replaces the Phase-1 placeholder label).
        'Patient · Records timeline',
        // Plan 03-08: the patient Profile tab is now the REAL hub (was the
        // "Patient · Profile (Placeholder)" label before this plan).
        'Patient · Profile hub',
      ]) {
        await tester.scrollUntilVisible(
          find.text(extra),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text(extra), findsOneWidget,
            reason: 'DebugMenuScreen must contain the jump entry: $extra');
      }
    });

    testWidgets(
        "Tapping the 'Doctor Home' entry navigates to the doctor home shell",
        (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Tap the 'Doctor Home' jump tile.
      await tester.tap(find.text('Doctor Home'));
      await tester.pumpAndSettle();

      // After navigation the doctor home stub should be visible.
      expect(find.text('doctor-home'), findsOneWidget,
          reason:
              "Tapping 'Doctor Home' must navigate to ${RouteNames.doctorHome}");
    });

    testWidgets(
        'DebugMenuScreen includes the Seed Accounts section',
        (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // The seed-accounts section header resolves from the ARB ('Seed Accounts').
      // It now lives below the role-jump + auth/admin-screen sections in a lazy
      // ListView, so scroll it into view before asserting (Plan 01-06 added the
      // auth/admin jump list above it).
      await tester.scrollUntilVisible(
        find.text('Seed Accounts'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Seed Accounts'), findsOneWidget,
          reason:
              'DebugMenuScreen must display the "Seed Accounts" section '
              '(ENGINEERING.md §9 / D-18)');
    });
  });
}
