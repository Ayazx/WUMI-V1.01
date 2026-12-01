import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wumi_health/core/outbox/base_version.dart';
import 'package:wumi_health/core/outbox/outbox_database.dart';
import 'package:wumi_health/core/outbox/outbox_entries.dart';
import 'package:wumi_health/core/outbox/outbox_provider.dart';
import 'package:wumi_health/core/theme/app_theme.dart';
import 'package:wumi_health/features/consent/data/consent_repository.dart';
import 'package:wumi_health/features/consent/domain/consent_grant.dart';
import 'package:wumi_health/features/consent/domain/grantee_search_result.dart';
import 'package:wumi_health/features/consent/presentation/consent_list_screen.dart';
import 'package:wumi_health/features/consent/providers/consent_list_provider.dart';
import 'package:wumi_health/features/patient/data/patient_repository.dart';
import 'package:wumi_health/features/patient/domain/patient_identity.dart';
import 'package:wumi_health/features/patient/providers/patient_identity_provider.dart';
import 'package:wumi_health/l10n/app_localizations.dart';

// Plan 02-11 Task 1 — proves the patient-initiated GrantAccessSheet (the
// founder-approved Variant A "Directory search" target step, 02-UI-SPEC.md
// Locked Compositions amendment 2026-07-03) wired to REAL grantee ids:
//
//   - selection-gated Continue (typed text alone NEVER enables it — free text
//     is never submittable, T-02-65),
//   - the <3-chars client gate on provider searches,
//   - segment switch clears the selection (locked Variant A),
//   - single-select scope via RadioGroup (zero Checkbox widgets, IN-04),
//   - optional expiry threading (skip -> null, pick -> that DateTime),
//   - confirm calls ConsentListNotifier.grant with the RESOLVED selection's
//     id in the correct parameter (granteeUserId for a provider,
//     granteeFacilityId for a facility),
//   - the D2-25 offline path enqueues OutboxEligibleOp.consentGrant with the
//     REAL p_grantee_user_id in its payload.
//
// Repositories are mocked (mocktail) so no live Supabase/network call is made
// — the SAME conventions as consent_list_screen_test.dart.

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

const _doctorResult = GranteeSearchResult(
  type: ConsentGranteeType.provider,
  id: 'doctor-uuid-real-1',
  label: 'Dr. Bilal Ahmed',
  sublabel: 'doctor',
);

const _facilityResult = GranteeSearchResult(
  type: ConsentGranteeType.facility,
  id: 'facility-uuid-real-1',
  label: 'Shifa International Hospital',
  sublabel: 'hospital',
);

final _grantedRow = ConsentGrant(
  id: 'new-consent-1',
  granteeType: ConsentGranteeType.provider,
  granteeLabel: 'Dr. Bilal Ahmed',
  scope: ConsentScope.whole,
  status: ConsentStatus.active,
  createdAt: DateTime.now(),
);

void main() {
  late _MockConsentRepository consentRepo;
  late _MockPatientRepository patientRepo;

  setUpAll(() {
    registerFallbackValue(ConsentGranteeType.provider);
    registerFallbackValue(ConsentScope.whole);
    registerFallbackValue(ConsentCategory.labs);
  });

  setUp(() {
    consentRepo = _MockConsentRepository();
    patientRepo = _MockPatientRepository();
    when(() => patientRepo.getMyIdentity()).thenAnswer((_) async => _identity);
    when(() => consentRepo.listMyConsents()).thenAnswer((_) async => []);
    when(() => consentRepo.grantConsent(
          patientId: any(named: 'patientId'),
          granteeType: any(named: 'granteeType'),
          granteeUserId: any(named: 'granteeUserId'),
          granteeFacilityId: any(named: 'granteeFacilityId'),
          scope: any(named: 'scope'),
          category: any(named: 'category'),
          expiresAt: any(named: 'expiresAt'),
          errorMessage: any(named: 'errorMessage'),
        )).thenAnswer((_) async => 'new-consent-1');
  });

  void stubSearch(List<GranteeSearchResult> results) {
    when(() => consentRepo.searchGrantees(
          query: any(named: 'query'),
          type: any(named: 'type'),
          errorMessage: any(named: 'errorMessage'),
          rateLimitedMessage: any(named: 'rateLimitedMessage'),
        )).thenAnswer((_) async => results);
  }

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

  /// Opens the sheet via the real "Grant access" CTA (empty state by default,
  /// since [setUp] stubs an empty consent list).
  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grant access').first);
    await tester.pumpAndSettle();
    expect(find.text('Who are you sharing with?'), findsOneWidget);
  }

  /// Types [query], lets the ~350 ms debounce fire, and settles.
  Future<void> typeQuery(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField).last, query);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  FilledButton continueButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.ancestor(
        of: find.text('Continue'),
        matching: find.byType(FilledButton),
      ));

  Future<void> tapContinue(WidgetTester tester) async {
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
  }

  group('GrantAccessSheet — target step (locked Variant A)', () {
    testWidgets(
      'Continue is DISABLED until a concrete result row is selected — typed '
      'text alone never enables it (no free-text submission path, T-02-65)',
      (tester) async {
        stubSearch([_doctorResult]);
        await openSheet(tester);

        // Nothing entered yet -> disabled.
        expect(continueButton(tester).onPressed, isNull);

        await typeQuery(tester, 'Bil');

        // Results rendered: label + LOCALIZED role sublabel.
        expect(find.text('Dr. Bilal Ahmed'), findsOneWidget);
        expect(find.text('Doctor'), findsOneWidget);

        // Typed text + rendered results alone still do NOT enable Continue.
        expect(continueButton(tester).onPressed, isNull);

        await tester.tap(find.text('Dr. Bilal Ahmed'));
        await tester.pumpAndSettle();

        expect(continueButton(tester).onPressed, isNotNull);
      },
    );

    testWidgets(
      'a provider query under 3 characters never fires the search '
      '(client gate mirrors the server query_too_short rule)',
      (tester) async {
        stubSearch([_doctorResult]);
        await openSheet(tester);

        expect(
          find.text('Type at least 3 letters of their name.'),
          findsOneWidget,
        );

        await typeQuery(tester, 'Bi');

        verifyNever(() => consentRepo.searchGrantees(
              query: any(named: 'query'),
              type: any(named: 'type'),
              errorMessage: any(named: 'errorMessage'),
              rateLimitedMessage: any(named: 'rateLimitedMessage'),
            ));
      },
    );

    testWidgets(
      'switching segments clears the selection and re-targets the same field '
      '(locked Variant A)',
      (tester) async {
        stubSearch([_doctorResult]);
        await openSheet(tester);

        await typeQuery(tester, 'Bil');
        await tester.tap(find.text('Dr. Bilal Ahmed'));
        await tester.pumpAndSettle();
        expect(continueButton(tester).onPressed, isNotNull);

        // Switch to Facility: selection cleared, the SAME query re-fires
        // under the facility type.
        stubSearch([_facilityResult]);
        await tester.tap(find.text('Facility'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        expect(continueButton(tester).onPressed, isNull);
        verify(() => consentRepo.searchGrantees(
              query: 'Bil',
              type: ConsentGranteeType.facility,
              errorMessage: any(named: 'errorMessage'),
              rateLimitedMessage: any(named: 'rateLimitedMessage'),
            )).called(1);
        expect(find.text('Shifa International Hospital'), findsOneWidget);
      },
    );

    testWidgets(
      'an empty result set shows the locked empty-state copy',
      (tester) async {
        stubSearch(const []);
        await openSheet(tester);
        await typeQuery(tester, 'Zed');

        expect(
          find.text('No one found — check the spelling.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'a search failure shows the ConsentException message with a Retry that '
      're-fires the search (P2 problem+fix)',
      (tester) async {
        var calls = 0;
        when(() => consentRepo.searchGrantees(
              query: any(named: 'query'),
              type: any(named: 'type'),
              errorMessage: any(named: 'errorMessage'),
              rateLimitedMessage: any(named: 'rateLimitedMessage'),
            )).thenAnswer((_) async {
          calls++;
          if (calls == 1) {
            throw const ConsentException(
              'Something went wrong. Please try again.',
            );
          }
          return [_doctorResult];
        });

        await openSheet(tester);
        await typeQuery(tester, 'Bil');

        expect(
          find.text('Something went wrong. Please try again.'),
          findsOneWidget,
        );
        expect(find.text('Retry'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Dr. Bilal Ahmed'), findsOneWidget);
      },
    );
  });

  group('GrantAccessSheet — scope, expiry, confirm', () {
    Future<void> walkToScopeStep(WidgetTester tester) async {
      stubSearch([_doctorResult]);
      await openSheet(tester);
      await typeQuery(tester, 'Bil');
      await tester.tap(find.text('Dr. Bilal Ahmed'));
      await tester.pumpAndSettle();
      await tapContinue(tester);
      expect(find.text('What can they see?'), findsOneWidget);
    }

    testWidgets(
      'the scope step is SINGLE-select radios (whole record OR exactly one '
      'category, IN-04) — zero Checkbox widgets exist in the sheet',
      (tester) async {
        await walkToScopeStep(tester);

        expect(find.byType(Checkbox), findsNothing);
        expect(find.text('Whole record'), findsOneWidget);
        expect(find.text('One category'), findsOneWidget);

        // No scope picked yet -> Continue disabled.
        expect(continueButton(tester).onPressed, isNull);

        // Category scope alone (no category picked) keeps Continue disabled.
        await tester.tap(find.text('One category'));
        await tester.pumpAndSettle();
        expect(find.text('Lab results'), findsOneWidget);
        expect(find.text('Prescriptions'), findsOneWidget);
        expect(find.text('Visits'), findsOneWidget);
        expect(find.text('Imaging'), findsOneWidget);
        expect(continueButton(tester).onPressed, isNull);

        await tester.tap(find.text('Lab results'));
        await tester.pumpAndSettle();
        expect(continueButton(tester).onPressed, isNotNull);

        // Still radio-only after expanding the category group.
        expect(find.byType(Checkbox), findsNothing);
      },
    );

    testWidgets(
      'skipping expiry grants with expiresAt NULL and the REAL provider id; '
      'the confirm step re-displays the resolved selection (T-02-66) and the '
      'new grant lands under Active after the list refresh',
      (tester) async {
        await walkToScopeStep(tester);

        await tester.tap(find.text('Whole record'));
        await tester.pumpAndSettle();
        await tapContinue(tester);

        // Expiry step — skippable, explicit "No expiry" default.
        expect(find.text('Until when? (optional)'), findsOneWidget);
        expect(find.text('No expiry'), findsOneWidget);
        await tapContinue(tester);

        // Confirm step re-displays the RESOLVED selection + scope + expiry.
        expect(find.text('Review and confirm'), findsOneWidget);
        expect(find.text('Dr. Bilal Ahmed'), findsOneWidget);
        expect(find.text('Whole record'), findsOneWidget);
        expect(find.text('No expiry'), findsOneWidget);

        // The refreshed list will now contain the created grant.
        when(() => consentRepo.listMyConsents())
            .thenAnswer((_) async => [_grantedRow]);

        await tester.tap(find.text('Grant access').last);
        await tester.pumpAndSettle();

        verify(() => consentRepo.grantConsent(
              patientId: 'patient-id-123',
              granteeType: ConsentGranteeType.provider,
              granteeUserId: 'doctor-uuid-real-1',
              granteeFacilityId: null,
              scope: ConsentScope.whole,
              category: null,
              expiresAt: null,
              errorMessage: any(named: 'errorMessage'),
            )).called(1);

        // Sheet closed; the list refreshed and shows the grant under Active.
        expect(find.text('Review and confirm'), findsNothing);
        expect(find.text('Active'), findsWidgets);
        expect(find.text('Dr. Bilal Ahmed'), findsOneWidget);
      },
    );

    testWidgets(
      'picking an expiry date threads that DateTime into grant() and renders '
      'it as d MMM yyyy',
      (tester) async {
        await walkToScopeStep(tester);

        await tester.tap(find.text('Whole record'));
        await tester.pumpAndSettle();
        await tapContinue(tester);

        await tester.tap(find.text('Choose an expiry date'));
        await tester.pumpAndSettle();

        // The themed date picker opens on tomorrow (future dates only) — OK
        // accepts it.
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        final now = DateTime.now();
        final tomorrow =
            DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
        final display = DateFormat('d MMM yyyy').format(tomorrow);
        expect(find.text(display), findsOneWidget);

        await tapContinue(tester);
        expect(find.text('Review and confirm'), findsOneWidget);
        expect(find.text(display), findsOneWidget);

        await tester.tap(find.text('Grant access').last);
        await tester.pumpAndSettle();

        verify(() => consentRepo.grantConsent(
              patientId: 'patient-id-123',
              granteeType: ConsentGranteeType.provider,
              granteeUserId: 'doctor-uuid-real-1',
              granteeFacilityId: null,
              scope: ConsentScope.whole,
              category: null,
              expiresAt: tomorrow,
              errorMessage: any(named: 'errorMessage'),
            )).called(1);
      },
    );

    testWidgets(
      'a FACILITY selection grants with granteeFacilityId == the selection '
      'id (and granteeUserId null)',
      (tester) async {
        stubSearch([_facilityResult]);
        await openSheet(tester);

        await tester.tap(find.text('Facility'));
        await tester.pumpAndSettle();
        await typeQuery(tester, 'Shifa');

        await tester.tap(find.text('Shifa International Hospital'));
        await tester.pumpAndSettle();
        await tapContinue(tester);

        await tester.tap(find.text('Whole record'));
        await tester.pumpAndSettle();
        await tapContinue(tester);
        await tapContinue(tester); // skip expiry

        await tester.tap(find.text('Grant access').last);
        await tester.pumpAndSettle();

        verify(() => consentRepo.grantConsent(
              patientId: 'patient-id-123',
              granteeType: ConsentGranteeType.facility,
              granteeUserId: null,
              granteeFacilityId: 'facility-uuid-real-1',
              scope: ConsentScope.whole,
              category: null,
              expiresAt: null,
              errorMessage: any(named: 'errorMessage'),
            )).called(1);
      },
    );
  });

  group('D2-25 offline path (real ids in the outbox payload)', () {
    test(
      'grant(isOnline: false) enqueues OutboxEligibleOp.consentGrant whose '
      'payload carries the REAL p_grantee_user_id',
      () async {
        final db = OutboxDatabase.forTesting(
          NativeDatabase.memory(logStatements: false),
        );
        addTearDown(db.close);

        final container = ProviderContainer(
          overrides: [
            consentRepositoryProvider.overrideWithValue(consentRepo),
            patientRepositoryProvider.overrideWithValue(patientRepo),
            outboxDatabaseProvider.overrideWithValue(db),
          ],
        );
        addTearDown(container.dispose);

        await container.read(consentListProvider.future);
        // A device that synced at least once holds a real baseline for this
        // patient; offline writes are only queued against one (P-05 / R1).
        container
            .read(patientBaseVersionProvider.notifier)
            .setForPatient(_identity.id, 1700000000000000);
        await container.read(consentListProvider.notifier).grant(
              granteeType: _doctorResult.type,
              granteeUserId: _doctorResult.id,
              scope: ConsentScope.whole,
              errorMessage: 'error',
              isOnline: false,
            );

        final rows = await db.select(db.outboxEntries).get();
        expect(rows, hasLength(1));
        expect(rows.single.eligibleOp, OutboxEligibleOp.consentGrant.wireValue);
        expect(rows.single.operation, 'api_grant_consent');

        // P-05 / G-26: the column is ciphertext at rest. Read it through the database's decrypt
        // path; the old assertion decoded raw bytes and only worked when payloads were plaintext.
        expect(rows.single.payload, isNot(contains('doctor-uuid-real-1')));
        final payload = jsonDecode(await db.decryptPayload(rows.single.payload)) as Map<String, dynamic>;
        expect(payload['p_grantee_user_id'], 'doctor-uuid-real-1');
        expect(payload['p_patient_id'], 'patient-id-123');
        expect(payload['p_scope'], 'whole');
        expect(payload['p_expires_at'], isNull);

        // The server was never called — offline means enqueue, not RPC.
        verifyNever(() => consentRepo.grantConsent(
              patientId: any(named: 'patientId'),
              granteeType: any(named: 'granteeType'),
              granteeUserId: any(named: 'granteeUserId'),
              granteeFacilityId: any(named: 'granteeFacilityId'),
              scope: any(named: 'scope'),
              category: any(named: 'category'),
              expiresAt: any(named: 'expiresAt'),
              errorMessage: any(named: 'errorMessage'),
            ));
      },
    );

    test(
      'with NO synced baseline an offline grant is REFUSED visibly — no outbox '
      'row, submitting cleared, actionError set (never a stuck spinner or an '
      'uncaught StateError)',
      () async {
        final db = OutboxDatabase.forTesting(
          NativeDatabase.memory(logStatements: false),
        );
        addTearDown(db.close);

        final container = ProviderContainer(
          overrides: [
            consentRepositoryProvider.overrideWithValue(consentRepo),
            patientRepositoryProvider.overrideWithValue(patientRepo),
            outboxDatabaseProvider.overrideWithValue(db),
          ],
        );
        addTearDown(container.dispose);

        await container.read(consentListProvider.future);
        final attempted = await container.read(consentListProvider.notifier).grant(
              granteeType: _doctorResult.type,
              granteeUserId: _doctorResult.id,
              scope: ConsentScope.whole,
              errorMessage: 'refused-offline',
              isOnline: false,
            );

        expect(attempted, isTrue);
        final state = container.read(consentListProvider).value!;
        expect(state.submitting, isFalse);
        expect(state.queuedOffline, isFalse);
        expect(state.actionError, 'refused-offline');
        expect(await db.select(db.outboxEntries).get(), isEmpty);
      },
    );
  });
}
