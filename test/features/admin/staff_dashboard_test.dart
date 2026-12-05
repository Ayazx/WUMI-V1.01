import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/auth/active_facility_provider.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/admin/data/admin_governance_repository.dart';
import 'package:wumi_health/features/admin/presentation/admin_home_screen.dart';
import 'package:wumi_health/features/admin/presentation/widgets/admin_governance_panels.dart';
import 'package:wumi_health/features/admin/providers/admin_authz_provider.dart';
import 'package:wumi_health/features/analytics/analytics_models.dart';
import 'package:wumi_health/features/analytics/analytics_providers.dart';
import 'package:wumi_health/features/super_admin/presentation/platform_audit_screen.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

class _FakeGovernance extends Mock implements AdminGovernanceRepository {}

const _event = BreakGlassEventItem(
  grantId: 'grant-1',
  patientAppId: 'SAMPLE-01',
  actorName: 'Sample clinician',
  reasonCode: 'emergency_treatment',
  reason: 'Synthetic triage review',
);

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.light,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'admin actions follow the live grant and navigate to the correct branch',
    (tester) async {
      for (final allowed in [false, true]) {
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => const Scaffold(body: AdminHomeScreen()),
            ),
            GoRoute(
              path: RouteNames.adminUsers,
              builder: (_, __) => const Text('User directory'),
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey(allowed),
            overrides: [
              myFacilitiesProvider.overrideWith((ref) async => []),
              adminHasStaffManageProvider.overrideWith((ref) => allowed),
            ],
            child: MaterialApp.router(
              theme: AppTheme.light,
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Manage users'),
          allowed ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Roles & permissions'),
          allowed ? findsOneWidget : findsNothing,
        );
        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('0'), findsNothing);
        if (allowed) {
          await tester.tap(find.text('Manage users'));
          await tester.pumpAndSettle();
          expect(find.text('User directory'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
        router.dispose();
      }
    },
  );

  testWidgets(
    'network audit separates missing figures from zero and scopes event reads to the chosen facility',
    (tester) async {
      final calls = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myFacilitiesProvider.overrideWith(
              (_) async => [
                const MyFacility(
                  organizationId: 'A',
                  name: 'Sample clinic A',
                  role: 'clinic_admin',
                ),
                const MyFacility(
                  organizationId: 'B',
                  name: 'Sample clinic B',
                  role: 'clinic_admin',
                ),
              ],
            ),
            platformAnalyticsProvider(30).overrideWith(
              (_) async =>
                  PlatformAnalyticsData.fromJson({'open_incidents': 0}),
            ),
            adminBreakGlassEventsProvider.overrideWith((_, id) async {
              calls.add(id);
              return BreakGlassEventsPage(
                facilityId: id,
                total: 0,
                pendingReview: 0,
                events: [],
              );
            }),
          ],
          child: _host(const PlatformAuditScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(calls, isEmpty);
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sample clinic B').last);
      await tester.pumpAndSettle();
      expect(calls, ['B']);
      expect(
        find.text('No emergency access events in the last 30 days.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'review requires an explicit outcome and note and preserves both after a failed write',
    (tester) async {
      final repo = _FakeGovernance();
      var attempts = 0;
      when(
        () => repo.reviewBreakGlass(
          grantId: 'grant-1',
          facilityId: 'A',
          outcome: BreakGlassReviewOutcome.justified,
          note: 'Synthetic note for the audit',
        ),
      ).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) throw const AdminGovernanceException('Offline');
        return {};
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminGovernanceRepositoryProvider.overrideWithValue(repo),
            adminBreakGlassEventsProvider('A').overrideWith(
              (_) async => const BreakGlassEventsPage(
                facilityId: 'A',
                total: 1,
                pendingReview: 1,
                events: [_event],
              ),
            ),
          ],
          child: _host(const BreakGlassAuditPanel(facilityId: 'A')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      FilledButton submit() =>
          tester.widget(find.widgetWithText(FilledButton, 'Submit review'));
      expect(submit().onPressed, isNull);
      await tester.enterText(
        find.byType(TextField),
        'Synthetic note for the audit',
      );
      await tester.pump();
      expect(submit().onPressed, isNull);
      await tester.tap(find.byType(DropdownButton<BreakGlassReviewOutcome>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(BreakGlassReviewOutcome.justified.label).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit review'));
      await tester.pumpAndSettle();
      expect(
        find.text('Review could not be saved. Your note is still here.'),
        findsOneWidget,
      );
      expect(find.text('Synthetic note for the audit'), findsOneWidget);
      await tester.tap(find.text('Submit review'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('Review recorded.'), findsOneWidget);
    },
  );
}
