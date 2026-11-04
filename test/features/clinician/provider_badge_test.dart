import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/routing/route_names.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/clinician/badge/data/provider_badge_repository.dart';
import 'package:wumi_health/features/clinician/badge/domain/provider_badge.dart';
import 'package:wumi_health/features/clinician/badge/providers/provider_badge_provider.dart';
import 'package:wumi_health/features/consent/data/consent_repository.dart';
import 'package:wumi_health/features/consent/domain/consent_grant.dart';
import 'package:wumi_health/features/consent/presentation/scan_provider_badge_screen.dart';
import 'package:wumi_health/features/consent/providers/consent_list_provider.dart';
import 'package:wumi_health/features/patient/data/patient_repository.dart';
import 'package:wumi_health/features/patient/domain/patient_identity.dart';
import 'package:wumi_health/features/patient/providers/patient_identity_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 04-10 Task 2 (TDD, DF-45 / D4-06) — proves the provider-badge slice:
//   • ProviderBadge.fromJson parses the opaque badge token + the minimal identity
//     (label/role/facility) — never PHI.
//   • ProviderBadgeGrantee.fromJson parses the patient-side resolve (found +
//     grantee_user_id + identity), and a found=false miss.
//   • ProviderBadgeNotifier: build() loads the badge; regenerate() swaps in the
//     rotated token; a rate-limited rotation surfaces the distinct message.
//   • ProviderBadgeScanNotifier: resolve() routes found → found (with the grantee
//     the STANDARD api_grant_consent consumes), miss → notFound, failure → error.
// The repository is mocked (mocktail) — no live Supabase.

class _MockBadgeRepo extends Mock implements ProviderBadgeRepository {}

class _MockConsentRepo extends Mock implements ConsentRepository {}

class _MockPatientRepo extends Mock implements PatientRepository {}

void main() {
  group('ProviderBadge.fromJson — opaque token + minimal identity', () {
    test('parses the badge token + name/role/facility', () {
      final b = ProviderBadge.fromJson(const {
        'badge_token': 'OPAQUE-TOKEN-abc',
        'label': 'Dr Bartholomew Badge',
        'role': 'doctor',
        'facility_name': 'Badgewick Family Clinic',
      });
      expect(b.badgeToken, 'OPAQUE-TOKEN-abc');
      expect(b.label, 'Dr Bartholomew Badge');
      expect(b.role, 'doctor');
      expect(b.facilityName, 'Badgewick Family Clinic');
    });

    test('defensive on missing identity fields (token still parses)', () {
      final b = ProviderBadge.fromJson(const {'badge_token': 't'});
      expect(b.badgeToken, 't');
      expect(b.label, isNull);
      expect(b.facilityName, isNull);
    });
  });

  group('ProviderBadgeGrantee.fromJson — patient-side resolve', () {
    test('a found resolve carries the grantee id + identity', () {
      final g = ProviderBadgeGrantee.fromJson(const {
        'found': true,
        'grantee_user_id': 'u-provider-1',
        'label': 'Dr Bartholomew Badge',
        'role': 'doctor',
        'facility_name': 'Badgewick Family Clinic',
      });
      expect(g.found, isTrue);
      expect(g.granteeUserId, 'u-provider-1');
      expect(g.label, 'Dr Bartholomew Badge');
      expect(g.role, 'doctor');
    });

    test('a miss is found=false with no grantee', () {
      final g = ProviderBadgeGrantee.fromJson(const {'found': false});
      expect(g.found, isFalse);
      expect(g.granteeUserId, isNull);
    });
  });

  group('ProviderBadgeNotifier — issue + rotate (provider side)', () {
    late _MockBadgeRepo repo;

    setUp(() => repo = _MockBadgeRepo());

    ProviderContainer makeContainer() {
      final c = ProviderContainer(overrides: [
        providerBadgeRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('build() loads the badge from api_get_my_provider_badge', () async {
      when(() => repo.getMyBadge()).thenAnswer((_) async => const ProviderBadge(
            badgeToken: 't1',
            label: 'Dr Badge',
            role: 'doctor',
          ));
      final c = makeContainer();
      final state = await c.read(providerBadgeProvider.future);
      expect(state.badge?.badgeToken, 't1');
      expect(state.badge?.role, 'doctor');
    });

    test('regenerate() swaps in the rotated token', () async {
      when(() => repo.getMyBadge()).thenAnswer((_) async => const ProviderBadge(
            badgeToken: 't1',
            label: 'Dr Badge',
          ));
      when(() => repo.regenerateBadge(
            errorMessage: any(named: 'errorMessage'),
            rateLimitedMessage: any(named: 'rateLimitedMessage'),
          )).thenAnswer((_) async => 't2-rotated');
      final c = makeContainer();
      await c.read(providerBadgeProvider.future);
      await c.read(providerBadgeProvider.notifier).regenerate(
            errorMessage: 'err',
            rateLimitedMessage: 'slow down',
          );
      final s = c.read(providerBadgeProvider).value!;
      expect(s.badge?.badgeToken, 't2-rotated');
      expect(s.actionError, isNull);
    });

    test('a rate-limited rotation surfaces the distinct message, keeps the old token',
        () async {
      when(() => repo.getMyBadge()).thenAnswer((_) async => const ProviderBadge(
            badgeToken: 't1',
          ));
      when(() => repo.regenerateBadge(
            errorMessage: any(named: 'errorMessage'),
            rateLimitedMessage: any(named: 'rateLimitedMessage'),
          )).thenThrow(const ProviderBadgeException('slow down', isRateLimited: true));
      final c = makeContainer();
      await c.read(providerBadgeProvider.future);
      await c.read(providerBadgeProvider.notifier).regenerate(
            errorMessage: 'err',
            rateLimitedMessage: 'slow down',
          );
      final s = c.read(providerBadgeProvider).value!;
      expect(s.actionError, 'slow down');
      expect(s.badge?.badgeToken, 't1'); // unchanged
    });
  });

  group('ProviderBadgeScanNotifier — resolve (patient side)', () {
    late _MockBadgeRepo repo;

    setUp(() => repo = _MockBadgeRepo());

    ProviderContainer makeContainer() {
      final c = ProviderContainer(overrides: [
        providerBadgeRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('a found resolve → found with the grantee the grant consumes', () async {
      when(() => repo.resolveBadge(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => const ProviderBadgeGrantee(
                found: true,
                granteeUserId: 'u-provider-1',
                label: 'Dr Badge',
                role: 'doctor',
              ));
      final c = makeContainer();
      await c
          .read(providerBadgeScanProvider.notifier)
          .resolve('OPAQUE', errorMessage: 'err');
      final s = c.read(providerBadgeScanProvider);
      expect(s.status, ScanBadgeStatus.found);
      expect(s.grantee?.granteeUserId, 'u-provider-1');
    });

    test('a miss → notFound', () async {
      when(() => repo.resolveBadge(any(), errorMessage: any(named: 'errorMessage')))
          .thenAnswer((_) async => const ProviderBadgeGrantee(found: false));
      final c = makeContainer();
      await c
          .read(providerBadgeScanProvider.notifier)
          .resolve('nope', errorMessage: 'err');
      expect(c.read(providerBadgeScanProvider).status, ScanBadgeStatus.notFound);
    });

    test('a failure → error with the message', () async {
      when(() => repo.resolveBadge(any(), errorMessage: any(named: 'errorMessage')))
          .thenThrow(const ProviderBadgeException('boom'));
      final c = makeContainer();
      await c
          .read(providerBadgeScanProvider.notifier)
          .resolve('x', errorMessage: 'boom');
      final s = c.read(providerBadgeScanProvider);
      expect(s.status, ScanBadgeStatus.error);
      expect(s.errorMessage, 'boom');
    });
  });

  group('ScanProviderBadgeScreen — leaving after a granted badge scan', () {
    testWidgets(
      'F5 — the grant with NOTHING to pop GOES to the consent list instead of '
      'throwing GoError("There is nothing to pop")',
      (tester) async {
        final badgeRepo = _MockBadgeRepo();
        final consentRepo = _MockConsentRepo();
        final patientRepo = _MockPatientRepo();

        when(() => badgeRepo.resolveBadge(any(),
                errorMessage: any(named: 'errorMessage')))
            .thenAnswer((_) async => const ProviderBadgeGrantee(
                  found: true,
                  granteeUserId: 'u-provider-1',
                  label: 'Dr Badge',
                  role: 'doctor',
                ));
        when(() => patientRepo.getMyIdentity()).thenAnswer(
          (_) async => const PatientIdentity(
            id: 'pat-1',
            appId: 'WMH-00000001',
            cardToken: 'tok',
            identifiers: [],
          ),
        );
        when(() => consentRepo.listMyConsents()).thenAnswer((_) async => const []);
        when(() => consentRepo.grantConsent(
              patientId: any(named: 'patientId'),
              granteeType: ConsentGranteeType.provider,
              granteeUserId: any(named: 'granteeUserId'),
              granteeFacilityId: any(named: 'granteeFacilityId'),
              scope: ConsentScope.whole,
              category: any(named: 'category'),
              expiresAt: any(named: 'expiresAt'),
              errorMessage: any(named: 'errorMessage'),
            )).thenAnswer((_) async => 'consent-1');

        // The DEBUG-JUMP stack: `/patient/scan-provider-badge` is a TOP-LEVEL
        // route the debug menu enters with `context.go`, so exactly ONE page is
        // on the stack and there is nothing to pop. `debugToken` is the screen's
        // OWN kDebugMode affordance (FND-06) for exercising scan→confirm→grant
        // without a live camera — the same door the debug menu uses.
        final router = GoRouter(
          initialLocation: RouteNames.patientScanProviderBadge,
          routes: [
            GoRoute(
              path: RouteNames.consentList,
              builder: (_, _) => const Scaffold(body: Text('CONSENT LIST')),
            ),
            GoRoute(
              path: RouteNames.patientScanProviderBadge,
              builder: (_, _) =>
                  const ScanProviderBadgeScreen(debugToken: 'OPAQUE'),
            ),
          ],
        );

        await tester.pumpWidget(ProviderScope(
          overrides: [
            providerBadgeRepositoryProvider.overrideWithValue(badgeRepo),
            consentRepositoryProvider.overrideWithValue(consentRepo),
            patientRepositoryProvider.overrideWithValue(patientRepo),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('en'), Locale('ur')],
            routerConfig: router,
          ),
        ));
        await tester.pumpAndSettle();

        // The resolved badge raises the "Share your record with Dr Badge?"
        // confirm; approving it runs the standard consent grant.
        expect(find.text('Share'), findsOneWidget);

        // Resolve the consent list BEFORE approving, as the app has it: the
        // patient reaches this screen from that list. `grant()` opens with
        // `if (state.value == null) return;`, so against a never-loaded notifier
        // it no-ops and this row would prove nothing about the navigation.
        final container =
            ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
        await container.read(consentListProvider.future);

        await tester.tap(find.text('Share'));
        await tester.pumpAndSettle();

        verify(() => consentRepo.grantConsent(
              patientId: 'pat-1',
              granteeType: ConsentGranteeType.provider,
              granteeUserId: 'u-provider-1',
              granteeFacilityId: any(named: 'granteeFacilityId'),
              scope: ConsentScope.whole,
              category: any(named: 'category'),
              expiresAt: any(named: 'expiresAt'),
              errorMessage: any(named: 'errorMessage'),
            )).called(1);
        // Pre-fix this ran a bare `context.pop()` on an empty back stack, which
        // go_router 17.3.0 throws on. Landing on the consent list — where this
        // screen's own entry point lives and where the new grant now appears —
        // is what proves the guard.
        expect(tester.takeException(), isNull);
        expect(find.text('CONSENT LIST'), findsOneWidget);
      },
    );
  });
}
