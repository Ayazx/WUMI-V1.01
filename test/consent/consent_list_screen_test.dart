import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/consent/data/consent_repository.dart';
import 'package:wumi_health/features/consent/domain/consent_grant.dart';
import 'package:wumi_health/features/consent/presentation/consent_list_screen.dart';
import 'package:wumi_health/features/consent/providers/consent_list_provider.dart';
import 'package:wumi_health/features/patient/data/patient_repository.dart';
import 'package:wumi_health/features/patient/domain/patient_identity.dart';
import 'package:wumi_health/features/patient/providers/patient_identity_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 06 Task 3 — proves the consent grant/revoke list (§A3 grouped-by-status
// Locked Composition): status grouping (Pending/Active/Revoked & expired),
// color+icon+text status pills, the grant-flow bottom-sheet steps, the
// one-tap revoke confirm, NO per-single-record grant option (D2-12), and the
// ConsentGrant.fromJson deserialization round-trip contract (L3).
//
// Both repositories are mocked (mocktail) so no live Supabase/network call is
// made — mirrors identity_capture_screen_test.dart's established pattern.

class _MockConsentRepository extends Mock implements ConsentRepository {}

class _MockPatientRepository extends Mock implements PatientRepository {}

const _identity = PatientIdentity(
  id: 'patient-id-123',
  appId: 'WMH-0000000O',
  cardToken: 'token',
  identifiers: [],
  givenName: 'Ayesha',
  familyName: 'Khan',
);

final _activeGrant = ConsentGrant(
  id: 'consent-active-1',
  granteeType: ConsentGranteeType.provider,
  granteeLabel: 'Dr. Bilal Ahmed',
  scope: ConsentScope.whole,
  status: ConsentStatus.active,
  expiresAt: DateTime.now().add(const Duration(days: 30)),
  createdAt: DateTime.now(),
);

final _pendingRequest = ConsentGrant(
  id: 'consent-pending-1',
  granteeType: ConsentGranteeType.provider,
  granteeLabel: 'City Hospital',
  scope: ConsentScope.category,
  category: ConsentCategory.labs,
  status: ConsentStatus.pending,
  isProviderRequest: true,
  createdAt: DateTime.now(),
);

final _revokedGrant = ConsentGrant(
  id: 'consent-revoked-1',
  granteeType: ConsentGranteeType.facility,
  granteeLabel: 'Shifa Labs',
  scope: ConsentScope.category,
  category: ConsentCategory.imaging,
  status: ConsentStatus.revoked,
  createdAt: DateTime.now(),
);

void main() {
  late _MockConsentRepository consentRepo;
  late _MockPatientRepository patientRepo;

  setUpAll(() {
    registerFallbackValue(ConsentGranteeType.provider);
    registerFallbackValue(ConsentScope.whole);
  });

  setUp(() {
    consentRepo = _MockConsentRepository();
    patientRepo = _MockPatientRepository();
    when(() => patientRepo.getMyIdentity()).thenAnswer((_) async => _identity);
  });

  Widget buildTestApp() {
    return ProviderScope(
      overrides: [
        consentRepositoryProvider.overrideWithValue(consentRepo),
        patientRepositoryProvider.overrideWithValue(patientRepo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('en'), Locale('ur')],
        home: const ConsentListScreen(),
      ),
    );
  }

  group('ConsentListScreen — §A3 grouped-by-status (Plan 06 Task 3)', () {
    testWidgets(
      'groups grants into Pending / Active / Revoked & expired sections '
      'with color+icon+text status pills',
      (tester) async {
        // A taller surface so all three sections (below the restored
        // "Grant access" CTA, Plan 02-11) fit the lazily-built ListView.
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        when(() => consentRepo.listMyConsents()).thenAnswer(
          (_) async => [_pendingRequest, _activeGrant, _revokedGrant],
        );

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Pending requests'), findsOneWidget);
        expect(find.text('Active'), findsWidgets); // section header + pill text
        expect(find.text('Revoked & expired'), findsOneWidget);

        expect(find.text('Dr. Bilal Ahmed'), findsOneWidget);
        expect(find.text('City Hospital'), findsOneWidget);
        expect(find.text('Shifa Labs'), findsOneWidget);

        // Status pills are color+icon+text — never color-only.
        expect(find.byIcon(Icons.check_circle), findsOneWidget); // Active
        expect(find.byIcon(Icons.pending), findsOneWidget); // Pending
        expect(find.byIcon(Icons.error), findsOneWidget); // Revoked
      },
    );

    testWidgets('shows the empty state when there are no grants',
        (tester) async {
      when(() => consentRepo.listMyConsents()).thenAnswer((_) async => []);

      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text("You haven't shared your record yet"), findsOneWidget);
    });

    testWidgets(
      'the patient-initiated "Grant access" CTA renders in the POPULATED '
      'list and opens the grant sheet (Plans 02-10/02-11 — the CR-02 gap '
      'closed with a real directory-resolved grantee); the retired free-text '
      'grantee field never renders',
      (tester) async {
        when(() => consentRepo.listMyConsents()).thenAnswer(
          (_) async => [_activeGrant],
        );

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Grant access'), findsOneWidget);

        await tester.tap(find.text('Grant access'));
        await tester.pumpAndSettle();

        expect(find.text('Who are you sharing with?'), findsOneWidget);
        // The CR-02 defect (a free-text grantee captured but never resolved)
        // stays dead: no free-text grantee field exists anywhere in the flow.
        expect(
          find.widgetWithText(TextFormField, 'Provider or facility name'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'the "Grant access" CTA ALSO renders in the EMPTY state and opens the '
      'grant sheet (fix-everywhere, ENGINEERING.md section 2.8)',
      (tester) async {
        when(() => consentRepo.listMyConsents()).thenAnswer((_) async => []);

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Grant access'), findsOneWidget);

        await tester.tap(find.text('Grant access'));
        await tester.pumpAndSettle();

        expect(find.text('Who are you sharing with?'), findsOneWidget);
      },
    );

    testWidgets(
      'one-tap Revoke shows a specific confirm and calls api_revoke_consent',
      (tester) async {
        when(() => consentRepo.listMyConsents()).thenAnswer(
          (_) async => [_activeGrant],
        );
        when(() => consentRepo.revokeConsent(
              consentId: any(named: 'consentId'),
              errorMessage: any(named: 'errorMessage'),
            )).thenAnswer((_) async {});

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Revoke'));
        await tester.pumpAndSettle();

        expect(find.text('Revoke access for Dr. Bilal Ahmed?'), findsOneWidget);
        expect(find.text("They'll lose access immediately."), findsOneWidget);

        await tester.tap(find.text('Revoke').last);
        await tester.pumpAndSettle();

        verify(() => consentRepo.revokeConsent(
              consentId: 'consent-active-1',
              errorMessage: any(named: 'errorMessage'),
            )).called(1);
      },
    );

    testWidgets(
      'a provider access-request row shows Approve/Deny and the audit '
      'footer line is present (no history list — P7 is Phase 3)',
      (tester) async {
        when(() => consentRepo.listMyConsents()).thenAnswer(
          (_) async => [_pendingRequest],
        );

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Approve'), findsOneWidget);
        expect(find.text('Deny'), findsOneWidget);
        expect(
          find.text('Every change here is recorded in your access history.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Approve calls api_approve_consent_request with the REQUEST\'S OWN '
      'consent id (CR-03, 02-REVIEW.md) — flips the SAME pending row in '
      'place rather than re-deriving target/scope/category client-side',
      (tester) async {
        when(() => consentRepo.listMyConsents()).thenAnswer(
          (_) async => [_pendingRequest],
        );
        when(() => consentRepo.approveRequest(
              consentId: any(named: 'consentId'),
              errorMessage: any(named: 'errorMessage'),
            )).thenAnswer((_) async {});

        await tester.pumpWidget(buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Approve'));
        await tester.pumpAndSettle();

        verify(() => consentRepo.approveRequest(
              consentId: 'consent-pending-1',
              errorMessage: any(named: 'errorMessage'),
            )).called(1);
      },
    );

    test(
      'ConsentGrant.fromJson round-trips a known api_list_my_consents seed '
      'shape (L3 contract test — a server field addition surfaces as a '
      'targeted failure, not a silent null)',
      () {
        final json = {
          'id': 'consent-abc-123',
          'grantee_type': 'facility',
          'grantee_label': 'Shifa International Hospital',
          'scope': 'category',
          'category': 'labs',
          'status': 'active',
          'expires_at': '2027-01-15T00:00:00.000Z',
          'is_provider_request': false,
          'created_at': '2026-06-01T00:00:00.000Z',
        };

        final grant = ConsentGrant.fromJson(json);

        expect(grant.id, 'consent-abc-123');
        expect(grant.granteeType, ConsentGranteeType.facility);
        expect(grant.granteeLabel, 'Shifa International Hospital');
        expect(grant.scope, ConsentScope.category);
        expect(grant.category, ConsentCategory.labs);
        expect(grant.status, ConsentStatus.active);
        expect(grant.expiresAt, DateTime.parse('2027-01-15T00:00:00.000Z'));
        expect(grant.isProviderRequest, false);
        expect(grant.createdAt, DateTime.parse('2026-06-01T00:00:00.000Z'));
      },
    );

    test(
      'ConsentGrant.fromJson throws on an unrecognized NON-NULL grantee_type/'
      'scope wire value instead of silently defaulting (WR-07 regression, '
      '02-REVIEW.md — a facility grant mis-classified as provider would mask '
      'real contract drift)',
      () {
        Map<String, dynamic> baseJson() => {
              'id': 'consent-abc-123',
              'grantee_type': 'provider',
              'scope': 'whole',
              'status': 'active',
            };

        // Unrecognized non-null values in the CLOSED vocabularies fail loudly.
        expect(
          () => ConsentGrant.fromJson(
            baseJson()..['grantee_type'] = 'faclity', // typo'd wire value
          ),
          throwsStateError,
        );
        expect(
          () => ConsentGrant.fromJson(baseJson()..['scope'] = 'partial'),
          throwsStateError,
        );

        // Legitimately ABSENT values still default tolerantly.
        final absent = ConsentGrant.fromJson(
          baseJson()
            ..remove('grantee_type')
            ..remove('scope'),
        );
        expect(absent.granteeType, ConsentGranteeType.provider);
        expect(absent.scope, ConsentScope.whole);

        // The deliberate status FOLD is unchanged: unknown status buckets to
        // revoked (fail-safe), and an unknown category renders without a chip
        // (forward-compatible), never a crash.
        final folded = ConsentGrant.fromJson(
          baseJson()
            ..['status'] = 'some-future-status'
            ..['category'] = 'vitals',
        );
        expect(folded.status, ConsentStatus.revoked);
        expect(folded.category, isNull);
      },
    );
  });
}
